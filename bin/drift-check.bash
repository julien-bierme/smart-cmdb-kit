#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : drift-check.bash
# Description  : Detecte les derives sur 3 couches et genere drift-report.md.
# Usage        : drift-check.bash [machine] [--only-snapshots] [--dry-run]
# Dependances  : bash, readlink, dirname, basename, awk, grep, cut, find,
#                stat, date, sort, mktemp, chmod, rm, cp, mkdir, ssh,
#                ansible-vault
#
################################################################################

# ------------------------------------ #
#    DEBUT      drift-check            #
# ------------------------------------ #

# Dependances #

SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/drift-check.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="drift-check"
VERSION_SCRIPT="1.0.0"
MODE_DRY_RUN=0
ONLY_SNAPSHOTS=0
FILTRE_MACHINE=""
LISTE_DEPS="readlink dirname basename awk grep cut find stat date sort mktemp"
LISTE_DEPS="$LISTE_DEPS chmod rm cp mkdir ssh ansible-vault"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_DATAERR=65
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_CONFIG=78

TMP_DIR_RAM=""
TMP_VAULT_PASS=""
TMP_TARGETS=""
TMP_RAPPORT=""
TMP_L1=""
TMP_L2=""
TMP_L3=""

DATE_JOUR=""
DATE_HORO=""
NOW_EPOCH=0
NB_OK=0
NB_DERIVES=0
NB_SKIPPED=0

# ---------------------------------------------------------------------------- #
# Fonctions                                                                    #
# ---------------------------------------------------------------------------- #

# @description Affiche l'aide du script.
# @arg Aucun.
# @stdout Texte d'aide.
# @exitcode 0 Toujours.
# @example FN_AIDE
FN_AIDE()
{
  echo "Usage : $NOM_SCRIPT [machine] [--only-snapshots] [--dry-run]"
  echo "  machine           Limite les couches 1 et 2 a un short_name precis."
  echo "  --only-snapshots  Execute uniquement la couche 3 (locale, sans SSH)."
  echo "  --dry-run         Affiche le rapport sans ecrire drift-report.md."
  echo "  -h, --help        Affiche cette aide."
  echo "  -v, --version     Affiche la version."
}

# @description Affiche une erreur sur stderr et quitte le script.
# @arg $1 int Code de sortie sysexits.
# @arg $2 string Message d'erreur.
# @stdout Aucun.
# @exitcode $1 Code transmis.
# @example FN_ANOMALIE $EX_USAGE "Argument invalide"
FN_ANOMALIE()
{
  echo "[ERREUR] $2" >&2
  exit $1
}

# @description Verifie la presence des binaires requis.
# @arg $1 string Liste des commandes separees par des espaces.
# @stdout Aucun.
# @exitcode 0 Toutes les dependances sont presentes.
# @exitcode 69 Une dependance est manquante.
# @example FN_VERIFIER_DEPS "$LISTE_DEPS"
FN_VERIFIER_DEPS()
{
  for DEP in $1
  do
    if ! command -v $DEP >/dev/null 2>&1
    then
      FN_ANOMALIE $EX_UNAVAILABLE "Dependance manquante : $DEP"
    fi
  done
}

# @description Supprime les fichiers temporaires en RAM et les buffers.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example trap FN_NETTOYER EXIT INT TERM
FN_NETTOYER()
{
  if [ -n "$TMP_DIR_RAM" ] && [ -d "$TMP_DIR_RAM" ]
  then
    rm -rf "$TMP_DIR_RAM"
  fi
}

# @description Dechiffre targets.vault.csv en RAM (fichier Pi ou prompt).
# @arg Aucun.
# @stdout Invite de mot de passe sur stderr si interactif.
# @exitcode 0 Si le dechiffrement reussit.
# @exitcode 65 Si le mot de passe est vide ou incorrect.
# @example FN_CHARGER_TARGETS
FN_CHARGER_TARGETS()
{
  TMP_TARGETS="$TMP_DIR_RAM/targets.csv"

  if [ ! -x "$VAULT_CLIENT" ]
  then
    FN_ANOMALIE $EX_NOINPUT "Client vault non executable : $VAULT_CLIENT"
  fi

  if ! OPS_VAULT_KEY="infra" ansible-vault view \
    --vault-password-file "$VAULT_CLIENT" \
    "$VAULT_TARGETS" > "$TMP_TARGETS" 2>/dev/null
  then
    FN_ANOMALIE $EX_DATAERR "Echec dechiffrement : $VAULT_TARGETS"
  fi
}

