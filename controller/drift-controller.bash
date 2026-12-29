#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : drift-controller.bash
# Description  : Audit de derive autonome Couche 2 (Ansible) et Couche 3 (30j).
# Usage        : drift-controller.bash [--dry-run] [-h|--help] [-v|--version]
# Dependances  : bash, readlink, dirname, basename, ansible-playbook, find,
#                date, awk, grep, sort, paste, mktemp, mkdir, chmod, rm, cp
#
################################################################################

# ------------------------------------ #
#    DEBUT      drift-controller       #
# ------------------------------------ #

# Dependances #
SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/drift-controller.conf"

if [ -f "$FICHIER_CONF" ]
then
  . "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="drift-controller"
VERSION_SCRIPT="1.0.0"

MODE_DRY_RUN=0
LISTE_DEPS="readlink dirname basename ansible-playbook find date awk grep sort"
LISTE_DEPS="$LISTE_DEPS paste mktemp mkdir chmod rm cp"

# Valeurs par defaut si absentes de drift-controller.conf
INFRA_OPS_DIR="${INFRA_OPS_DIR:-/opt/infra-ops}"
PLAYBOOK_PROBE="${PLAYBOOK_PROBE:-$INFRA_OPS_DIR/ansible/playbooks/drift-probe.yml}"
SNAPSHOTS_DIR="${SNAPSHOTS_DIR:-$INFRA_OPS_DIR/snapshots}"
DRIFT_REPORT="${DRIFT_REPORT:-/var/log/infra-ops/drift-report.md}"
SNAPSHOT_MAX_AGE_DAYS="${SNAPSHOT_MAX_AGE_DAYS:-30}"
DIR_RAM="${DIR_RAM:-/dev/shm}"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_SOFTWARE=70

TMP_PROBE_DIR=""
DATE_EXEC=""
NOW_EPOCH=0
NB_DERIVES=0
NB_HORS_LIGNE=0
NB_OK_L2=0
NB_OK_L3=0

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
  echo "Usage : $NOM_SCRIPT [--dry-run] [-h|--help] [-v|--version]"
  echo "  --dry-run      Verifie les chemins et affiche la config sans executer."
  echo "  -h, --help     Affiche cette aide."
  echo "  -v, --version  Affiche la version."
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
  exit "$1"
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
    if ! command -v "$DEP" >/dev/null 2>&1
    then
      FN_ANOMALIE $EX_UNAVAILABLE "Dependance manquante : $DEP"
    fi
  done
}

# @description Supprime le repertoire temporaire de sonde en RAM.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example trap FN_NETTOYER EXIT INT TERM
FN_NETTOYER()
{
  if [ -n "$TMP_PROBE_DIR" ] && [ -d "$TMP_PROBE_DIR" ]
  then
    rm -rf "$TMP_PROBE_DIR"
  fi
}

