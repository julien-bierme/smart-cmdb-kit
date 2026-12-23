#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : ws-push.bash
# Description  : Revue, controle anti-fuite, commit et push groupes du Workspace.
# Usage        : ws-push.bash [org|org/depot] [-m "message"] [--dry-run]
# Dependances  : bash, readlink, dirname, basename, find, grep, sed, sort, git
#
################################################################################

# ------------------------------------ #
#    DEBUT      ws-push                #
# ------------------------------------ #

# Dependances #

SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/ws-push.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="ws-push"
VERSION_SCRIPT="1.0.0"
MODE_DRY_RUN=0
ATTEND_MSG=0
MSG_GLOBAL=""
FILTRE=""
LISTE_DEPS="readlink dirname basename find grep sed sort git"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_DATAERR=65
EX_UNAVAILABLE=69
EX_IOERR=74
EX_CONFIG=78

BESOIN_SSOT=0
NB_DETECTES=0
NB_POUSSES=0
NB_BLOQUES=0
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
  echo "Usage : $NOM_SCRIPT [org|org/depot] [-m \"message\"] [--dry-run]"
  echo "  org|org/depot Limite a une organisation ou un depot precis."
  echo "  -m \"message\"  Message de commit propose par defaut."
  echo "  --dry-run     Liste les depots et controles sans committer ni pousser."
  echo "  -h, --help    Affiche cette aide."
  echo "  -v, --version Affiche la version."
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

# @description Indique si une organisation appartient au perimetre public.
# @arg $1 string Nom de l'organisation.
# @stdout Aucun.
# @exitcode 0 Si publique, 1 sinon.
# @example FN_EST_ORG_PUBLIQUE "linux"
FN_EST_ORG_PUBLIQUE()
{
  for ORG_P in $ORGS_PUBLIQUES
  do
    if [ "$1" = "$ORG_P" ]
    then
      return 0
    fi
  done
  return 1
}

# @description Execute le pre-controle local anti-fuite avant commit et push.
# @arg $1 string Nom de l'organisation.
# @arg $2 string Chemin complet du depot Git.
# @stdout Alertes de blocage sur stderr.
# @exitcode 0 Si aucun motif sensible n'est detecte.
# @exitcode 65 Si un fichier ou motif interdit est detecte.
# @example FN_PRECONTROLE_SECU "linux" "/workspace/linux/first-project"
FN_PRECONTROLE_SECU()
{
  EST_BLOQUE=0

  # Controle des noms de fichiers sensibles (hors suppressions)
  FIC_TOUS=$(git -C "$2" status --porcelain | grep -v '^ D' | grep -v '^D ' \
    | sed 's/^...//')

  REGEX_NOM='(^|/)(\.vault_pass|secrets\.env|id_ed25519|id_rsa|[^/]+\.secret'
  REGEX_NOM="$REGEX_NOM|[^/]+\.key)$"

  if echo "$FIC_TOUS" | grep -E "$REGEX_NOM" >/dev/null 2>&1
  then
    echo "[BLOQUE] Fichier sensible detecte dans $1 :" >&2
    echo "$FIC_TOUS" | grep -E "$REGEX_NOM" >&2
    EST_BLOQUE=1
  fi

  if FN_EST_ORG_PUBLIQUE "$1"
  then
    REGEX_PUB='(^|/)([^/]+\.conf|[^/]+\.vault\.[^/]+)$'
    if echo "$FIC_TOUS" | grep -E "$REGEX_PUB" >/dev/null 2>&1
    then
      echo "[BLOQUE] Fichier .conf ou .vault interdit en org publique :" >&2
      echo "$FIC_TOUS" | grep -E "$REGEX_PUB" >&2
      EST_BLOQUE=1
    fi

    REGEX_CONT='BEGIN [A-Z0-9 ]+PRIVATE KEY|[\$]ANSIBLE_VAULT;'
    if {
      git -C "$2" diff
      git -C "$2" diff --cached
    } | grep -E "$REGEX_CONT" >/dev/null 2>&1
    then
      echo "[BLOQUE] Cle privee ou bloc Ansible Vault dans le diff public." >&2
      EST_BLOQUE=1
    fi
  fi

  if [ $EST_BLOQUE -ne 0 ]
  then
    return $EX_DATAERR
  fi
  return $EX_OK
}

# @description Compte les commits locaux non encore pousses vers l'upstream.
# @arg $1 string Chemin complet du depot Git.
# @stdout Nombre de commits en avance (0 si aucun upstream ou a jour).
# @exitcode 0 Toujours.
# @example NB_AV=$(FN_COMPTER_AVANCE "$REPO_DIR")
FN_COMPTER_AVANCE()
{
  if git -C "$1" rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1
  then
    git -C "$1" rev-list --count '@{u}..HEAD' 2>/dev/null
  else
    echo "0"
  fi
}