# @description Verifie si un port est declare actif pour un hote dans flows.csv.
# @arg $1 string short_name de la machine.
# @arg $2 string Numero de port numerique.
# @stdout "OK" si le port est autorise ou ignore, vide sinon.
# @exitcode 0 Toujours.
# @example RES=$(FN_PORT_DECLARE "cloud-web-01" "443")
FN_PORT_DECLARE()
{
  for P_IGN in $PORTS_IGNORES
  do
    if [ "$2" = "$P_IGN" ]
    then
      echo "OK"
      return $EX_OK
    fi
  done

  awk -F';' -v H="$1" -v P="$2" '
    function FN_IN_LIST(LISTE, VAL,    N, ARR, I) {
      N = split(LISTE, ARR, ",")
      for (I = 1; I <= N; I++) {
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", ARR[I])
        if (ARR[I] == VAL) return 1
      }
      return 0
    }
    function FN_PORT_MATCH(SPEC, PORT,    N, ARR, I, R) {
      if (SPEC == "-" || SPEC == "") return 0
      N = split(SPEC, ARR, ",")
      for (I = 1; I <= N; I++) {
        if (ARR[I] == PORT) return 1
        if (index(ARR[I], "-") > 0) {
          split(ARR[I], R, "-")
          if (PORT + 0 >= R[1] + 0 && PORT + 0 <= R[2] + 0) return 1
        }
      }
      return 0
    }
    NR > 1 && $19 == "actif" {
      if (FN_IN_LIST($11, H) && FN_PORT_MATCH($15, P)) {
        print "OK"
        exit
      }
      if (FN_IN_LIST($4, H) && FN_PORT_MATCH($8, P)) {
        print "OK"
        exit
      }
    }
  ' "$CSV_FLOWS"
}

# @description Couche 1 : controle hash et droits des fichiers Niveau 1.
# @arg Aucun.
# @stdout Statut Couche 1.
# @exitcode 0 Toujours.
# @example FN_COUCHE_1_FICHIERS
FN_COUCHE_1_FICHIERS()
{
  echo "## 1. Couche 1 - Derive de fichiers (Niveau 1)" > "$TMP_L1"
  echo "" >> "$TMP_L1"

  if [ ! -f "$SYNC_TARGET_SCRIPT" ]
  then
    echo "* [SKIPPED] Script \`sync-target.bash\` introuvable." >> "$TMP_L1"
    NB_SKIPPED=$((NB_SKIPPED + 1))
    return $EX_OK
  fi

  echo "Couche 1 : verification sync-target diff..."
  OUT_L1=$(bash "$SYNC_TARGET_SCRIPT" diff $FILTRE_MACHINE 2>&1)

  echo '```text' >> "$TMP_L1"
  echo "$OUT_L1" >> "$TMP_L1"
  echo '```' >> "$TMP_L1"

  NB_D1=$(echo "$OUT_L1" | grep -c '^\[DERIVE\]')
  NB_O1=$(echo "$OUT_L1" | grep -c '^\[OK\]')
  NB_DERIVES=$((NB_DERIVES + NB_D1))
  NB_OK=$((NB_OK + NB_O1))

  if [ $NB_D1 -gt 0 ]
  then
    echo "" >> "$TMP_L1"
    echo "> Action : inspecter via \`sync-target pull\` ou \`sync-target push\`." \
      >> "$TMP_L1"
  fi
}

