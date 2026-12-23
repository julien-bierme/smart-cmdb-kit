#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : sanitize-mirror.bash
# Description  : Construit, sanitise et verifie le staging smart-cmdb-mirror.
# Usage        : sanitize-mirror.bash --src DIR --dest DIR --map-perm FILE
#                [--map-rfc FILE] [--anon-interne true|false] [--no-gitleaks]
# Dependances  : bash, readlink, dirname, basename, awk, grep, find, cp, mv,
#                rm, mkdir, mktemp, tr, gitleaks
#
################################################################################

# ------------------------------------ #
#    DEBUT   sanitize-mirror           #
# ------------------------------------ #

# Dependances #

SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/sanitize-mirror.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="sanitize-mirror"
VERSION_SCRIPT="1.0.0"
LISTE_DEPS="readlink dirname basename awk grep find cp mv rm mkdir mktemp tr"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_DATAERR=65
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_IOERR=74
EX_CONFIG=78

SRC_DIR="$SRC_DEFAULT"
DEST_DIR=""
MAP_PERM=""
MAP_RFC=""
ANON_INTERNE="$ANON_INTERNE_DEFAULT"
USE_GITLEAKS=1

ATTEND_VAL=""
TMP_FILE=""
ECHEC_CHECK=0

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
  echo "Usage : $NOM_SCRIPT --src DIR --dest DIR --map-perm FILE [options]"
  echo "  --src DIR                  Depot core/smart-cmdb source."
  echo "  --dest DIR                 Repertoire de staging cible (vide)."
  echo "  --map-perm FILE            Dictionnaire Couche 1 (REEL=>ALIAS)."
  echo "  --map-rfc FILE             Dictionnaire Couche 2 RFC1918."
  echo "  --anon-interne true|false  Active la couche RFC1918 (defaut: true)."
  echo "  --no-gitleaks              Ignore gitleaks (tests locaux uniquement)."
  echo "  -h, --help                 Affiche cette aide."
  echo "  -v, --version              Affiche la version."
}

# @description Affiche une erreur sur stderr et quitte le script.
# @arg $1 int Code de sortie sysexits.
# @arg $2 string Message d'erreur.
# @stdout Aucun.
# @exitcode $1 Code transmis.
# @example FN_ANOMALIE $EX_USAGE "Option inconnue"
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

# @description Copie uniquement les chemins autorises par Allowlist stricte.
# @arg Aucun.
# @stdout Journal d'avancement de la copie.
# @exitcode 0 Si la copie reussit.
# @example FN_COPIER_ALLOWLIST
FN_COPIER_ALLOWLIST()
{
  echo "1. Construction du staging par Allowlist stricte..."
  rm -rf "$DEST_DIR"
  mkdir -p "$DEST_DIR"

  for REL_FIC in $ALLOWLIST_FILES
  do
    if [ -f "$SRC_DIR/$REL_FIC" ]
    then
      mkdir -p "$DEST_DIR/$(dirname "$REL_FIC")"
      cp -p "$SRC_DIR/$REL_FIC" "$DEST_DIR/$REL_FIC"
    fi
  done

  for PROC_NOM in $ALLOWLIST_PROCS
  do
    PROC_REL="00_SYSTEM/skills-process/$PROC_NOM"
    if [ -f "$SRC_DIR/$PROC_REL" ]
    then
      mkdir -p "$DEST_DIR/00_SYSTEM/skills-process"
      cp -p "$SRC_DIR/$PROC_REL" "$DEST_DIR/$PROC_REL"
    fi
  done

  for REL_DIR in $ALLOWLIST_DIRS
  do
    if [ -d "$SRC_DIR/$REL_DIR" ]
    then
      mkdir -p "$DEST_DIR/$(dirname "$REL_DIR")"
      cp -a "$SRC_DIR/$REL_DIR" "$DEST_DIR/$REL_DIR"
    fi
  done
}