# @description Traite interactivement un depot modifie ou en avance.
# @arg $1 string Nom de l'organisation.
# @arg $2 string Chemin relatif org/depot.
# @arg $3 string Chemin complet du depot Git.
# @stdout Etat et actions effectuees sur le depot.
# @exitcode 0 Toujours.
# @example FN_TRAITER_DEPOT "linux" "linux/first-project" "/workspace/linux/first-project"
FN_TRAITER_DEPOT()
{
  STATUT_G=$(git -C "$3" status --porcelain)
  NB_AVANCE=$(FN_COMPTER_AVANCE "$3")

  if [ -z "$STATUT_G" ] && [ "$NB_AVANCE" = "0" ]
  then
    return $EX_OK
  fi

  NB_DETECTES=$((NB_DETECTES + 1))
  echo ""
  echo "=== $2 ==="

  if [ -n "$STATUT_G" ]
  then
    git -C "$3" status -s
  fi
  if [ "$NB_AVANCE" != "0" ]
  then
    echo "Commits locaux non pousses ($NB_AVANCE) :"
    git -C "$3" log --oneline '@{u}..HEAD'
  fi

  if ! FN_PRECONTROLE_SECU "$1" "$3"
  then
    NB_BLOQUES=$((NB_BLOQUES + 1))
    return $EX_OK
  fi

  if [ $MODE_DRY_RUN -eq 1 ]
  then
    echo "[DRY-RUN] Pre-controle OK, pret pour commit/push : $2"
    return $EX_OK
  fi

  if [ -n "$STATUT_G" ]
  then
    git -C "$3" diff --stat
    printf "Action pour %s [d=diff, o=commit+push, N=ignorer] : " "$2"
    read -r CHOIX

    if [ "$CHOIX" = "d" ] || [ "$CHOIX" = "D" ]
    then
      git -C "$3" diff
      printf "Committer et pousser %s ? [o/N] : " "$2"
      read -r CHOIX
    fi

    if [ "$CHOIX" != "o" ] && [ "$CHOIX" != "O" ]
    then
      echo "[IGNORE] $2"
      NB_IGNORES=$((NB_IGNORES + 1))
      return $EX_OK
    fi

    MSG_USE="$MSG_GLOBAL"
    if [ -z "$MSG_USE" ]
    then
      printf "Message de commit pour %s : " "$2"
      read -r MSG_USE
    fi

    if [ -z "$MSG_USE" ]
    then
      echo "[IGNORE] Message de commit vide pour $2."
      NB_IGNORES=$((NB_IGNORES + 1))
      return $EX_OK
    fi

    git -C "$3" add -A
    if ! git -C "$3" commit -m "$MSG_USE"
    then
      echo "[ERREUR] Echec commit sur $2" >&2
      NB_ERREURS=$((NB_ERREURS + 1))
      return $EX_OK
    fi
  else
    printf "Pousser les %s commit(s) de %s ? [o/N] : " "$NB_AVANCE" "$2"
    read -r CHOIX
    if [ "$CHOIX" != "o" ] && [ "$CHOIX" != "O" ]
    then
      echo "[IGNORE] $2"
      NB_IGNORES=$((NB_IGNORES + 1))
      return $EX_OK
    fi
  fi

  if git -C "$3" push
  then
    echo "[PUSH OK] $2"
    NB_POUSSES=$((NB_POUSSES + 1))
  else
    echo "[ERREUR] Echec push sur $2" >&2
    NB_ERREURS=$((NB_ERREURS + 1))
  fi
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

for ARG in "$@"
do
  if [ $ATTEND_MSG -eq 1 ]
  then
    MSG_GLOBAL="$ARG"
    ATTEND_MSG=0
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
  if [ "$ARG" = "-m" ]
  then
    ATTEND_MSG=1
    continue
  fi
  if [ -z "$FILTRE" ]
  then
    FILTRE="$ARG"
    continue
  fi
  FN_ANOMALIE $EX_USAGE "Argument en trop : $ARG"
done

if [ $ATTEND_MSG -eq 1 ]
then
  FN_ANOMALIE $EX_USAGE "Option -m requiert un message de commit."
fi

FN_VERIFIER_DEPS "$LISTE_DEPS"

if [ ! -f "$FICHIER_CONF" ]
then
  FN_ANOMALIE $EX_CONFIG "Configuration introuvable : $FICHIER_CONF"
fi

# Proposition ssot-gen.bash si un depot coeur a ete modifie
if [ $MODE_DRY_RUN -eq 0 ] && [ -f "$SSOT_SCRIPT" ]
then
  for COEUR in core/smart-cmdb core/infra-ops
  do
    if [ -d "$WORKSPACE_ROOT/$COEUR/.git" ]
    then
      ST_C=$(git -C "$WORKSPACE_ROOT/$COEUR" status --porcelain)
      if [ -n "$ST_C" ]
      then
        BESOIN_SSOT=1
      fi
    fi
  done

  if [ $BESOIN_SSOT -eq 1 ]
  then
    printf "Lancer ssot-gen.bash avant revue des depots ? [o/N] : "
    read -r REP_SSOT
    if [ "$REP_SSOT" = "o" ] || [ "$REP_SSOT" = "O" ]
    then
      bash "$SSOT_SCRIPT"
    fi
  fi
fi

OLD_IFS="$IFS"
IFS='
'
for GIT_DIR in $(find "$WORKSPACE_ROOT" -mindepth 3 -maxdepth 3 \
  -type d -name ".git" | sort)
do
  IFS="$OLD_IFS"
  REPO_PATH=$(dirname "$GIT_DIR")
  REPO_NOM=$(basename "$REPO_PATH")
  ORG_NOM=$(basename "$(dirname "$REPO_PATH")")
  REL_REPO="$ORG_NOM/$REPO_NOM"

  if [ -n "$FILTRE" ] && [ "$FILTRE" != "$ORG_NOM" ] \
    && [ "$FILTRE" != "$REL_REPO" ]
  then
    IFS='
'
    continue
  fi

  FN_TRAITER_DEPOT "$ORG_NOM" "$REL_REPO" "$REPO_PATH"

  IFS='
'
done
IFS="$OLD_IFS"

if [ $NB_DETECTES -eq 0 ]
then
  echo "Workspace propre : aucun depot a committer ni a pousser."
  exit $EX_OK
fi

echo ""
echo "Bilan : $NB_POUSSES pousse(s), $NB_BLOQUES bloque(s), $NB_IGNORES ignore(s), $NB_ERREURS erreur(s)."

if [ $NB_BLOQUES -gt 0 ] || [ $NB_ERREURS -gt 0 ]
then
  exit $EX_IOERR
fi

exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