# @description Couche 2 : sonde systeme et reseau en lecture seule via SSH.
# @arg Aucun.
# @stdout Statut Couche 2.
# @exitcode 0 Toujours.
# @example FN_COUCHE_2_SYSTEME
FN_COUCHE_2_SYSTEME()
{
  echo "## 2. Couche 2 - Derive systeme et reseau (lecture seule)" > "$TMP_L2"
  echo "" >> "$TMP_L2"
  echo "| Machine | Statut | Details et action recommandee |" >> "$TMP_L2"
  echo "| :--- | :---: | :--- |" >> "$TMP_L2"

  echo "Couche 2 : sonde systeme et ports sur les hotes actifs..."

  OLD_IFS="$IFS"
  IFS='
'
  for LIGNE in $(awk -F';' 'NR > 1 && $11 == "actif" { print $0 }' \
    "$CSV_INVENTORY")
  do
    IFS="$OLD_IFS"
    H_NAME=$(echo "$LIGNE" | cut -d';' -f1)
    H_TYPE=$(echo "$LIGNE" | cut -d';' -f3)
    H_OS=$(echo "$LIGNE" | cut -d';' -f6)
    H_NIGHT=$(echo "$LIGNE" | cut -d';' -f10)

    if [ -n "$FILTRE_MACHINE" ] && [ "$H_NAME" != "$FILTRE_MACHINE" ]
    then
      IFS='
'
      continue
    fi

    # Ignorer pare-feu BSD et poste maitre local
    if [ "$H_TYPE" = "firewall" ] || [ "$H_TYPE" = "workstation" ]
    then
      IFS='
'
      continue
    fi

    LIGNE_T=$(awk -F';' -v M="$H_NAME" 'NR > 1 && $1 == M { print $0 }' \
      "$TMP_TARGETS")

    if [ -z "$LIGNE_T" ]
    then
      echo "| [[$H_NAME]] | \`SKIPPED\` | Non declare dans targets.vault.csv |" \
        >> "$TMP_L2"
      NB_SKIPPED=$((NB_SKIPPED + 1))
      IFS='
'
      continue
    fi

    S_ALIAS=$(echo "$LIGNE_T" | cut -d';' -f2)
    S_SUBIN=$(echo "$LIGNE_T" | cut -d';' -f3)

    SORTIE_S=$(
      {
        echo "echo 'OS='\"\$(awk -F'\"' '/^PRETTY_NAME=/{print \$2}' /etc/os-release)\""
        echo "ss -tulnH | awk '\$5 !~ /^(127\\.|\\[::1\\]|::1)/ { n=split(\$5,a,\":\"); if (a[n] ~ /^[0-9]+\$/) print \"PORT=\" \$1 \"/\" a[n] }' | sort -u"
        echo "systemctl --failed --no-legend --plain 2>/dev/null | awk '{if (\$1 != \"\") print \"FAIL=\" \$1}'"
      } | ssh -T -o ConnectTimeout=$SSH_TIMEOUT_SEC \
        -o BatchMode=no "$S_ALIAS" \
        "sudo /usr/bin/$S_SUBIN --login --shell=/bin/bash" 2>/dev/null
    )
    RC_SSH=$?

    if [ $RC_SSH -ne 0 ] || [ -z "$SORTIE_S" ]
    then
      if [ "$H_NIGHT" = "true" ]
      then
        echo "| [[$H_NAME]] | \`SKIPPED\` | Eteinte (\`night_shutdown=true\`) |" \
          >> "$TMP_L2"
        NB_SKIPPED=$((NB_SKIPPED + 1))
      else
        echo "| [[$H_NAME]] | \`DERIVE\` | Injoignable en SSH alors que 24/7 |" \
          >> "$TMP_L2"
        NB_DERIVES=$((NB_DERIVES + 1))
      fi
      IFS='
'
      continue
    fi

    ECARTS_H=""
    OS_REEL=$(echo "$SORTIE_S" | grep '^OS=' | head -n 1 | sed 's/^OS=//')
    if [ -n "$OS_REEL" ] && ! echo "$OS_REEL" | grep -iqF "$H_OS"
    then
      ECARTS_H="OS reel \`$OS_REEL\` != inventaire \`$H_OS\`"
    fi

    for L_PORT in $(echo "$SORTIE_S" | grep '^PORT=' | sed 's/^PORT=//')
    do
      P_NUM=$(echo "$L_PORT" | cut -d'/' -f2)
      EST_OK=$(FN_PORT_DECLARE "$H_NAME" "$P_NUM")
      if [ "$EST_OK" != "OK" ]
      then
        if [ -n "$ECARTS_H" ]
        then
          ECARTS_H="$ECARTS_H ; "
        fi
        ECARTS_H="${ECARTS_H}Port non declare \`$L_PORT\`"
      fi
    done

    for L_FAIL in $(echo "$SORTIE_S" | grep '^FAIL=' | sed 's/^FAIL=//')
    do
      if [ -n "$ECARTS_H" ]
      then
        ECARTS_H="$ECARTS_H ; "
      fi
      ECARTS_H="${ECARTS_H}Service en echec \`$L_FAIL\`"
    done

    if [ -n "$ECARTS_H" ]
    then
      echo "| [[$H_NAME]] | \`DERIVE\` | $ECARTS_H |" >> "$TMP_L2"
      NB_DERIVES=$((NB_DERIVES + 1))
    else
      echo "| [[$H_NAME]] | \`OK\` | OS, ports en ecoute et services conformes |" \
        >> "$TMP_L2"
      NB_OK=$((NB_OK + 1))
    fi

    IFS='
'
  done
  IFS="$OLD_IFS"
}

