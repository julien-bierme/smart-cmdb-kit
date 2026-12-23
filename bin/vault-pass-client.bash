#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : vault-pass-client.bash
# Description  : Fournit la cle ansible-vault sur stdout sans copie en RAM.
# Usage        : OPS_VAULT_KEY=infra|admin vault-pass-client.bash
#                [--vault-id infra|admin] [-h] [-v]
# Dependances  : bash, readlink, dirname, tr
#
################################################################################

# ------------------------------------ #
#    DEBUT      vault-pass-client      #
# ------------------------------------ #

# Dependances #

SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/vault-pass-client.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="vault-pass-client"
VERSION_SCRIPT="1.0.0"
LISTE_DEPS="readlink dirname tr"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_DATAERR=65
EX_UNAVAILABLE=69
EX_CONFIG=78

CLE_TYPE="$CLE_DEFAUT"
ATTEND_ID=0
FIC_CLE=""
MDP_TTY=""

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
  echo "Usage : OPS_VAULT_KEY=infra|admin $NOM_SCRIPT [--vault-id ID]"
  echo "  --vault-id ID  Selectionne la cle (infra ou admin)."
  echo "  -h, --help     Affiche cette aide."
  echo "  -v, --version  Affiche la version."
}

# @description Affiche une erreur sur stderr et quitte le script.
# @arg $1 int Code de sortie sysexits.
# @arg $2 string Message d'erreur.
# @stdout Aucun.
# @exitcode $1 Code transmis.
# @example FN_ANOMALIE $EX_USAGE "Cle inconnue"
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

# @description Demande le mot de passe en direct sur /dev/tty sans fichier.
# @arg $1 string Nom de la cle demandee (infra ou admin).
# @stdout Mot de passe saisi suivi d'un retour ligne.
# @exitcode 0 Si la saisie est non vide.
# @exitcode 65 Si le terminal est absent ou la saisie vide.
# @example FN_LIRE_TTY "infra"
FN_LIRE_TTY()
{
  if [ ! -r /dev/tty ]
  then
    FN_ANOMALIE $EX_DATAERR "Cle '$1' introuvable et aucun TTY interactif."
  fi

  printf "Mot de passe ansible-vault (%s) : " "$1" >/dev/tty
  read -s -r MDP_TTY </dev/tty
  echo "" >/dev/tty

  if [ -z "$MDP_TTY" ]
  then
    FN_ANOMALIE $EX_DATAERR "Mot de passe ansible-vault vide."
  fi

  printf "%s\n" "$MDP_TTY"
  MDP_TTY=""
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

if [ -n "$OPS_VAULT_KEY" ]
then
  CLE_TYPE="$OPS_VAULT_KEY"
fi

for ARG in "$@"
do
  if [ $ATTEND_ID -eq 1 ]
  then
    if [ "$ARG" != "default" ]
    then
      CLE_TYPE="$ARG"
    fi
    ATTEND_ID=0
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
  if [ "$ARG" = "--vault-id" ]
  then
    ATTEND_ID=1
    continue
  fi
  FN_ANOMALIE $EX_USAGE "Argument invalide : $ARG"
done

FN_VERIFIER_DEPS "$LISTE_DEPS"

if [ ! -f "$FICHIER_CONF" ]
then
  FN_ANOMALIE $EX_CONFIG "Configuration introuvable : $FICHIER_CONF"
fi

if [ "$CLE_TYPE" != "infra" ] && [ "$CLE_TYPE" != "admin" ]
then
  FN_ANOMALIE $EX_USAGE "Cle attendue : infra ou admin (recu : $CLE_TYPE)"
fi

if [ "$CLE_TYPE" = "infra" ] && [ -r "$PI_VAULT_PASS_FILE" ] \
  && [ -s "$PI_VAULT_PASS_FILE" ]
then
  tr -d '\r' < "$PI_VAULT_PASS_FILE"
  exit $EX_OK
fi

if [ "$CLE_TYPE" = "admin" ]
then
  FIC_CLE="$CRYPTOMATOR_VAULT_DIR/$VAULT_FILE_ADMIN"
else
  FIC_CLE="$CRYPTOMATOR_VAULT_DIR/$VAULT_FILE_INFRA"
fi

if [ -r "$FIC_CLE" ] && [ -s "$FIC_CLE" ]
then
  # Suppression de \r en cas d'edition prealable sous Windows
  tr -d '\r' < "$FIC_CLE"
  exit $EX_OK
fi

FN_LIRE_TTY "$CLE_TYPE"
exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