# @description Supprime les notes visibility: private et les blocs PRIVATE.
# @arg Aucun.
# @stdout Liste des fichiers exclus par frontmatter.
# @exitcode 0 Toujours.
# @example FN_FILTRER_PRIVE
FN_FILTRER_PRIVE()
{
  echo "2. Filtrage visibility: private et blocs PRIVATE..."

  OLD_IFS="$IFS"
  IFS='
'
  for FIC in $(find "$DEST_DIR" -type f)
  do
    IFS="$OLD_IFS"
    if ! grep -Iq . "$FIC" 2>/dev/null
    then
      IFS='
'
      continue
    fi

    # Detecte visibility: private uniquement dans le frontmatter YAML
    EST_PRIVE=$(awk '
      NR == 1 && $0 == "---" { IN_FM = 1; next }
      IN_FM && $0 == "---" { exit }
      IN_FM && $0 ~ /^visibility:[[:space:]]*private([[:space:]]*(#.*)?)?$/ {
        print "YES"
        exit
      }
    ' "$FIC")

    if [ "$EST_PRIVE" = "YES" ]
    then
      echo "   [EXCLU] visibility: private -> ${FIC#$DEST_DIR/}"
      rm -f "$FIC"
      IFS='
'
      continue
    fi

    if grep -q "<!-- PRIVATE -->" "$FIC"
    then
      TMP_FILE=$(mktemp)
      awk '
        BEGIN { IN_PRIV = 0 }
        /<!-- PRIVATE -->/ && /<!-- \/PRIVATE -->/ { next }
        /<!-- PRIVATE -->/ { IN_PRIV = 1; next }
        /<!-- \/PRIVATE -->/ { IN_PRIV = 0; next }
        !IN_PRIV { print }
      ' "$FIC" > "$TMP_FILE"
      mv "$TMP_FILE" "$FIC"
    fi

    IFS='
'
  done
  IFS="$OLD_IFS"
}

# @description Applique un dictionnaire REEL=>ALIAS sur le contenu des fichiers.
# @arg $1 string Chemin du fichier dictionnaire.
# @stdout Statut d'application.
# @exitcode 0 Toujours.
# @example FN_SUBSTITUER_CONTENU "$MAP_PERM"
FN_SUBSTITUER_CONTENU()
{
  if [ ! -f "$1" ] || [ ! -s "$1" ]
  then
    return $EX_OK
  fi

  OLD_IFS="$IFS"
  IFS='
'
  for FIC in $(find "$DEST_DIR" -type f)
  do
    IFS="$OLD_IFS"
    if ! grep -Iq . "$FIC" 2>/dev/null
    then
      IFS='
'
      continue
    fi

    TMP_FILE=$(mktemp)
    awk -v MFILE="$1" '
      function FN_REPL(TXT, OLD, NEW,    POS, OUT, LEN) {
        if (OLD == "") return TXT
        LEN = length(OLD)
        OUT = ""
        while ((POS = index(TXT, OLD)) > 0) {
          OUT = OUT substr(TXT, 1, POS - 1) NEW
          TXT = substr(TXT, POS + LEN)
        }
        return OUT TXT
      }
      BEGIN {
        N_R = 0
        while ((getline ML < MFILE) > 0) {
          gsub(/\r$/, "", ML)
          if (ML == "" || substr(ML, 1, 1) == "#") continue
          SEP = index(ML, "=>")
          if (SEP <= 1) continue
          N_R++
          R_OLD[N_R] = substr(ML, 1, SEP - 1)
          R_NEW[N_R] = substr(ML, SEP + 2)
        }
        close(MFILE)
      }
      {
        LINE = $0
        for (I = 1; I <= N_R; I++) {
          LINE = FN_REPL(LINE, R_OLD[I], R_NEW[I])
        }
        print LINE
      }
    ' "$FIC" > "$TMP_FILE"
    mv "$TMP_FILE" "$FIC"

    IFS='
'
  done
  IFS="$OLD_IFS"
}

# @description Renomme les fichiers et dossiers selon les alias surs Couche 1.
# @arg $1 string Chemin du dictionnaire permanent.
# @stdout Fichiers renommes.
# @exitcode 0 Toujours.
# @example FN_RENOMMER_CHEMINS "$MAP_PERM"
FN_RENOMMER_CHEMINS()
{
  echo "4. Renommage coherent des fichiers et dossiers..."

  OLD_IFS="$IFS"
  IFS='
'
  for CHEMIN in $(find "$DEST_DIR" -depth ! -path "$DEST_DIR")
  do
    IFS="$OLD_IFS"
    PARENT_DIR=$(dirname "$CHEMIN")
    BASE_NOM=$(basename "$CHEMIN")

    NOUV_NOM=$(awk -v MFILE="$1" -v NOM="$BASE_NOM" '
      function FN_REPL(TXT, OLD, NEW,    POS, OUT, LEN) {
        if (OLD == "") return TXT
        LEN = length(OLD)
        OUT = ""
        while ((POS = index(TXT, OLD)) > 0) {
          OUT = OUT substr(TXT, 1, POS - 1) NEW
          TXT = substr(TXT, POS + LEN)
        }
        return OUT TXT
      }
      BEGIN {
        RES = NOM
        while ((getline ML < MFILE) > 0) {
          gsub(/\r$/, "", ML)
          if (ML == "" || substr(ML, 1, 1) == "#") continue
          SEP = index(ML, "=>")
          if (SEP <= 1) continue
          OLD = substr(ML, 1, SEP - 1)
          NEW = substr(ML, SEP + 2)
          if (NEW !~ /^[A-Za-z0-9._-]+$/) continue
          RES = FN_REPL(RES, OLD, NEW)
        }
        close(MFILE)
        print RES
      }
    ')

    if [ -n "$NOUV_NOM" ] && [ "$NOUV_NOM" != "$BASE_NOM" ]
    then
      mv "$CHEMIN" "$PARENT_DIR/$NOUV_NOM"
      echo "   [RENOMME] $BASE_NOM -> $NOUV_NOM"
    fi

    IFS='
'
  done
  IFS="$OLD_IFS"
}

# @description Genere la carte 00-INDEX-CMDB.md a la racine du staging.
# @arg Aucun.
# @stdout Nombre d'entrees indexees.
# @exitcode 0 Toujours.
# @example FN_GENERER_INDEX
FN_GENERER_INDEX()
{
  echo "4b. Generation de l'index leger 00-INDEX-CMDB.md..."
  FIC_INDEX="$DEST_DIR/00-INDEX-CMDB.md"
  NB_IDX=0

  echo "# Index Smart CMDB (auto-genere)" > "$FIC_INDEX"
  echo "" >> "$FIC_INDEX"
  echo "Lire cet index en premier, puis ouvrir uniquement les 2 a 4 docs utiles." \
    >> "$FIC_INDEX"
  echo "" >> "$FIC_INDEX"
  echo "| Document Drive | Chemin CMDB | Type | Resume |" >> "$FIC_INDEX"
  echo "| :--- | :--- | :---: | :--- |" >> "$FIC_INDEX"

  OLD_IFS="$IFS"
  IFS='
'
  for FIC in $(find "$DEST_DIR" -type f ! -name "00-INDEX-CMDB.md" | LC_ALL=C sort)
  do
    IFS="$OLD_IFS"
    if ! grep -Iq . "$FIC" 2>/dev/null
    then
      IFS='
'
      continue
    fi

    REL_CHEM=$(echo "$FIC" | sed "s|^$DEST_DIR/||")
    BASE_F=$(basename "$FIC")

    case "$BASE_F" in
      *.md)
        DOC_TITRE=$(basename "$BASE_F" .md)
        ;;
      *.csv)
        DOC_TITRE="$(basename "$BASE_F" .csv)-csv"
        ;;
      *)
        DOC_TITRE="$BASE_F"
        ;;
    esac

    DOC_TYPE=$(awk '
      NR == 1 && $0 == "---" { IN_FM = 1; next }
      IN_FM && $0 == "---" { exit }
      IN_FM && $0 ~ /^type:/ {
        sub(/^type:[[:space:]]*/, "", $0)
        gsub(/"/, "", $0)
        print $0
        exit
      }
    ' "$FIC")

    if [ -z "$DOC_TYPE" ]
    then
      case "$BASE_F" in
        *.csv) DOC_TYPE="csv" ;;
        *) DOC_TYPE="doc" ;;
      esac
    fi

    if [ "$DOC_TYPE" = "csv" ]
    then
      NB_LIGNES=$(($(wc -l < "$FIC") - 1))
      DOC_RESUME="Table SSOT ($NB_LIGNES lignes)"
    else
      DOC_RESUME=$(awk '
        /^#[[:space:]]+/ {
          sub(/^#[[:space:]]+/, "", $0)
          gsub(/\|/, "-", $0)
          print substr($0, 1, 80)
          exit
        }
      ' "$FIC")
      if [ -z "$DOC_RESUME" ]
      then
        DOC_RESUME="Document CMDB"
      fi
    fi

    echo "| \`$DOC_TITRE\` | \`$REL_CHEM\` | \`$DOC_TYPE\` | $DOC_RESUME |" \
      >> "$FIC_INDEX"
    NB_IDX=$((NB_IDX + 1))

    IFS='
'
  done
  IFS="$OLD_IFS"

  echo "   [OK] 00-INDEX-CMDB.md genere ($NB_IDX entrees)."
}

# @description Execute le garde-fou bloquant Fail-Closed sur le staging.
# @arg Aucun.
# @stdout Resultats des controles de securite.
# @exitcode 0 Si aucune fuite n'est detectee.
# @exitcode 65 Si au moins une fuite est detectee.
# @example FN_CONTROLER_FUITES
FN_CONTROLER_FUITES()
{
  echo "5. Garde-fou bloquant Fail-Closed sur le staging..."
  ECHEC_CHECK=0

  if [ $USE_GITLEAKS -eq 1 ]
  then
    if ! gitleaks detect --no-git --source "$DEST_DIR" --redact --verbose
    then
      echo "[BLOQUE] Secret detecte par gitleaks." >&2
      ECHEC_CHECK=1
    fi
  fi

  REGEX_CRIT='BEGIN [A-Z0-9 ]+PRIVATE KEY|[\$]ANSIBLE_VAULT;|ocid1\.'
  OLD_IFS="$IFS"
  IFS='
'
  for FIC in $(find "$DEST_DIR" -type f)
  do
    IFS="$OLD_IFS"
    if grep -nE "$REGEX_CRIT" "$FIC"
    then
      echo "[BLOQUE] Motif critique detecte : ${FIC#$DEST_DIR/}" >&2
      ECHEC_CHECK=1
    fi
    IFS='
'
  done
  IFS="$OLD_IFS"

  # Verification qu'aucune cle REEL du dictionnaire permanent ne subsiste
  OLD_IFS="$IFS"
  IFS='
'
  for LIGNE_MAP in $(cat "$MAP_PERM")
  do
    IFS="$OLD_IFS"
    LIGNE_PROPRE=$(printf '%s' "$LIGNE_MAP" | tr -d '\r')
    if [ -z "$LIGNE_PROPRE" ]
    then
      IFS='
'
      continue
    fi
    CLE_REEL=$(awk -v L="$LIGNE_PROPRE" 'BEGIN {
      if (substr(L, 1, 1) == "#") exit
      S = index(L, "=>")
      if (S > 1) print substr(L, 1, S - 1)
    }')
    if [ -z "$CLE_REEL" ]
    then
      IFS='
'
      continue
    fi

    if find "$DEST_DIR" | grep -iF "$CLE_REEL" >/dev/null 2>&1
    then
      echo "[BLOQUE] Nom de chemin non sanitise detecte." >&2
      ECHEC_CHECK=1
    fi

    for FIC in $(find "$DEST_DIR" -type f)
    do
      LIGNES_F=$(grep -inF "$CLE_REEL" "$FIC" 2>/dev/null \
        | cut -d: -f1 | tr '\n' ',' | sed 's/,$//')
      if [ -n "$LIGNES_F" ]
      then
        echo "[BLOQUE] Fuite Couche 1 dans ${FIC#$DEST_DIR/} (ligne $LIGNES_F)" >&2
        ECHEC_CHECK=1
      fi
    done

    IFS='
'
  done
  IFS="$OLD_IFS"

  if [ "$ANON_INTERNE" = "true" ]
  then
    REGEX_RFC='(^|[^0-9.])(10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}'
    REGEX_RFC="$REGEX_RFC|192\.168\.[0-9]{1,3}\.[0-9]{1,3}"
    REGEX_RFC="$REGEX_RFC|172\.(1[6-9]|2[0-9]|3[0-1])\.[0-9]{1,3}\.[0-9]{1,3})"
    REGEX_RFC="$REGEX_RFC([^0-9.]|\$)"

    OLD_IFS="$IFS"
    IFS='
'
    for FIC in $(find "$DEST_DIR" -type f)
    do
      IFS="$OLD_IFS"
      if grep -nE "$REGEX_RFC" "$FIC"
      then
        echo "[BLOQUE] IP RFC1918 residuelle : ${FIC#$DEST_DIR/}" >&2
        ECHEC_CHECK=1
      fi
      IFS='
'
    done
    IFS="$OLD_IFS"
  fi

  if [ $ECHEC_CHECK -ne 0 ]
  then
    FN_ANOMALIE $EX_DATAERR "Garde-fou Fail-Closed declenche : push annule."
  fi

  echo "[OK] Garde-fou Fail-Closed valide (zero fuite)."
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

for ARG in "$@"
do
  if [ -n "$ATTEND_VAL" ]
  then
    if [ "$ATTEND_VAL" = "src" ]
    then
      SRC_DIR="$ARG"
    elif [ "$ATTEND_VAL" = "dest" ]
    then
      DEST_DIR="$ARG"
    elif [ "$ATTEND_VAL" = "map_perm" ]
    then
      MAP_PERM="$ARG"
    elif [ "$ATTEND_VAL" = "map_rfc" ]
    then
      MAP_RFC="$ARG"
    elif [ "$ATTEND_VAL" = "anon" ]
    then
      ANON_INTERNE="$ARG"
    fi
    ATTEND_VAL=""
    continue
  fi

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
  if [ "$ARG" = "--src" ]
  then
    ATTEND_VAL="src"
    continue
  fi
  if [ "$ARG" = "--dest" ]
  then
    ATTEND_VAL="dest"
    continue
  fi
  if [ "$ARG" = "--map-perm" ]
  then
    ATTEND_VAL="map_perm"
    continue
  fi
  if [ "$ARG" = "--map-rfc" ]
  then
    ATTEND_VAL="map_rfc"
    continue
  fi
  if [ "$ARG" = "--anon-interne" ]
  then
    ATTEND_VAL="anon"
    continue
  fi
  if [ "$ARG" = "--no-gitleaks" ]
  then
    USE_GITLEAKS=0
    continue
  fi
  FN_ANOMALIE $EX_USAGE "Argument invalide : $ARG"
done

if [ -z "$DEST_DIR" ] || [ -z "$MAP_PERM" ]
then
  FN_AIDE
  FN_ANOMALIE $EX_USAGE "Les options --dest et --map-perm sont obligatoires."
fi

if [ $USE_GITLEAKS -eq 1 ]
then
  LISTE_DEPS="$LISTE_DEPS gitleaks"
fi

FN_VERIFIER_DEPS "$LISTE_DEPS"

if [ ! -f "$FICHIER_CONF" ]
then
  FN_ANOMALIE $EX_CONFIG "Configuration introuvable : $FICHIER_CONF"
fi

if [ ! -d "$SRC_DIR" ] || [ ! -f "$MAP_PERM" ]
then
  FN_ANOMALIE $EX_NOINPUT "Source ou dictionnaire permanent introuvable."
fi

FN_COPIER_ALLOWLIST
FN_FILTRER_PRIVE

echo "3. Sanitisation du contenu (Couche 1 permanente)..."
FN_SUBSTITUER_CONTENU "$MAP_PERM"

if [ "$ANON_INTERNE" = "true" ]
then
  if [ -z "$MAP_RFC" ] || [ ! -f "$MAP_RFC" ]
  then
    FN_ANOMALIE $EX_NOINPUT "Couche 2 active mais --map-rfc absent."
  fi
  echo "   Sanitisation du contenu (Couche 2 RFC1918 active)..."
  FN_SUBSTITUER_CONTENU "$MAP_RFC"
fi

FN_RENOMMER_CHEMINS "$MAP_PERM"
FN_GENERER_INDEX
FN_CONTROLER_FUITES

exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
