#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : sync-drive.bash
# Description  : Synchronise un dossier texte vers Google Drive en Google Docs
#                de maniere incrementale par cache d'empreintes SHA-256.
# Usage        : sync-drive.bash --mode cmdb|public --src DIR --remote-dir DIR
#                --rclone-conf FILE [--prefix NOM] [--cache-dir DIR]
#                [--force-full] [--dry-run]
# Dependances  : bash, readlink, dirname, basename, find, grep, sed, awk, cp,
#                mv, rm, mkdir, mktemp, sort, wc, sha256sum, rclone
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
  # shellcheck source=/dev/null
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="sync-drive"
VERSION_SCRIPT="1.1.0"
LISTE_DEPS="readlink dirname basename find grep sed awk cp mv rm mkdir mktemp"
LISTE_DEPS="$LISTE_DEPS sort wc sha256sum rclone"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_IOERR=74
EX_CONFIG=78

# Valeurs de repli si absentes du fichier .conf
RCLONE_REMOTE="${RCLONE_REMOTE:-gdrive}"
EXCLURE_DIRS="${EXCLURE_DIRS:-.git .forgejo .mirror_stage}"
CACHE_DIR="${CACHE_DIR:-${HOME:-/tmp}/.cache/sync-drive}"
RCLONE_TRANSFERS="${RCLONE_TRANSFERS:-4}"
RCLONE_CHECKERS="${RCLONE_CHECKERS:-8}"

MODE_SYNC=""
SRC_DIR=""
REMOTE_DIR=""
RCLONE_CONF=""
PREFIX_NOM=""
MODE_DRY_RUN=0
MODE_FORCE_FULL=0
ATTEND_VAL=""
TMP_WORK=""
TMP_EXPORT=""
FIC_CACHE=""
FIC_NEW_STATE=""
FIC_TO_COPY=""
FIC_TO_DEL=""
NB_PREP=0
NB_COPY=0
NB_DEL=0
OPT_RCLONE_DRY=()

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
  echo "        --rclone-conf FILE [--prefix NOM] [--cache-dir DIR] \\"
  echo "        [--force-full] [--dry-run]"
  echo "  --mode cmdb|public  Mode CMDB ou depot public."
  echo "  --src DIR           Dossier source local."
  echo "  --remote-dir DIR    Dossier cible dans Google Drive."
  echo "  --rclone-conf FILE  Fichier rclone.conf ephemere."
  echo "  --prefix NOM        Prefixe des titres (obligatoire en mode public)."
  echo "  --cache-dir DIR     Repertoire du cache SHA-256 persistant."
  echo "  --force-full        Force un rclone sync complet et recree le cache."
  echo "  --dry-run           Simule sans modifier Drive ni le cache SHA-256."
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

# @description Supprime le repertoire temporaire de travail et de staging.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example trap FN_NETTOYER EXIT INT TERM
FN_NETTOYER()
{
  if [ -n "$TMP_WORK" ] && [ -d "$TMP_WORK" ]
  then
    rm -rf "$TMP_WORK"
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
  TMP_WORK=$(mktemp -d)
  TMP_EXPORT="$TMP_WORK/export"
  mkdir -p "$TMP_EXPORT"

  FIC_IDX_PUB="$TMP_EXPORT/00-INDEX-$PREFIX_NOM.txt"

  if [ "$MODE_SYNC" = "public" ]
  then
    echo "# Index depot public : $PREFIX_NOM" > "$FIC_IDX_PUB"
    echo "" >> "$FIC_IDX_PUB"
    echo "| Document Drive | Chemin dans le depot |" >> "$FIC_IDX_PUB"
    echo "| :--- | :--- |" >> "$FIC_IDX_PUB"
  fi

  SRC_PROPRE="${SRC_DIR%/}"

  while IFS= read -r FIC
  do
    REL_CHEM="${FIC#"$SRC_PROPRE"/}"

    if FN_EST_EXCLU "$REL_CHEM"
    then
      continue
    fi

    if ! grep -Iq . "$FIC" 2>/dev/null
    then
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
  done < <(find "$SRC_PROPRE" -type f | LC_ALL=C sort)

  echo "[OK] Staging Google Drive pret : $NB_PREP fichier(s) ($MODE_SYNC)."
}