# @description Analyse les fichiers .probe produits par drift-probe.yml.
# @arg $1 string Fichier de rapport Markdown a completer.
# @stdout Aucun (ecrit dans $1).
# @exitcode 0 Toujours.
# @example FN_ANALYSER_COUCHE2 "$TMP_REPORT"
FN_ANALYSER_COUCHE2()
{
  RPT_FIC="$1"

  echo "## 1. Couche 2 - Sonde Ansible (OS, ports, systemd)" >> "$RPT_FIC"
  echo "" >> "$RPT_FIC"
  echo "| Machine | Statut | OS detecte | Ports ouverts | Services en echec |" >> "$RPT_FIC"
  echo "| :--- | :---: | :--- | :--- | :--- |" >> "$RPT_FIC"

  for PF in "$TMP_PROBE_DIR"/*.probe
  do
    if [ ! -f "$PF" ]
    then
      continue
    fi

    HOTE=$(basename "$PF" .probe)
    if grep -qx 'UNREACHABLE' "$PF"
    then
      NB_HORS_LIGNE=$((NB_HORS_LIGNE + 1))
      echo "| $HOTE | SKIPPED | - | - | Hote eteint ou injoignable |" >> "$RPT_FIC"
      continue
    fi

    OS_VAL=$(awk -F'=' '/^OS=/{print $2; exit}' "$PF")
    PORTS_VAL=$(awk -F'=' '/^PORT=/{print $2}' "$PF" | sort -u | paste -sd ', ' -)
    FAILS_VAL=$(awk -F'=' '/^FAIL=/{print $2}' "$PF" | sort -u | paste -sd ', ' -)

    if [ -z "$OS_VAL" ]
    then
      OS_VAL="inconnu"
    fi
    if [ -z "$PORTS_VAL" ]
    then
      PORTS_VAL="-"
    fi

    if [ -n "$FAILS_VAL" ]
    then
      NB_DERIVES=$((NB_DERIVES + 1))
      echo "| $HOTE | DERIVE | $OS_VAL | $PORTS_VAL | $FAILS_VAL |" >> "$RPT_FIC"
    else
      NB_OK_L2=$((NB_OK_L2 + 1))
      echo "| $HOTE | OK | $OS_VAL | $PORTS_VAL | aucun |" >> "$RPT_FIC"
    fi
  done

  echo "" >> "$RPT_FIC"
}

# @description Controle la fraicheur des snapshots Niveau 3 (seuil en jours).
# @arg $1 string Fichier de rapport Markdown a completer.
# @stdout Aucun (ecrit dans $1).
# @exitcode 0 Toujours.
# @example FN_ANALYSER_COUCHE3 "$TMP_REPORT"
FN_ANALYSER_COUCHE3()
{
  RPT_FIC="$1"

  echo "## 2. Couche 3 - Fraicheur des snapshots chiffres (seuil ${SNAPSHOT_MAX_AGE_DAYS}j)" >> "$RPT_FIC"
  echo "" >> "$RPT_FIC"
  echo "| Dossier snapshot | Dernier fichier | Age (j) | Statut |" >> "$RPT_FIC"
  echo "| :--- | :--- | :---: | :---: |" >> "$RPT_FIC"

  if [ ! -d "$SNAPSHOTS_DIR" ]
  then
    echo "| (aucun dossier snapshots) | - | - | OK |" >> "$RPT_FIC"
    echo "" >> "$RPT_FIC"
    return 0
  fi

  for SDIR in "$SNAPSHOTS_DIR"/*
  do
    if [ ! -d "$SDIR" ]
    then
      continue
    fi
    SNAME=$(basename "$SDIR")

    LATEST_LINE=$(find "$SDIR" -maxdepth 2 -type f ! -name '.gitkeep' ! -name 'README*' \
      -printf '%T@ %f\n' 2>/dev/null | sort -nr | head -n 1)

    if [ -z "$LATEST_LINE" ]
    then
      NB_DERIVES=$((NB_DERIVES + 1))
      echo "| $SNAME | (aucun snapshot) | - | DERIVE |" >> "$RPT_FIC"
      continue
    fi

    F_EPOCH=$(echo "$LATEST_LINE" | awk '{printf "%.0f", $1}')
    F_NAME=$(echo "$LATEST_LINE" | awk '{print $2}')
    AGE_J=$(( (NOW_EPOCH - F_EPOCH) / 86400 ))

    if [ "$AGE_J" -gt "$SNAPSHOT_MAX_AGE_DAYS" ]
    then
      NB_DERIVES=$((NB_DERIVES + 1))
      echo "| $SNAME | $F_NAME | $AGE_J | DERIVE |" >> "$RPT_FIC"
    else
      NB_OK_L3=$((NB_OK_L3 + 1))
      echo "| $SNAME | $F_NAME | $AGE_J | OK |" >> "$RPT_FIC"
    fi
  done

  echo "" >> "$RPT_FIC"
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

for ARG in "$@"
do
  case "$ARG" in
    -h|--help)
      FN_AIDE
      exit $EX_OK
      ;;
    -v|--version)
      echo "$NOM_SCRIPT version $VERSION_SCRIPT"
      exit $EX_OK
      ;;
    --dry-run)
      MODE_DRY_RUN=1
      ;;
    *)
      FN_ANOMALIE $EX_USAGE "Argument inconnu : $ARG"
      ;;
  esac
done

FN_VERIFIER_DEPS "$LISTE_DEPS"

if [ ! -f "$PLAYBOOK_PROBE" ]
then
  FN_ANOMALIE $EX_NOINPUT "Playbook de sonde introuvable : $PLAYBOOK_PROBE"
fi

if [ "$MODE_DRY_RUN" -eq 1 ]
then
  echo "[DRY-RUN] Playbook  : $PLAYBOOK_PROBE"
  echo "[DRY-RUN] Snapshots : $SNAPSHOTS_DIR (seuil ${SNAPSHOT_MAX_AGE_DAYS}j)"
  echo "[DRY-RUN] Rapport   : $DRIFT_REPORT"
  exit $EX_OK
fi

trap FN_NETTOYER EXIT INT TERM
umask 077

TMP_PROBE_DIR=$(mktemp -d "$DIR_RAM/driftctrl.XXXXXX")
chmod 700 "$TMP_PROBE_DIR"
DATE_EXEC=$(date +"%Y-%m-%d %H:%M")
NOW_EPOCH=$(date +%s)

cd "$INFRA_OPS_DIR" || FN_ANOMALIE $EX_NOINPUT "Dossier introuvable : $INFRA_OPS_DIR"

ansible-playbook "$PLAYBOOK_PROBE" -e "DRIFT_OUT_DIR=$TMP_PROBE_DIR" >/dev/null 2>&1 || true

TMP_REPORT="$TMP_PROBE_DIR/report.md"
{
  echo "# Rapport de derive autonome (controleur)"
  echo ""
  echo "* **Date d'execution :** $DATE_EXEC"
  echo "* **Source :** $INFRA_OPS_DIR"
  echo ""
} > "$TMP_REPORT"

FN_ANALYSER_COUCHE2 "$TMP_REPORT"
FN_ANALYSER_COUCHE3 "$TMP_REPORT"

{
  echo "## Synthese"
  echo ""
  echo "* **Couche 2 OK :** $NB_OK_L2 | **Hors ligne (ignores) :** $NB_HORS_LIGNE"
  echo "* **Couche 3 OK :** $NB_OK_L3 | **Derives detectees :** $NB_DERIVES"
} >> "$TMP_REPORT"

mkdir -p "$(dirname "$DRIFT_REPORT")"
cp "$TMP_REPORT" "$DRIFT_REPORT"
chmod 0640 "$DRIFT_REPORT"

echo "[INFO] Rapport genere : $DRIFT_REPORT ($NB_DERIVES derive(s), $NB_HORS_LIGNE hors ligne)"
exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
