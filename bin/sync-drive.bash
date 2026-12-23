#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : sync-drive.bash
# Description  : Synchronise un dossier texte vers Google Drive en Google Docs.
# Usage        : sync-drive.bash --mode cmdb|public --src DIR --remote-dir DIR
#                --rclone-conf FILE [--prefix NOM] [--dry-run]
# Dependances  : bash, readlink, dirname, basename, find, grep, sed, cp, rm,
#                mkdir, mktemp, sort, rclone
#
################################################################################

# ------------------------------------ #
#    DEBUT      sync-drive             #
# ------------------------------------ #

# Dependances #

SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/sync-drive.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="sync-drive"
VERSION_SCRIPT="1.0.0"
LISTE_DEPS="readlink dirname basename find grep sed cp rm mkdir mktemp sort"
LISTE_DEPS="$LISTE_DEPS rclone"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_IOERR=74
EX_CONFIG=78

MODE_SYNC=""
SRC_DIR=""
REMOTE_DIR=""
RCLONE_CONF=""
PREFIX_NOM=""
MODE_DRY_RUN=0
ATTEND_VAL=""
TMP_EXPORT=""
OPT_DRY=""
NB_PREP=0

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
  echo "Usage : $NOM_SCRIPT --mode cmdb|public --src DIR --remote-dir DIR \\"
  echo "        --rclone-conf FILE [--prefix NOM] [--dry-run]"
  echo "  --mode cmdb|public  Mode CMDB ou depot public."
  echo "  --src DIR           Dossier source local."
  echo "  --remote-dir DIR    Dossier cible dans Google Drive."
  echo "  --rclone-conf FILE  Fichier rclone.conf ephemere."
  echo "  --prefix NOM        Prefixe des titres (obligatoire en mode public)."
  echo "  --dry-run           Simule rclone sync sans modifier Drive."
  echo "  -h, --help          Affiche cette aide."
  echo "  -v, --version       Affiche la version."
}

# @description Affiche une erreur sur stderr et quitte le script.
# @arg $1 int Code de sortie sysexits.
# @arg $2 string Message d'erreur.
# @stdout Aucun.
# @exitcode $1 Code transmis.
# @example FN_ANOMALIE $EX_USAGE "Option invalide"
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

# @description Supprime le repertoire temporaire de staging export Drive.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example trap FN_NETTOYER EXIT INT TERM
FN_NETTOYER()
{
  if [ -n "$TMP_EXPORT" ] && [ -d "$TMP_EXPORT" ]
  then
    rm -rf "$TMP_EXPORT"
  fi
}

