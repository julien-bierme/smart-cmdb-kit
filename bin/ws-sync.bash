#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : ws-sync.bash
# Description  : Synchronise les organisations et depots Forgejo en local.
# Usage        : ws-sync.bash [organisation] [--dry-run] [-h] [-v]
# Dependances  : bash, readlink, dirname, awk, grep, cmp, cp, rm, mkdir,
#                mktemp, chmod, curl, jq, git, ansible-vault, ssh
#
################################################################################

# ------------------------------------ #
#    DEBUT      ws-sync                #
# ------------------------------------ #

# Dependances #

SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/ws-sync.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="ws-sync"
VERSION_SCRIPT="1.0.0"
MODE_DRY_RUN=0
FILTRE_ORG=""
LISTE_DEPS="readlink dirname awk grep cmp cp rm mkdir mktemp chmod curl jq"
LISTE_DEPS="$LISTE_DEPS git ansible-vault ssh"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_DATAERR=65
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_IOERR=74
EX_CONFIG=78

TMP_DIR_RAM=""
TMP_VAULT_PASS=""
TMP_ENV=""
SSH_CTL=""
API_BASE=""
FORGEJO_API_TOKEN=""

NB_CLONES=0
NB_MAJ=0
NB_IGNORES=0
NB_ERREURS=0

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
  echo "Usage : $NOM_SCRIPT [organisation] [--dry-run] [-h] [-v]"
  echo "  organisation  Limite la synchro a une seule organisation Forgejo."
  echo "  --dry-run     Simule les clones et pulls sans rien modifier."
  echo "  -h, --help    Affiche cette aide."
  echo "  -v, --version Affiche la version."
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

# @description Ferme le tunnel SSH ephemere et purge les fichiers RAM.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example trap FN_NETTOYER EXIT INT TERM
FN_NETTOYER()
{
  if [ -n "$SSH_CTL" ] && [ -S "$SSH_CTL" ]
  then
    ssh -S "$SSH_CTL" -O exit dummy >/dev/null 2>&1
  fi

  if [ -n "$TMP_DIR_RAM" ] && [ -d "$TMP_DIR_RAM" ]
  then
    rm -rf "$TMP_DIR_RAM"
  fi
}

# @description Dechiffre forgejo-api.vault.env en RAM uniquement.
# @arg Aucun.
# @stdout Invite de mot de passe sur stderr.
# @exitcode 0 Si le jeton est charge.
# @exitcode 65 Si le mot de passe ou le contenu est invalide.
# @example FN_CHARGER_API_TOKEN
FN_CHARGER_API_TOKEN()
{
  if [ ! -x "$VAULT_CLIENT" ]
  then
    FN_ANOMALIE $EX_NOINPUT "Client vault non executable : $VAULT_CLIENT"
  fi

  CONTENU_ENV=$(OPS_VAULT_KEY="admin" ansible-vault view \
    --vault-password-file "$VAULT_CLIENT" "$VAULT_API" 2>/dev/null)

  if [ $? -ne 0 ] || [ -z "$CONTENU_ENV" ]
  then
    FN_ANOMALIE $EX_DATAERR "Echec dechiffrement : $VAULT_API"
  fi

  FORGEJO_API_TOKEN=$(echo "$CONTENU_ENV" \
    | awk -F'=' '/^FORGEJO_API_TOKEN=/ {
        sub(/^FORGEJO_API_TOKEN=/, "", $0)
        gsub(/^"|"$/, "", $0)
        print $0
        exit
      }')
  CONTENU_ENV=""

  if [ -z "$FORGEJO_API_TOKEN" ]
  then
    FN_ANOMALIE $EX_DATAERR "FORGEJO_API_TOKEN absent dans $VAULT_API"
  fi
}

