#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : sync-target.bash
# Description  : Moteur de synchronisation Niveau 1 (push, pull, diff) via SSH.
# Usage        : sync-target.bash <push|pull|diff> [projet|machine]
#                [--only-missing] [--dry-run] [-h] [-v]
# Dependances  : bash, readlink, dirname, awk, grep, cut, sha256sum, ssh,
#                ansible-vault, mktemp, chmod, rm, cp, mkdir
#
################################################################################

# ------------------------------------ #
#    DEBUT      sync-target            #
# ------------------------------------ #

# Dependances #
SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/sync-target.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="sync-target"
VERSION_SCRIPT="1.1.0"
MODE_DRY_RUN=0
MODE_ONLY_MISSING=0
ACTION=""
FILTRE=""
LISTE_DEPS="readlink dirname awk grep cut sha256sum ssh ansible-vault mktemp"
LISTE_DEPS="$LISTE_DEPS chmod rm cp mkdir"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_DATAERR=65
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_IOERR=74
EX_CONFIG=78

TMP_DIR_RAM=""
TMP_TARGETS=""
TMP_DECRYPT=""
TMP_PULL=""
LISTE_SOCKETS=""

SSH_ALIAS=""
SU_BIN=""
SSH_CTL=""
SRC_LOCAL=""
HASH_LOCAL=""
HASH_REMOTE=""
META_REMOTE=""
REMOTE_TMP=""
NB_TRAITES=0
NB_ECARTS=0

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
  echo "Usage : $NOM_SCRIPT <push|pull|diff> [projet|machine] [options]"
  echo "  push            Deploie les fichiers locaux vers la cible."
  echo "  pull            Rapatrie les fichiers cible vers le Workspace."
  echo "  diff            Compare empreintes sha256 et droits sans modifier."
  echo "  --only-missing  Avec pull : rapatrie uniquement les fichiers absents"
  echo "                  localement (chiffre les type 'vault' directement en RAM)."
  echo "  --dry-run       Simule sans modifier la cible ni le Workspace."
  echo "  -h, --help      Affiche cette aide."
  echo "  -v, --version   Affiche la version."
}

# @description Affiche une erreur sur stderr et quitte le script.
# @arg $1 int Code de sortie sysexits.
# @arg $2 string Message d'erreur.
# @stdout Aucun.
# @exitcode $1 Code transmis.
# @example FN_ANOMALIE $EX_USAGE "Action invalide"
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

# @description Ferme les sockets SSH ephemeres et supprime les fichiers RAM.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example trap FN_NETTOYER EXIT INT TERM
FN_NETTOYER()
{
  for SOCK in $LISTE_SOCKETS
  do
    if [ -S "$SOCK" ]
    then
      ssh -S "$SOCK" -O exit dummy >/dev/null 2>&1
    fi
  done

  if [ -n "$TMP_DIR_RAM" ] && [ -d "$TMP_DIR_RAM" ]
  then
    rm -rf "$TMP_DIR_RAM"
  fi
}

# @description Dechiffre targets.vault.csv en RAM via vault-pass-client.bash.
# @arg Aucun.
# @stdout Invite de mot de passe eventuelle sur /dev/tty.
# @exitcode 0 Si le dechiffrement reussit.
# @exitcode 65 Si le mot de passe est incorrect.
# @example FN_CHARGER_TARGETS
FN_CHARGER_TARGETS()
{
  if [ -z "$DIR_RAM" ]
  then
    DIR_RAM="/dev/shm"
  fi

  umask 077
  if [ -z "$TMP_DIR_RAM" ] || [ ! -d "$TMP_DIR_RAM" ]
  then
    TMP_DIR_RAM=$(mktemp -d "$DIR_RAM/synctarget.XXXXXX")
    chmod 700 "$TMP_DIR_RAM"
  fi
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

# @description Resout alias SSH et binaire su aleatoire pour une machine.
# @arg $1 string short_name de la machine.
# @stdout Aucun.
# @exitcode 0 Si la machine est trouvee.
# @exitcode 66 Si la machine est absente de targets.vault.csv.
# @example FN_RESOUDRE_CIBLE "cloud-web-01"
FN_RESOUDRE_CIBLE()
{
  LIGNE_T=$(awk -F';' -v M="$1" 'NR > 1 && $1 == M { print $0 }' \
    "$TMP_TARGETS")

  if [ -z "$LIGNE_T" ]
  then
    FN_ANOMALIE $EX_NOINPUT "Machine absente de targets.vault.csv : $1"
  fi

  SSH_ALIAS=$(echo "$LIGNE_T" | cut -d';' -f2)
  SU_BIN=$(echo "$LIGNE_T" | cut -d';' -f3)
  SSH_CTL="$TMP_DIR_RAM/ctl_$1.sock"

  case " $LISTE_SOCKETS " in
    *" $SSH_CTL "*)
      ;;
    *)
      LISTE_SOCKETS="$LISTE_SOCKETS $SSH_CTL"
      ;;
  esac
}

