#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : infra-ops-pull.bash
# Description  : Pull Git lecture seule (--ff-only) sur le controleur Ansible.
# Usage        : infra-ops-pull.bash [--dry-run] [-h|--help] [-v|--version]
# Dependances  : bash, readlink, dirname, git, timeout
#
################################################################################

# ------------------------------------ #
#    DEBUT      infra-ops-pull         #
# ------------------------------------ #

# Dependances #
SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/infra-ops-pull.conf"

if [ -f "$FICHIER_CONF" ]
then
  . "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="infra-ops-pull"
VERSION_SCRIPT="1.0.0"

MODE_DRY_RUN=0
LISTE_DEPS="readlink dirname git timeout"

# Valeurs par defaut si absentes de infra-ops-pull.conf
FORGE_HOST="${FORGE_HOST:-198.18.20.10}"
FORGE_PORT="${FORGE_PORT:-22}"
TCP_TIMEOUT="${TCP_TIMEOUT:-5}"
REPOS_RO="${REPOS_RO:-/opt/infra-ops}"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_IOERR=74

NB_OK=0
NB_ERR=0
DEPOT=""
OUT_PULL=""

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
  echo "  --dry-run      Teste la connectivite et l'etat sans git pull."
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

# @description Teste l'accessibilite TCP de la forge avant tout git pull.
# @arg $1 string Hote ou IP de la forge.
# @arg $2 int Port TCP SSH de la forge.
# @stdout Aucun.
# @exitcode 0 Forge joignable.
# @exitcode 1 Forge injoignable (ex: cluster eteint la nuit).
# @example FN_TEST_FORGE "$FORGE_HOST" "$FORGE_PORT"
FN_TEST_FORGE()
{
  if timeout "$TCP_TIMEOUT" bash -c "exec 3<>/dev/tcp/$1/$2" >/dev/null 2>&1
  then
    return 0
  fi
  return 1
}

# @description Synchronise un depot Git local en lecture seule (--ff-only).
# @arg $1 string Chemin absolu du depot local.
# @stdout Statut court de synchronisation.
# @exitcode 0 Synchronisation reussie ou simulee.
# @exitcode 1 Echec de verification ou de git pull.
# @example FN_PULL_DEPOT "/opt/infra-ops"
FN_PULL_DEPOT()
{
  if [ ! -d "$1/.git" ]
  then
    echo "[ERREUR] Depot Git introuvable : $1" >&2
    return 1
  fi

  if [ "$MODE_DRY_RUN" -eq 1 ]
  then
    echo "[DRY-RUN] git -C $1 pull --ff-only"
    return 0
  fi

  OUT_PULL=$(git -C "$1" pull --ff-only 2>&1)
  if [ $? -eq 0 ]
  then
    echo "[OK] $1"
    return 0
  fi

  echo "[ERREUR] Echec git pull --ff-only sur $1 : $OUT_PULL" >&2
  return 1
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

if ! FN_TEST_FORGE "$FORGE_HOST" "$FORGE_PORT"
then
  echo "[SKIPPED] Forge injoignable ($FORGE_HOST:$FORGE_PORT) : pull reporte."
  exit $EX_OK
fi

for DEPOT in $REPOS_RO
do
  if FN_PULL_DEPOT "$DEPOT"
  then
    NB_OK=$((NB_OK + 1))
  else
    NB_ERR=$((NB_ERR + 1))
  fi
done

if [ "$NB_ERR" -gt 0 ]
then
  FN_ANOMALIE $EX_IOERR "Termine avec $NB_ERR erreur(s) ($NB_OK OK)."
fi

exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