# @description Calcule le manifeste SHA-256 du staging et les listes delta.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Si le calcul reussit.
# @exitcode 74 En cas d'erreur disque.
# @example FN_CALCULER_DELTA
FN_CALCULER_DELTA()
{
  CLE_CACHE=$(printf "%s_%s_%s" "$RCLONE_REMOTE" "$MODE_SYNC" "$REMOTE_DIR" \
    | sed 's|[^A-Za-z0-9._-]|_|g')
  FIC_CACHE="$CACHE_DIR/$CLE_CACHE.sha256"
  FIC_NEW_STATE="$TMP_WORK/new.sha256"
  FIC_TO_COPY="$TMP_WORK/to_copy.list"
  FIC_TO_DEL="$TMP_WORK/to_del.list"

  : > "$FIC_NEW_STATE"
  : > "$FIC_TO_COPY"
  : > "$FIC_TO_DEL"

  (
    cd "$TMP_EXPORT" || exit $EX_IOERR
    while IFS= read -r REL_T
    do
      HASH_T=$(sha256sum "$REL_T" | awk '{print $1}')
      printf "%s\t%s\n" "$REL_T" "$HASH_T"
    done < <(find . -type f | sed 's|^\./||' | LC_ALL=C sort)
  ) > "$FIC_NEW_STATE"

  if [ $MODE_FORCE_FULL -eq 1 ] || [ ! -s "$FIC_CACHE" ]
  then
    return $EX_OK
  fi

  awk -F'\t' -v f_copy="$FIC_TO_COPY" -v f_del="$FIC_TO_DEL" '
    NR == FNR {
      old[$1] = $2
      next
    }
    {
      seen[$1] = 1
      if (!($1 in old) || old[$1] != $2) {
        print $1 > f_copy
      }
    }
    END {
      for (k in old) {
        if (!(k in seen)) {
          print k > f_del
        }
      }
    }
  ' "$FIC_CACHE" "$FIC_NEW_STATE"

  NB_COPY=$(wc -l < "$FIC_TO_COPY" | awk '{print $1}')
  NB_DEL=$(wc -l < "$FIC_TO_DEL" | awk '{print $1}')
}

# @description Enregistre le nouveau manifeste SHA-256 dans le cache persistant.
# @arg Aucun.
# @stdout Statut en mode dry-run.
# @exitcode 0 Si la sauvegarde reussit.
# @exitcode 74 Si l'ecriture du cache echoue.
# @example FN_SAUVER_CACHE
FN_SAUVER_CACHE()
{
  if [ $MODE_DRY_RUN -eq 1 ]
  then
    echo "[DRY-RUN] Cache SHA-256 non modifie : $FIC_CACHE"
    return $EX_OK
  fi

  if ! mkdir -p "$CACHE_DIR"
  then
    FN_ANOMALIE $EX_IOERR "Impossible de creer le dossier cache : $CACHE_DIR"
  fi

  FIC_CACHE_TMP="$CACHE_DIR/.tmp.$$.sha256"
  if ! cp "$FIC_NEW_STATE" "$FIC_CACHE_TMP" || ! mv -f "$FIC_CACHE_TMP" "$FIC_CACHE"
  then
    rm -f "$FIC_CACHE_TMP"
    FN_ANOMALIE $EX_IOERR "Echec mise a jour cache SHA-256 : $FIC_CACHE"
  fi
}

# @description Lance une synchronisation complete rclone sync vers Google Drive.
# @arg Aucun.
# @stdout Statut de la synchronisation complete.
# @exitcode 0 Si la synchro reussit.
# @exitcode 74 Si rclone echoue.
# @example FN_SYNC_COMPLET
FN_SYNC_COMPLET()
{
  if [ $MODE_FORCE_FULL -eq 1 ]
  then
    echo "[INFO] Synchronisation complete forcee (--force-full)."
  else
    echo "[INFO] Premier run ou cache absent : synchronisation complete initiale."
  fi

  if ! rclone sync "$TMP_EXPORT" "$RCLONE_REMOTE:$REMOTE_DIR" \
    --config "$RCLONE_CONF" \
    --drive-import-formats txt \
    --drive-export-formats txt \
    --drive-allow-import-name-change \
    --ignore-size \
    --transfers "$RCLONE_TRANSFERS" \
    --checkers "$RCLONE_CHECKERS" \
    "${OPT_RCLONE_DRY[@]}"
  then
    FN_ANOMALIE $EX_IOERR "Echec rclone sync vers $RCLONE_REMOTE:$REMOTE_DIR"
  fi

  FN_SAUVER_CACHE
  echo "[OK] Google Drive synchronise (complet) : $RCLONE_REMOTE:$REMOTE_DIR"
}