# @description Prepare le fichier local source (repo, infra ou vault en RAM).
# @arg $1 string type_source (repo, infra ou vault).
# @arg $2 string chemin_source relatif.
# @stdout Aucun.
# @exitcode 0 Si le fichier source est pret dans SRC_LOCAL.
# @exitcode 66 Si le fichier source est introuvable.
# @example FN_PREPARER_SOURCE "repo" "linux/app/src/script.sh"
FN_PREPARER_SOURCE()
{
  if [ "$1" = "repo" ]
  then
    SRC_LOCAL="$WORKSPACE_ROOT/$2"
  elif [ "$1" = "infra" ]
  then
    SRC_LOCAL="$INFRA_OPS_DIR/$2"
  elif [ "$1" = "vault" ]
  then
    CHEMIN_V="$INFRA_OPS_DIR/$2"
    if [ ! -f "$CHEMIN_V" ]
    then
      FN_ANOMALIE $EX_NOINPUT "Fichier vault introuvable : $CHEMIN_V"
    fi
    TMP_DECRYPT=$(mktemp "$TMP_DIR_RAM/dec.XXXXXX")
    if ! OPS_VAULT_KEY="infra" ansible-vault view \
      --vault-password-file "$VAULT_CLIENT" \
      "$CHEMIN_V" > "$TMP_DECRYPT" 2>/dev/null
    then
      FN_ANOMALIE $EX_DATAERR "Echec dechiffrement : $CHEMIN_V"
    fi
    SRC_LOCAL="$TMP_DECRYPT"
  else
    FN_ANOMALIE $EX_DATAERR "type_source invalide : $1"
  fi

  if [ ! -f "$SRC_LOCAL" ]
  then
    FN_ANOMALIE $EX_NOINPUT "Fichier source introuvable : $SRC_LOCAL"
  fi
}

# @description Normalise un mode octal sur 4 chiffres (ex: 640 -> 0640).
# @arg $1 string Mode octal (3 ou 4 chiffres).
# @stdout Mode octal sur 4 chiffres.
# @exitcode 0 Toujours.
# @example MODE_NORM=$(FN_NORM_DROITS "640")
FN_NORM_DROITS()
{
  printf "%04d" "$((10#$1))"
}