# @description Couche 3 : verifie la fraicheur des snapshots Niveau 3 (30j).
# @arg Aucun.
# @stdout Statut Couche 3.
# @exitcode 0 Toujours.
# @example FN_COUCHE_3_SNAPSHOTS
FN_COUCHE_3_SNAPSHOTS()
{
  echo "## 3. Couche 3 - Fraicheur des Snapshots GUI (seuil $MAX_SNAPSHOT_JOURS j)" \
    > "$TMP_L3"
  echo "" >> "$TMP_L3"
  echo "| Equipement / Dossier | Statut | Dernier snapshot et age |" \
    >> "$TMP_L3"
  echo "| :--- | :---: | :--- |" >> "$TMP_L3"

  if [ ! -d "$SNAPSHOTS_DIR" ]
  then
    echo "| \`snapshots/\` | \`DERIVE\` | Dossier introuvable |" >> "$TMP_L3"
    NB_DERIVES=$((NB_DERIVES + 1))
    return $EX_OK
  fi

  NB_DIRS=0
  for S_DIR in $(find "$SNAPSHOTS_DIR" -mindepth 1 -maxdepth 1 -type d | sort)
  do
    NB_DIRS=$((NB_DIRS + 1))
    NOM_EQ=$(basename "$S_DIR")
    LATEST_INFO=$(find "$S_DIR" -type f ! -name ".gitkeep" ! -name "README.md" \
      -exec stat -c '%Y;%n' {} + 2>/dev/null | sort -rn | head -n 1)

    if [ -z "$LATEST_INFO" ]
    then
      echo "| \`$NOM_EQ\` | \`DERIVE\` | Aucun snapshot present (export requis) |" \
        >> "$TMP_L3"
      NB_DERIVES=$((NB_DERIVES + 1))
      continue
    fi

    TS_FIC=$(echo "$LATEST_INFO" | cut -d';' -f1)
    NOM_FIC=$(basename "$(echo "$LATEST_INFO" | cut -d';' -f2)")
    AGE_J=$(( (NOW_EPOCH - TS_FIC) / 86400 ))

    if [ $AGE_J -gt $MAX_SNAPSHOT_JOURS ]
    then
      echo "| \`$NOM_EQ\` | \`DERIVE\` | \`$NOM_FIC\` ($AGE_J j > $MAX_SNAPSHOT_JOURS j, renouveler) |" \
        >> "$TMP_L3"
      NB_DERIVES=$((NB_DERIVES + 1))
    else
      echo "| \`$NOM_EQ\` | \`OK\` | \`$NOM_FIC\` ($AGE_J j) |" >> "$TMP_L3"
      NB_OK=$((NB_OK + 1))
    fi
  done

  if [ $NB_DIRS -eq 0 ]
  then
    echo "| \`snapshots/\` | \`SKIPPED\` | Aucun sous-dossier configure |" \
      >> "$TMP_L3"
    NB_SKIPPED=$((NB_SKIPPED + 1))
  fi
}