# @description Prepare l'endpoint API (HTTPS direct ou tunnel SSH loopback).
# @arg Aucun.
# @stdout Statut de connexion a l'API Forgejo.
# @exitcode 0 Si l'API repond en JSON.
# @exitcode 69 Si l'API est inaccessible ou bloquee par SSOwat.
# @example FN_PREPARER_API
FN_PREPARER_API()
{
  if [ "$USE_SSH_TUNNEL" = "true" ]
  then
    SSH_CTL="$TMP_DIR_RAM/fj_tunnel.sock"
    echo "Ouverture du tunnel SSH vers $YNH_SSH_ALIAS..."
    if ! ssh -fN -M -S "$SSH_CTL" \
      -L "127.0.0.1:$TUNNEL_LOCAL_PORT:127.0.0.1:6000" \
      "$YNH_SSH_ALIAS"
    then
      FN_ANOMALIE $EX_UNAVAILABLE "Echec tunnel SSH vers $YNH_SSH_ALIAS"
    fi
    API_BASE="http://127.0.0.1:$TUNNEL_LOCAL_PORT/api/v1"
  else
    API_BASE="$FORGEJO_API_URL"
  fi

  REP_VER=$(curl -sS -H "Authorization: token $FORGEJO_API_TOKEN" \
    "$API_BASE/version" 2>/dev/null)

  if ! echo "$REP_VER" | jq -e '.version' >/dev/null 2>&1
  then
    MSG_API="Reponse API Forgejo non JSON (SSOwat actif ?)."
    MSG_API="$MSG_API Passez USE_SSH_TUNNEL=\"true\" dans ws-sync.conf."
    FN_ANOMALIE $EX_UNAVAILABLE "$MSG_API"
  fi

  VER_FJ=$(echo "$REP_VER" | jq -r '.version')
  echo "[OK] Connecte a Forgejo $VER_FJ"
}

# @description Execute un appel GET authentifie sur l'API Forgejo.
# @arg $1 string Chemin relatif API (ex: /user/orgs?limit=50).
# @stdout Corps JSON de la reponse.
# @exitcode 0 Si le JSON est valide.
# @exitcode 74 Si l'appel echoue.
# @example JSON_ORGS=$(FN_API_GET "/user/orgs?limit=50")
FN_API_GET()
{
  REP_JSON=$(curl -sS -f -H "Authorization: token $FORGEJO_API_TOKEN" \
    "$API_BASE$1" 2>/dev/null)

  if [ $? -ne 0 ] || ! echo "$REP_JSON" | jq -e '.' >/dev/null 2>&1
  then
    FN_ANOMALIE $EX_IOERR "Echec appel API Forgejo : $1"
  fi

  echo "$REP_JSON"
}

# @description Clone ou met a jour un depot dans le Workspace NTFS.
# @arg $1 string Nom de l'organisation Forgejo.
# @arg $2 string Nom du depot.
# @stdout Statut du depot traite.
# @exitcode 0 Toujours (comptabilise les erreurs sans bloquer le reste).
# @example FN_SYNC_DEPOT "linux" "first-project"
FN_SYNC_DEPOT()
{
  ORG_DIR="$WORKSPACE_ROOT/$1"
  REPO_DIR="$ORG_DIR/$2"
  REPO_URL="$FORGEJO_SSH_BASE/$1/$2.git"

  if [ ! -d "$REPO_DIR/.git" ]
  then
    if [ $MODE_DRY_RUN -eq 1 ]
    then
      echo "[DRY-RUN] CLONE $1/$2 -> $REPO_DIR"
      NB_CLONES=$((NB_CLONES + 1))
      return $EX_OK
    fi

    mkdir -p "$ORG_DIR"
    if git clone "$REPO_URL" "$REPO_DIR"
    then
      git -C "$REPO_DIR" config core.filemode false
      echo "[CLONE OK] $1/$2"
      NB_CLONES=$((NB_CLONES + 1))
    else
      echo "[ERREUR] Echec clone : $1/$2" >&2
      NB_ERREURS=$((NB_ERREURS + 1))
    fi
    return $EX_OK
  fi

  if [ $MODE_DRY_RUN -eq 0 ]
  then
    git -C "$REPO_DIR" config core.filemode false
  fi

  STATUT_LOC=$(git -C "$REPO_DIR" status --porcelain)
  if [ -n "$STATUT_LOC" ]
  then
    echo "[IGNORE] $1/$2 : changements locaux non committes."
    NB_IGNORES=$((NB_IGNORES + 1))
    return $EX_OK
  fi

  if [ $MODE_DRY_RUN -eq 1 ]
  then
    echo "[DRY-RUN] PULL --ff-only $1/$2"
    NB_MAJ=$((NB_MAJ + 1))
    return $EX_OK
  fi

  if git -C "$REPO_DIR" pull --ff-only >/dev/null 2>&1
  then
    echo "[PULL OK] $1/$2"
    NB_MAJ=$((NB_MAJ + 1))
  else
    echo "[ERREUR] Pull ff-only impossible sur $1/$2 (divergence ?)" >&2
    NB_ERREURS=$((NB_ERREURS + 1))
  fi
}