# @description Execute la comparaison sha256 et droits sur une entree.
# @arg $1 string machine.
# @arg $2 string type_source.
# @arg $3 string chemin_source.
# @arg $4 string chemin_cible.
# @arg $5 string proprietaire (user:group).
# @arg $6 string droits octaux.
# @stdout Statut OK ou DERIVE de la cible.
# @exitcode 0 Toujours.
# @example FN_ACTION_DIFF "srv-01" "repo" "src" "/opt/a" "root:root" "0750"
FN_ACTION_DIFF()
{
  if [ "$2" = "repo" ]
  then
    CHEMIN_TEST="$WORKSPACE_ROOT/$3"
  else
    CHEMIN_TEST="$INFRA_OPS_DIR/$3"
  fi

  if [ ! -f "$CHEMIN_TEST" ]
  then
    echo "[ABSENT LOCAL] $1 : $3 (pret pour pull --only-missing)"
    NB_ECARTS=$((NB_ECARTS + 1))
    return $EX_OK
  fi

  FN_RESOUDRE_CIBLE "$1"
  FN_PREPARER_SOURCE "$2" "$3"
  HASH_LOCAL=$(sha256sum "$SRC_LOCAL" | awk '{ print $1 }')

  SORTIE_R=$(
    {
      echo "if [ -f '$4' ]; then"
      echo "  sha256sum '$4' | awk '{print \$1}'"
      echo "  stat -c '%U:%G;%a' '$4'"
      echo "else"
      echo "  echo 'ABSENT'"
      echo "fi"
    } | ssh -T -o ControlMaster=auto -o ControlPath="$SSH_CTL" \
      -o ControlPersist=60s "$SSH_ALIAS" \
      "sudo /usr/bin/$SU_BIN --login --shell=/bin/bash"
  )

  HASH_REMOTE=$(echo "$SORTIE_R" | head -n 1)
  META_REMOTE=$(echo "$SORTIE_R" | sed -n '2p')

  if [ "$HASH_REMOTE" = "ABSENT" ] || [ -z "$HASH_REMOTE" ]
  then
    echo "[DERIVE] $1 : $4 (absent sur la cible ou hote injoignable)"
    NB_ECARTS=$((NB_ECARTS + 1))
    return $EX_OK
  fi

  PROPRIO_R=$(echo "$META_REMOTE" | cut -d';' -f1)
  DROITS_R=$(FN_NORM_DROITS "$(echo "$META_REMOTE" | cut -d';' -f2)")
  DROITS_ATT=$(FN_NORM_DROITS "$6")

  if [ "$HASH_LOCAL" != "$HASH_REMOTE" ]
  then
    echo "[DERIVE] $1 : $4 (contenu different)"
    NB_ECARTS=$((NB_ECARTS + 1))
    return $EX_OK
  fi

  if [ "$PROPRIO_R" != "$5" ] || [ "$DROITS_R" != "$DROITS_ATT" ]
  then
    echo "[DERIVE] $1 : $4 (droits $PROPRIO_R/$DROITS_R != $5/$DROITS_ATT)"
    NB_ECARTS=$((NB_ECARTS + 1))
    return $EX_OK
  fi

  echo "[OK] $1 : $4"
}

# @description Deploie un fichier vers la cible avec remplacement atomique.
# @arg $1 string machine.
# @arg $2 string type_source.
# @arg $3 string chemin_source.
# @arg $4 string chemin_cible.
# @arg $5 string proprietaire (user:group).
# @arg $6 string droits octaux.
# @arg $7 string post_cmd ou none.
# @stdout Statut du deploiement.
# @exitcode 0 Si le deploiement reussit.
# @exitcode 74 Si le transfert ou l'installation echoue.
# @example FN_ACTION_PUSH "srv-01" "repo" "src" "/opt/a" "root:root" "0750" "none"
FN_ACTION_PUSH()
{
  FN_RESOUDRE_CIBLE "$1"
  FN_PREPARER_SOURCE "$2" "$3"

  if [ "$MODE_DRY_RUN" -eq 1 ]
  then
    echo "[DRY-RUN] PUSH $3 -> $1:$4 ($5 $6, post=$7)"
    return $EX_OK
  fi

  if [ "$2" = "vault" ]
  then
    REMOTE_TMP="/dev/shm/.st_$$"
  else
    REMOTE_TMP="/tmp/.st_$$"
  fi

  # Transfert en umask 077 pour ne jamais exposer le fichier temporaire
  if ! ssh -T -o ControlMaster=auto -o ControlPath="$SSH_CTL" \
    -o ControlPersist=60s "$SSH_ALIAS" \
    "umask 077 && cat > '$REMOTE_TMP'" < "$SRC_LOCAL"
  then
    FN_ANOMALIE $EX_IOERR "Echec transfert vers $1:$REMOTE_TMP"
  fi

  DIR_CIBLE=$(dirname "$4")
  if ! {
    echo "set -e"
    echo "mkdir -p '$DIR_CIBLE'"
    echo "cp -f '$REMOTE_TMP' '$4.st_new'"
    echo "chown '$5' '$4.st_new'"
    echo "chmod '$6' '$4.st_new'"
    echo "mv -f '$4.st_new' '$4'"
    echo "rm -f '$REMOTE_TMP'"
    if [ "$7" != "none" ] && [ -n "$7" ]
    then
      echo "$7"
    fi
  } | ssh -T -o ControlMaster=auto -o ControlPath="$SSH_CTL" \
    -o ControlPersist=60s "$SSH_ALIAS" \
    "sudo /usr/bin/$SU_BIN --login --shell=/bin/bash"
  then
    FN_ANOMALIE $EX_IOERR "Echec installation sur $1:$4"
  fi

  echo "[PUSH OK] $1 : $4"
}