# @description Assemble le rapport final drift-report.md.
# @arg Aucun.
# @stdout Statut d'ecriture ou contenu en dry-run.
# @exitcode 0 Toujours.
# @example FN_ECRIRE_RAPPORT
FN_ECRIRE_RAPPORT()
{
  TMP_RAPPORT="$TMP_DIR_RAM/drift-report.md"

  echo "---" > "$TMP_RAPPORT"
  echo "type: generated-ssot" >> "$TMP_RAPPORT"
  echo "id: drift-report" >> "$TMP_RAPPORT"
  echo "visibility: gemini-it" >> "$TMP_RAPPORT"
  echo "updated: $DATE_JOUR" >> "$TMP_RAPPORT"
  echo "---" >> "$TMP_RAPPORT"
  echo "" >> "$TMP_RAPPORT"
  echo "# Rapport de derive infrastructure (\`drift-check\`)" >> "$TMP_RAPPORT"
  echo "" >> "$TMP_RAPPORT"
  echo "* **Execution :** \`$DATE_HORO\`" >> "$TMP_RAPPORT"
  echo "* **Synthese :** \`$NB_OK\` OK | \`$NB_DERIVES\` DERIVE | \`$NB_SKIPPED\` SKIPPED" \
    >> "$TMP_RAPPORT"
  echo "" >> "$TMP_RAPPORT"

  if [ -f "$TMP_L1" ]
  then
    cat "$TMP_L1" >> "$TMP_RAPPORT"
    echo "" >> "$TMP_RAPPORT"
  fi
  if [ -f "$TMP_L2" ]
  then
    cat "$TMP_L2" >> "$TMP_RAPPORT"
    echo "" >> "$TMP_RAPPORT"
  fi
  if [ -f "$TMP_L3" ]
  then
    cat "$TMP_L3" >> "$TMP_RAPPORT"
    echo "" >> "$TMP_RAPPORT"
  fi

  if [ $MODE_DRY_RUN -eq 1 ]
  then
    echo "=== [DRY-RUN] Apercu de $FICHIER_RAPPORT ==="
    cat "$TMP_RAPPORT"
    return $EX_OK
  fi

  mkdir -p "$(dirname "$FICHIER_RAPPORT")"
  cp -f "$TMP_RAPPORT" "$FICHIER_RAPPORT"
  echo "[OK] Rapport genere : $FICHIER_RAPPORT"
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

trap FN_NETTOYER EXIT INT TERM

for ARG in "$@"
do
  if [ "$ARG" = "-h" ] || [ "$ARG" = "--help" ]
  then
    FN_AIDE
    exit $EX_OK
  fi
  if [ "$ARG" = "-v" ] || [ "$ARG" = "--version" ]
  then
    echo "$NOM_SCRIPT version $VERSION_SCRIPT"
    exit $EX_OK
  fi
  if [ "$ARG" = "--dry-run" ]
  then
    MODE_DRY_RUN=1
    continue
  fi
  if [ "$ARG" = "--only-snapshots" ]
  then
    ONLY_SNAPSHOTS=1
    continue
  fi
  if [ -z "$FILTRE_MACHINE" ]
  then
    FILTRE_MACHINE="$ARG"
    continue
  fi
  FN_ANOMALIE $EX_USAGE "Argument en trop : $ARG"
done

FN_VERIFIER_DEPS "$LISTE_DEPS"

if [ ! -f "$FICHIER_CONF" ]
then
  FN_ANOMALIE $EX_CONFIG "Configuration introuvable : $FICHIER_CONF"
fi

if [ ! -f "$CSV_INVENTORY" ] || [ ! -f "$CSV_FLOWS" ]
then
  FN_ANOMALIE $EX_NOINPUT "inventory.csv ou network-flows.csv introuvable."
fi

umask 077
TMP_DIR_RAM=$(mktemp -d "$DIR_RAM/driftcheck.XXXXXX")
chmod 700 "$TMP_DIR_RAM"
TMP_L1="$TMP_DIR_RAM/l1.md"
TMP_L2="$TMP_DIR_RAM/l2.md"
TMP_L3="$TMP_DIR_RAM/l3.md"

DATE_JOUR=$(date +"%Y-%m-%d")
DATE_HORO=$(date +"%Y-%m-%d %H:%M")
NOW_EPOCH=$(date +%s)

if [ $ONLY_SNAPSHOTS -eq 0 ]
then
  if [ ! -f "$VAULT_TARGETS" ]
  then
    FN_ANOMALIE $EX_NOINPUT "Coffre cibles introuvable : $VAULT_TARGETS"
  fi
  FN_CHARGER_TARGETS
  FN_COUCHE_1_FICHIERS
  FN_COUCHE_2_SYSTEME
fi

FN_COUCHE_3_SNAPSHOTS
FN_ECRIRE_RAPPORT

# Hook Ntfy (topic infra-drift) a activer au chantier final si NB_DERIVES > 0
echo "Bilan drift-check : $NB_OK OK, $NB_DERIVES DERIVE, $NB_SKIPPED SKIPPED."
exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