# @description Verifie si un chemin relatif appartient a un dossier exclu.
# @arg $1 string Chemin relatif du fichier.
# @stdout Aucun.
# @exitcode 0 Si exclu, 1 sinon.
# @example FN_EST_EXCLU ".git/config"
FN_EST_EXCLU()
{
  for DIR_EX in $EXCLURE_DIRS
  do
    case "$1" in
      "$DIR_EX"/*|*/"$DIR_EX"/*)
        return 0
        ;;
    esac
  done
  return 1
}

# @description Prepare l'arborescence .txt pour import Google Docs via rclone.
# @arg Aucun.
# @stdout Nombre de fichiers prepares.
# @exitcode 0 Si la preparation reussit.
# @example FN_PREPARER_STAGING
FN_PREPARER_STAGING()
{
  TMP_EXPORT=$(mktemp -d)
  FIC_IDX_PUB="$TMP_EXPORT/00-INDEX-$PREFIX_NOM.txt"

  if [ "$MODE_SYNC" = "public" ]
  then
    echo "# Index depot public : $PREFIX_NOM" > "$FIC_IDX_PUB"
    echo "" >> "$FIC_IDX_PUB"
    echo "| Document Drive | Chemin dans le depot |" >> "$FIC_IDX_PUB"
    echo "| :--- | :--- |" >> "$FIC_IDX_PUB"
  fi

  OLD_IFS="$IFS"
  IFS='
'
  for FIC in $(find "$SRC_DIR" -type f | LC_ALL=C sort)
  do
    IFS="$OLD_IFS"
    REL_CHEM=$(echo "$FIC" | sed "s|^$SRC_DIR/||")

    if FN_EST_EXCLU "$REL_CHEM"
    then
      IFS='
'
      continue
    fi

    if ! grep -Iq . "$FIC" 2>/dev/null
    then
      IFS='
'
      continue
    fi

    SOUS_DIR=$(dirname "$REL_CHEM")
    BASE_F=$(basename "$FIC")

    case "$BASE_F" in
      *.md)
        TITRE_DOC=$(basename "$BASE_F" .md)
        ;;
      *.csv)
        TITRE_DOC="$(basename "$BASE_F" .csv)-csv"
        ;;
      *)
        TITRE_DOC="$BASE_F"
        ;;
    esac

    if [ "$MODE_SYNC" = "public" ]
    then
      TITRE_DOC="$PREFIX_NOM--$TITRE_DOC"
      echo "| \`$TITRE_DOC\` | \`$REL_CHEM\` |" >> "$FIC_IDX_PUB"
    fi

    if [ "$SOUS_DIR" = "." ]
    then
      DEST_FIC="$TMP_EXPORT/$TITRE_DOC.txt"
    else
      mkdir -p "$TMP_EXPORT/$SOUS_DIR"
      DEST_FIC="$TMP_EXPORT/$SOUS_DIR/$TITRE_DOC.txt"
    fi

    cp -p "$FIC" "$DEST_FIC"
    NB_PREP=$((NB_PREP + 1))

    IFS='
'
  done
  IFS="$OLD_IFS"

  echo "[OK] Staging Google Drive pret : $NB_PREP fichier(s) ($MODE_SYNC)."
}

# @description Lance la synchronisation rclone vers Google Drive en Google Docs.
# @arg Aucun.
# @stdout Statut de la synchronisation rclone.
# @exitcode 0 Si la synchro reussit.
# @exitcode 74 Si rclone echoue.
# @example FN_POUSSER_DRIVE
FN_POUSSER_DRIVE()
{
  if [ $MODE_DRY_RUN -eq 1 ]
  then
    OPT_DRY="--dry-run"
  fi

  # Conversion .txt -> Google Docs sans doublons (export-formats txt assorti)
  if ! rclone sync "$TMP_EXPORT" "$RCLONE_REMOTE:$REMOTE_DIR" \
    --config "$RCLONE_CONF" \
    --drive-import-formats txt \
    --drive-export-formats txt \
    --drive-allow-import-name-change \
    --ignore-size \
    $OPT_DRY
  then
    FN_ANOMALIE $EX_IOERR "Echec rclone sync vers $RCLONE_REMOTE:$REMOTE_DIR"
  fi

  echo "[OK] Google Drive synchronise : $RCLONE_REMOTE:$REMOTE_DIR"
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

trap FN_NETTOYER EXIT INT TERM

for ARG in "$@"
do
  if [ -n "$ATTEND_VAL" ]
  then
    if [ "$ATTEND_VAL" = "mode" ]
    then
      MODE_SYNC="$ARG"
    elif [ "$ATTEND_VAL" = "src" ]
    then
      SRC_DIR="$ARG"
    elif [ "$ATTEND_VAL" = "remote" ]
    then
      REMOTE_DIR="$ARG"
    elif [ "$ATTEND_VAL" = "conf" ]
    then
      RCLONE_CONF="$ARG"
    elif [ "$ATTEND_VAL" = "prefix" ]
    then
      PREFIX_NOM="$ARG"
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
  if [ "$ARG" = "--dry-run" ]
  then
    MODE_DRY_RUN=1
    continue
  fi
  if [ "$ARG" = "--mode" ]
  then
    ATTEND_VAL="mode"
    continue
  fi
  if [ "$ARG" = "--src" ]
  then
    ATTEND_VAL="src"
    continue
  fi
  if [ "$ARG" = "--remote-dir" ]
  then
    ATTEND_VAL="remote"
    continue
  fi
  if [ "$ARG" = "--rclone-conf" ]
  then
    ATTEND_VAL="conf"
    continue
  fi
  if [ "$ARG" = "--prefix" ]
  then
    ATTEND_VAL="prefix"
    continue
  fi
  FN_ANOMALIE $EX_USAGE "Argument invalide : $ARG"
done

if [ "$MODE_SYNC" != "cmdb" ] && [ "$MODE_SYNC" != "public" ]
then
  FN_AIDE
  FN_ANOMALIE $EX_USAGE "Mode attendu : cmdb ou public."
fi

if [ -z "$SRC_DIR" ] || [ -z "$REMOTE_DIR" ] || [ -z "$RCLONE_CONF" ]
then
  FN_AIDE
  FN_ANOMALIE $EX_USAGE "Options --src, --remote-dir et --rclone-conf requises."
fi

if [ "$MODE_SYNC" = "public" ] && [ -z "$PREFIX_NOM" ]
then
  FN_ANOMALIE $EX_USAGE "Option --prefix obligatoire en mode public."
fi

FN_VERIFIER_DEPS "$LISTE_DEPS"

if [ ! -f "$FICHIER_CONF" ]
then
  FN_ANOMALIE $EX_CONFIG "Configuration introuvable : $FICHIER_CONF"
fi

if [ ! -d "$SRC_DIR" ] || [ ! -f "$RCLONE_CONF" ]
then
  FN_ANOMALIE $EX_NOINPUT "Dossier source ou rclone.conf introuvable."
fi

FN_PREPARER_STAGING
FN_POUSSER_DRIVE

exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