# @description Synchronise le fichier AGENTS.md a la racine du Workspace.
# @arg Aucun.
# @stdout Statut de synchronisation de AGENTS.md.
# @exitcode 0 Toujours.
# @example FN_SYNC_AGENTS
FN_SYNC_AGENTS()
{
  if [ ! -f "$AGENTS_SRC" ]
  then
    return $EX_OK
  fi

  if [ -f "$AGENTS_DEST" ] && cmp -s "$AGENTS_SRC" "$AGENTS_DEST"
  then
    return $EX_OK
  fi

  if [ $MODE_DRY_RUN -eq 1 ]
  then
    echo "[DRY-RUN] Copie AGENTS.md -> $AGENTS_DEST"
    return $EX_OK
  fi

  cp -f "$AGENTS_SRC" "$AGENTS_DEST"
  echo "[MAJ] $AGENTS_DEST synchronise depuis core/smart-cmdb/AGENTS.md"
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
  if [ -z "$FILTRE_ORG" ]
  then
    FILTRE_ORG="$ARG"
    continue
  fi
  FN_ANOMALIE $EX_USAGE "Argument en trop : $ARG"
done

FN_VERIFIER_DEPS "$LISTE_DEPS"

if [ ! -f "$FICHIER_CONF" ]
then
  FN_ANOMALIE $EX_CONFIG "Configuration introuvable : $FICHIER_CONF"
fi

if [ ! -f "$VAULT_API" ]
then
  FN_ANOMALIE $EX_NOINPUT "Coffre API introuvable : $VAULT_API"
fi

FN_CHARGER_API_TOKEN
FN_PREPARER_API

LISTE_ORGS=$(FN_API_GET "/user/orgs?limit=50" | jq -r '.[].username' | sort)

if [ -z "$LISTE_ORGS" ]
then
  echo "Aucune organisation Forgejo accessible."
  exit $EX_OK
fi

for ORG in $LISTE_ORGS
do
  if [ -n "$FILTRE_ORG" ] && [ "$ORG" != "$FILTRE_ORG" ]
  then
    continue
  fi

  # Pagination jusqu'a 250 depots par organisation
  for PAGE in 1 2 3 4 5
  do
    LISTE_REPOS=$(FN_API_GET "/orgs/$ORG/repos?limit=50&page=$PAGE" \
      | jq -r '.[].name' | sort)

    if [ -z "$LISTE_REPOS" ]
    then
      break
    fi

    for REPO in $LISTE_REPOS
    do
      FN_SYNC_DEPOT "$ORG" "$REPO"
    done
  done
done

FN_SYNC_AGENTS

echo "Bilan : $NB_CLONES clone(s), $NB_MAJ maj, $NB_IGNORES ignore(s), $NB_ERREURS erreur(s)."

if [ $NB_ERREURS -gt 0 ]
then
  exit $EX_IOERR
fi

exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