# @description Rapatrie un fichier cible (et chiffre type vault en RAM si --only-missing).
# @arg $1 string machine.
# @arg $2 string type_source.
# @arg $3 string chemin_source.
# @arg $4 string chemin_cible.
# @stdout Statut du rapatriement.
# @exitcode 0 Si le rapatriement reussit.
# @exitcode 74 Si la lecture distante echoue.
# @example FN_ACTION_PULL "srv-01" "infra" "configs/a.conf" "/etc/a.conf"
FN_ACTION_PULL()
{
  if [ "$2" = "repo" ]
  then
    DEST_LOCAL="$WORKSPACE_ROOT/$3"
  else
    DEST_LOCAL="$INFRA_OPS_DIR/$3"
  fi

  if [ "$MODE_ONLY_MISSING" -eq 1 ] && [ -f "$DEST_LOCAL" ]
  then
    echo "[EXISTE] $DEST_LOCAL (ignore par --only-missing)"
    return $EX_OK
  fi

  if [ "$2" = "vault" ] && [ "$MODE_ONLY_MISSING" -eq 0 ]
  then
    echo "[IGNORE] Pull interdit pour type vault sans --only-missing : $3"
    return $EX_OK
  fi

  if [ "$MODE_DRY_RUN" -eq 1 ]
  then
    if [ "$2" = "vault" ]
    then
      echo "[DRY-RUN] INIT PULL + CHIFFREMENT VAULT $1:$4 -> $DEST_LOCAL"
    elif [ ! -f "$DEST_LOCAL" ]
    then
      echo "[DRY-RUN] INIT PULL (nouveau) $1:$4 -> $DEST_LOCAL"
    else
      echo "[DRY-RUN] PULL (ecrasement) $1:$4 -> $DEST_LOCAL"
    fi
    return $EX_OK
  fi

  FN_RESOUDRE_CIBLE "$1"
  TMP_PULL=$(mktemp "$TMP_DIR_RAM/pull.XXXXXX")

  if ! {
    echo "test -f '$4' && cat '$4'"
  } | ssh -T -o ControlMaster=auto -o ControlPath="$SSH_CTL" \
    -o ControlPersist=60s "$SSH_ALIAS" \
    "sudo /usr/bin/$SU_BIN --login --shell=/bin/bash" > "$TMP_PULL"
  then
    FN_ANOMALIE $EX_IOERR "Echec lecture distante : $1:$4"
  fi

  mkdir -p "$(dirname "$DEST_LOCAL")"

  if [ "$2" = "vault" ]
  then
    if ! OPS_VAULT_KEY="infra" ansible-vault encrypt \
      --vault-password-file "$VAULT_CLIENT" \
      --output "$DEST_LOCAL" "$TMP_PULL" >/dev/null 2>&1
    then
      FN_ANOMALIE $EX_DATAERR "Echec chiffrement vault : $DEST_LOCAL"
    fi
    rm -f "$TMP_PULL"
    echo "[PULL VAULT OK] $1:$4 -> $DEST_LOCAL (chiffre depuis RAM)"
    return $EX_OK
  fi

  cp -f "$TMP_PULL" "$DEST_LOCAL"
  rm -f "$TMP_PULL"
  echo "[PULL OK] $1:$4 -> $DEST_LOCAL"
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
  if [ "$ARG" = "--only-missing" ]
  then
    MODE_ONLY_MISSING=1
    continue
  fi
  if [ -z "$ACTION" ]
  then
    ACTION="$ARG"
    continue
  fi
  if [ -z "$FILTRE" ]
  then
    FILTRE="$ARG"
    continue
  fi
  FN_ANOMALIE $EX_USAGE "Argument en trop : $ARG"
done

if [ "$ACTION" != "push" ] && [ "$ACTION" != "pull" ] && [ "$ACTION" != "diff" ]
then
  FN_AIDE
  FN_ANOMALIE $EX_USAGE "Action attendue : push, pull ou diff."
fi

if [ "$ACTION" = "push" ] && [ -z "$FILTRE" ]
then
  FN_ANOMALIE $EX_USAGE "Specifiez un projet ou une machine pour push."
fi

if [ "$ACTION" = "pull" ] && [ -z "$FILTRE" ] && [ "$MODE_ONLY_MISSING" -eq 0 ]
then
  FN_ANOMALIE $EX_USAGE "Specifiez une cible pour pull (ou utilisez --only-missing)."
fi

FN_VERIFIER_DEPS "$LISTE_DEPS"

if [ ! -f "$FICHIER_CONF" ]
then
  FN_ANOMALIE $EX_CONFIG "Configuration introuvable : $FICHIER_CONF"
fi

if [ ! -f "$CSV_DEPLOY" ] || [ ! -f "$VAULT_TARGETS" ]
then
  FN_ANOMALIE $EX_NOINPUT "deploy-map.csv ou targets.vault.csv introuvable."
fi

FN_CHARGER_TARGETS

OLD_IFS="$IFS"
IFS='
'
for LIGNE in $(awk -F';' 'NR > 1 && $9 == "true" { print $0 }' "$CSV_DEPLOY")
do
  IFS="$OLD_IFS"
  C_PROJET=$(echo "$LIGNE" | cut -d';' -f1)
  C_MACHINE=$(echo "$LIGNE" | cut -d';' -f2)
  C_TYPE=$(echo "$LIGNE" | cut -d';' -f3)
  C_SRC=$(echo "$LIGNE" | cut -d';' -f4)
  C_CIBLE=$(echo "$LIGNE" | cut -d';' -f5)
  C_PROPRIO=$(echo "$LIGNE" | cut -d';' -f6)
  C_DROITS=$(echo "$LIGNE" | cut -d';' -f7)
  C_POST=$(echo "$LIGNE" | cut -d';' -f8)

  if [ -n "$FILTRE" ] && [ "$C_PROJET" != "$FILTRE" ] \
    && [ "$C_MACHINE" != "$FILTRE" ]
  then
    IFS='
'
    continue
  fi

  NB_TRAITES=$((NB_TRAITES + 1))

  if [ "$ACTION" = "diff" ]
  then
    FN_ACTION_DIFF "$C_MACHINE" "$C_TYPE" "$C_SRC" "$C_CIBLE" \
      "$C_PROPRIO" "$C_DROITS"
  elif [ "$ACTION" = "push" ]
  then
    FN_ACTION_PUSH "$C_MACHINE" "$C_TYPE" "$C_SRC" "$C_CIBLE" \
      "$C_PROPRIO" "$C_DROITS" "$C_POST"
  elif [ "$ACTION" = "pull" ]
  then
    FN_ACTION_PULL "$C_MACHINE" "$C_TYPE" "$C_SRC" "$C_CIBLE"
  fi

  IFS='
'
done
IFS="$OLD_IFS"

if [ "$NB_TRAITES" -eq 0 ]
then
  echo "Aucune entree active trouvee dans deploy-map.csv pour : $FILTRE"
  exit $EX_OK
fi

echo "Termine : $NB_TRAITES entree(s) traitee(s), $NB_ECARTS ecart(s)."
exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