# @description Lance la synchronisation incrementale SHA-256 vers Google Drive.
# @arg Aucun.
# @stdout Resume des fichiers envoyes ou supprimes.
# @exitcode 0 Si la synchro reussit.
# @exitcode 74 Si rclone echoue.
# @example FN_POUSSER_DRIVE
FN_POUSSER_DRIVE()
{
  if [ $MODE_DRY_RUN -eq 1 ]
  then
    OPT_RCLONE_DRY=(--dry-run)
  fi

  if [ $MODE_FORCE_FULL -eq 1 ] || [ ! -s "$FIC_CACHE" ]
  then
    FN_SYNC_COMPLET
    return $EX_OK
  fi

  if [ "$NB_COPY" -eq 0 ] && [ "$NB_DEL" -eq 0 ]
  then
    echo "[OK] Aucun changement detecte (cache SHA-256 a jour, 0 appel Drive)."
    return $EX_OK
  fi

  echo "[INFO] Delta SHA-256 : $NB_COPY a envoyer, $NB_DEL a supprimer."

  if [ "$NB_COPY" -gt 0 ]
  then
    # --ignore-times garantit la mise a jour des docs dont le hash a change
    if ! rclone copy "$TMP_EXPORT" "$RCLONE_REMOTE:$REMOTE_DIR" \
      --config "$RCLONE_CONF" \
      --files-from-raw "$FIC_TO_COPY" \
      --drive-import-formats txt \
      --drive-export-formats txt \
      --drive-allow-import-name-change \
      --ignore-size \
      --ignore-times \
      --transfers "$RCLONE_TRANSFERS" \
      --checkers "$RCLONE_CHECKERS" \
      "${OPT_RCLONE_DRY[@]}"
    then
      FN_ANOMALIE $EX_IOERR "Echec rclone copy incremental vers $RCLONE_REMOTE:$REMOTE_DIR"
    fi
  fi

  if [ "$NB_DEL" -gt 0 ]
  then
    if ! rclone delete "$RCLONE_REMOTE:$REMOTE_DIR" \
      --config "$RCLONE_CONF" \
      --files-from-raw "$FIC_TO_DEL" \
      --drive-export-formats txt \
      "${OPT_RCLONE_DRY[@]}"
    then
      FN_ANOMALIE $EX_IOERR "Echec rclone delete incremental sur $RCLONE_REMOTE:$REMOTE_DIR"
    fi

    rclone rmdirs "$RCLONE_REMOTE:$REMOTE_DIR" \
      --config "$RCLONE_CONF" \
      --leave-root \
      "${OPT_RCLONE_DRY[@]}" >/dev/null 2>&1 || true
  fi

  FN_SAUVER_CACHE
  echo "[OK] Google Drive synchronise (incremental : +$NB_COPY / -$NB_DEL) : $RCLONE_REMOTE:$REMOTE_DIR"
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
    elif [ "$ATTEND_VAL" = "cache" ]
    then
      CACHE_DIR="$ARG"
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
  if [ "$ARG" = "--force-full" ]
  then
    MODE_FORCE_FULL=1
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
  if [ "$ARG" = "--cache-dir" ]
  then
    ATTEND_VAL="cache"
    continue
  fi
  FN_ANOMALIE $EX_USAGE "Argument invalide : $ARG"
done

if [ -n "$ATTEND_VAL" ]
then
  FN_ANOMALIE $EX_USAGE "Valeur manquante pour l'option --$ATTEND_VAL."
fi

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
FN_CALCULER_DELTA
FN_POUSSER_DRIVE

exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
