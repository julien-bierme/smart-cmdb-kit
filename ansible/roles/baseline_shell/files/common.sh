#!/bin/sh
#
# Auteur       : Julien Bierme
# Fichier      : common.sh
# Description  : Bibliotheque POSIX /bin/sh de base avec auto-extension Bash.
# Usage        : . /usr/local/lib/sh/common.sh (ou execution directe -h)
# Dependances  : sh (POSIX), printf, date, id, grep, mkdir, mktemp
#
################################################################################

# ------------------------------------ #
#    DEBUT      common.sh              #
# ------------------------------------ #

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

SH_LIB_VERSION="2.0.0"
SH_LIB_DIR="/usr/local/lib/sh"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_DATAERR=65
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_SOFTWARE=70
EX_OSERR=71
EX_CANTCREAT=73
EX_IOERR=74
EX_TEMPFAIL=75
EX_NOPERM=77
EX_CONFIG=78

# Codes couleurs ANSI (compatibles avec l'ancien ldsources)
export GRAS="[01;30m"
export ROUGE="[01;31m"
export VERT="[01;32m"
export JAUNE="[01;33m"
export BLEU="[01;34m"
export VIOLET="[01;35m"
export CYAN="[01;36m"
export BLANC="[01;37m"
export LROUGE="[00;31m"
export LVERT="[00;32m"
export LJAUNE="[00;33m"
export LBLEU="[00;34m"
export LVIOLET="[00;35m"
export LCYAN="[00;36m"
export LBLANC="[00;37m"
export GRIS="[0m"
export NORMAL="$GRIS"
export NC="$GRIS"

# Constantes usuelles
export ALPHAB="ABCDEFGHIJKLMNOPQRSTUVWXYZ"
export SEP="--------------------------------------------------------------------------------"
export INTEGER='^[0-9]+([.][0-9]+)?$'

# Configuration optionnelle du logging (surchargeable par le script appelant)
LOG_FILE="${LOG_FILE:-}"
DEBUG_MODE="${DEBUG_MODE:-0}"
SELECTED_ITEM=""
DRY_RUN="${DRY_RUN:-0}"

# Securite anti-alias interactif herite
unalias rm 2>/dev/null || true

# ---------------------------------------------------------------------------- #
# Fonctions                                                                    #
# ---------------------------------------------------------------------------- #

# @description Affiche l'aide et la liste des fonctions de la bibliotheque.
# @arg Aucun.
# @stdout Documentation resumee des fonctions disponibles.
# @exitcode 0 Toujours.
# @example FN_AIDE
FN_AIDE()
{
  echo "Bibliotheque common.sh version $SH_LIB_VERSION"
  echo "Usage : . /usr/local/lib/sh/common.sh"
  echo ""
  echo "Fonctions POSIX (/bin/sh et /bin/bash) :"
  echo "  Dates/UI   : FN_DATE, FN_DATE_ISO, FN_TIMESTAMP, FN_BANNER"
  echo "  Couleurs   : FN_ECHO, FN_ECHO_ROUGE..GRAS"
  echo "  Logs       : FN_LOG_INFO/OK/WARN/ERR/DEBUG, FN_LOG_SYSLOG, FN_LOG_ROTATE"
  echo "  Erreurs    : FN_ANOMALIE, FN_ERREUR"
  echo "  Controles  : FN_CHECK_ROOT/USER/DEPS/FILE/DIR/WRITABLE/DISK_FREE,"
  echo "               FN_REQUIRE_VAR, FN_LOAD_CONF, FN_IS_NUM, FN_IS_IPV4,"
  echo "               FN_IS_SERVICE_ACTIVE, FN_GET_OS"
  echo "  Interactif : FN_CONFIRMATION, FN_SELECT_FROM_LIST"
  echo "  Systeme    : FN_RUN, FN_LOCK_ACQUIRE/RELEASE, FN_TEMP_DIR/FILE,"
  echo "               FN_BACKUP_FILE, FN_ATOMIC_WRITE, FN_RETRY, FN_HUMAN_BYTES"
  if [ -n "$BASH_VERSION" ]
  then
    echo ""
    echo "Extensions Bash actives (/bin/bash) :"
    echo "  FN_STRICT_MODE, FN_ON_ERR, FN_STACKTRACE, FN_CLEANUP_ADD/RUN,"
    echo "  FN_FLOCK_LOCK, FN_TIMER_START/SHOW, FN_WAIT_TCP, FN_CHECK_TCP,"
    echo "  FN_IN_ARRAY, FN_JOIN_BY, FN_SPLIT, FN_ARRAY_UNIQUE, FN_IS_REGEX,"
    echo "  FN_TRIM, FN_LOWER, FN_UPPER, FN_URL_ENCODE, FN_PAUSE,"
    echo "  FN_ASK_INPUT, FN_ASK_SECRET"
  fi
}

# @description Retourne la date formatee lisible.
# @arg Aucun.
# @stdout Date formatee (JJ Mois AAAA HH:MM:SS).
# @exitcode 0 Toujours.
# @example FN_DATE
FN_DATE()
{
  date "+%d %B %Y %T"
}

# @description Retourne la date au format ISO 8601.
# @arg Aucun.
# @stdout Date au format AAAA-MM-JJ HH:MM:SS.
# @exitcode 0 Toujours.
# @example FN_DATE_ISO
FN_DATE_ISO()
{
  date "+%Y-%m-%d %H:%M:%S"
}

# @description Retourne un horodatage compact pour noms de fichiers.
# @arg Aucun.
# @stdout Horodatage AAAAMMJJ-HHMMSS.
# @exitcode 0 Toujours.
# @example FN_TIMESTAMP
FN_TIMESTAMP()
{
  date "+%Y%m%d-%H%M%S"
}

# @description Affiche un titre encadre par le separateur SEP.
# @arg $* string Titre a afficher.
# @stdout Banniere formatee.
# @exitcode 0 Toujours.
# @example FN_BANNER "Deploiement termine"
FN_BANNER()
{
  echo "$SEP"
  FN_ECHO_CYAN "  $*"
  echo "$SEP"
}

# @description Affiche un texte en rouge gras (POSIX safe).
# @arg $* string Texte a afficher.
# @stdout Texte colore suivi d'un retour ligne.
# @exitcode 0 Toujours.
# @example FN_ECHO_ROUGE "Erreur critique"
FN_ECHO_ROUGE()
{
  printf '\033%s%s\033%s\n' "$ROUGE" "$*" "$NC"
}

# @description Affiche un texte en vert gras.
# @arg $* string Texte a afficher.
# @stdout Texte colore.
# @exitcode 0 Toujours.
# @example FN_ECHO_VERT "Operation reussie"
FN_ECHO_VERT()
{
  printf '\033%s%s\033%s\n' "$VERT" "$*" "$NC"
}

# @description Affiche un texte en jaune gras.
# @arg $* string Texte a afficher.
# @stdout Texte colore.
# @exitcode 0 Toujours.
# @example FN_ECHO_JAUNE "Attention"
FN_ECHO_JAUNE()
{
  printf '\033%s%s\033%s\n' "$JAUNE" "$*" "$NC"
}

# @description Affiche un texte en bleu gras.
# @arg $* string Texte a afficher.
# @stdout Texte colore.
# @exitcode 0 Toujours.
# @example FN_ECHO_BLEU "Information"
FN_ECHO_BLEU()
{
  printf '\033%s%s\033%s\n' "$BLEU" "$*" "$NC"
}

# @description Affiche un texte en violet gras.
# @arg $* string Texte a afficher.
# @stdout Texte colore.
# @exitcode 0 Toujours.
# @example FN_ECHO_VIOLET "Debug"
FN_ECHO_VIOLET()
{
  printf '\033%s%s\033%s\n' "$VIOLET" "$*" "$NC"
}

# @description Affiche un texte en cyan gras.
# @arg $* string Texte a afficher.
# @stdout Texte colore.
# @exitcode 0 Toujours.
# @example FN_ECHO_CYAN "Etape suivante"
FN_ECHO_CYAN()
{
  printf '\033%s%s\033%s\n' "$CYAN" "$*" "$NC"
}

# @description Affiche un texte en blanc gras.
# @arg $* string Texte a afficher.
# @stdout Texte colore.
# @exitcode 0 Toujours.
# @example FN_ECHO_BLANC "Message"
FN_ECHO_BLANC()
{
  printf '\033%s%s\033%s\n' "$BLANC" "$*" "$NC"
}

# @description Affiche un texte en gras gris/noir.
# @arg $* string Texte a afficher.
# @stdout Texte colore.
# @exitcode 0 Toujours.
# @example FN_ECHO_GRAS "Texte gras"
FN_ECHO_GRAS()
{
  printf '\033%s%s\033%s\n' "$GRAS" "$*" "$NC"
}

# @description Echo multi-styles POSIX acceptant options et texte dans tout ordre.
# @arg $@ string Options (-n, -b, -l, -i, -u, -couleur) et texte.
# @stdout Texte formate avec codes ANSI.
# @exitcode 0 Si le texte est affiche, 64 si aucun texte fourni.
# @example FN_ECHO -u -rouge "Alerte"
FN_ECHO()
{
  SH_INTENSITY="1"
  SH_ITALIC=""
  SH_UNDERLINE=""
  SH_COLOR="37"
  SH_NEWLINE="\n"
  SH_TEXT=""

  if [ $# -eq 0 ]
  then
    FN_ECHO -h
    return $EX_USAGE
  fi

  for SH_ARG in "$@"
  do
    case "$SH_ARG" in
      -h|--help)
        echo "Utilisation : FN_ECHO [options] [texte...]"
        echo "Options :"
        echo "  -h, --help        : Affiche cette aide."
        echo "  -n                : Sans saut de ligne final."
        echo "  -b, --bold        : Texte en gras (defaut)."
        echo "  -l, --light       : Intensite normale (non gras)."
        echo "  -u, --underline   : Texte souligne."
        echo "  -i, --italic      : Texte en italique."
        echo "  -COULEUR, -COLOR  : noir, rouge, vert, jaune, bleu, violet, cyan, blanc."
        return $EX_OK
        ;;
      -n)               SH_NEWLINE="" ;;
      -b|--bold)        SH_INTENSITY="1" ;;
      -l|--light)       SH_INTENSITY="0" ;;
      -u|--underline)   SH_UNDERLINE=";4" ;;
      -i|--italic)      SH_ITALIC=";3" ;;
      -[Nn]oir|-[Bb]lack)      SH_COLOR="30" ;;
      -[Rr]ouge|-[Rr]ed)       SH_COLOR="31" ;;
      -[Vv]ert|-[Gg]reen)      SH_COLOR="32" ;;
      -[Jj]aune|-[Yy]ellow)    SH_COLOR="33" ;;
      -[Bb]leu|-[Bb]lue)       SH_COLOR="34" ;;
      -[Vv]iolet|-[Mm]agenta)  SH_COLOR="35" ;;
      -[Cc]yan)                SH_COLOR="36" ;;
      -[Bb]lanc|-[Ww]hite)     SH_COLOR="37" ;;
      *)
        if [ -z "$SH_TEXT" ]
        then
          SH_TEXT="$SH_ARG"
        else
          SH_TEXT="${SH_TEXT} ${SH_ARG}"
        fi
        ;;
    esac
  done

  if [ -z "$SH_TEXT" ]
  then
    echo "FN_ECHO : aucun texte a afficher." >&2
    return $EX_USAGE
  fi

  SH_FULL_CODE="${SH_INTENSITY}${SH_ITALIC}${SH_UNDERLINE};${SH_COLOR}"
  printf '\033[%sm%s\033[0m'"${SH_NEWLINE}" "$SH_FULL_CODE" "$SH_TEXT"
}

# @description Ecrit une ligne de log horodatee (console + LOG_FILE si defini).
# @arg $1 string Niveau (INFO, OK, WARN, ERR, DEBUG).
# @arg $2 string Code couleur ANSI (ex: $VERT).
# @arg $3 string Message a journaliser.
# @stdout Sortie stdout pour INFO/OK/DEBUG, stderr pour WARN/ERR.
# @exitcode 0 Toujours.
# @example FN_LOG_RAW "INFO" "$BLEU" "Demarrage"
FN_LOG_RAW()
{
  SH_LVL="$1"
  SH_COL="$2"
  SH_MSG="$3"
  SH_TS=$(FN_DATE_ISO)
  SH_LINE="[${SH_TS}] [${SH_LVL}] ${SH_MSG}"

  if [ -n "$LOG_FILE" ]
  then
    echo "$SH_LINE" >> "$LOG_FILE"
  fi

  case "$SH_LVL" in
    WARN|ERR)
      printf '\033%s%s\033%s\n' "$SH_COL" "$SH_LINE" "$NC" >&2
      ;;
    *)
      printf '\033%s%s\033%s\n' "$SH_COL" "$SH_LINE" "$NC"
      ;;
  esac
}

# @description Journalise un message d'information.
# @arg $* string Message.
# @stdout Ligne INFO en bleu.
# @exitcode 0 Toujours.
# @example FN_LOG_INFO "Chargement termine"
FN_LOG_INFO()
{
  FN_LOG_RAW "INFO" "$BLEU" "$*"
}

# @description Journalise un succes.
# @arg $* string Message.
# @stdout Ligne OK en vert.
# @exitcode 0 Toujours.
# @example FN_LOG_OK "Sauvegarde reussie"
FN_LOG_OK()
{
  FN_LOG_RAW "OK" "$VERT" "$*"
}

# @description Journalise un avertissement sur stderr.
# @arg $* string Message.
# @stdout Sortie sur stderr en jaune.
# @exitcode 0 Toujours.
# @example FN_LOG_WARN "Espace disque faible"
FN_LOG_WARN()
{
  FN_LOG_RAW "WARN" "$JAUNE" "$*"
}

# @description Journalise une erreur sur stderr.
# @arg $* string Message.
# @stdout Sortie sur stderr en rouge.
# @exitcode 0 Toujours.
# @example FN_LOG_ERR "Echec connexion SSH"
FN_LOG_ERR()
{
  FN_LOG_RAW "ERR" "$ROUGE" "$*"
}

# @description Journalise un message de debug si DEBUG_MODE=1.
# @arg $* string Message.
# @stdout Ligne DEBUG en violet si actif.
# @exitcode 0 Toujours.
# @example FN_LOG_DEBUG "Variable X=$X"
FN_LOG_DEBUG()
{
  if [ "$DEBUG_MODE" = "1" ]
  then
    FN_LOG_RAW "DEBUG" "$VIOLET" "$*"
  fi
}

# @description Affiche une erreur fatale sur stderr et quitte le script.
# @arg $1 int Code de sortie sysexits.
# @arg $2 string Message d'erreur.
# @stdout Message sur stderr.
# @exitcode $1 Code transmis.
# @example FN_ANOMALIE $EX_USAGE "Argument manquant"
FN_ANOMALIE()
{
  FN_LOG_ERR "$2"
  exit $1
}

# @description Formatage d'erreur fatale avec date et pause optionnelle.
# @arg $1 int Code de sortie.
# @arg $2 string Message d'erreur.
# @arg $3 string Optionnel : "OUI" pour attendre Entree avant de quitter.
# @stdout Message formate sur stderr.
# @exitcode $1 Code transmis.
# @example FN_ERREUR $EX_OSERR "Disque introuvable" "NON"
FN_ERREUR()
{
  SH_CODE="${1:-1}"
  SH_ERR_MSG="${2:-Erreur inconnue}"
  SH_PAUSE="${3:-NON}"

  FN_ECHO_ROUGE "$SH_ERR_MSG" >&2
  FN_ECHO_ROUGE "Fin anormale du script." >&2
  FN_ECHO_ROUGE "***** $(FN_DATE) *****" >&2

  if [ "$SH_PAUSE" = "OUI" ]
  then
    printf "Appuyez sur Entree pour continuer..."
    read -r SH_DUMMY
  fi

  exit $SH_CODE
}

# @description Demande une confirmation oui/non a l'utilisateur (standard Unix).
# @arg $1 string Question a afficher.
# @stdout Invite interactive.
# @exitcode 0 Si oui (o/y/oui/yes), 1 Si non (n/no/non).
# @example if FN_CONFIRMATION "Continuer ?"; then echo "OK"; fi
FN_CONFIRMATION()
{
  echo "$1"
  while true
  do
    printf "Valider ? (oui/non) : "
    read -r SH_REPONSE
    case "$SH_REPONSE" in
      o|O|y|Y|oui|OUI|Oui|yes|YES|Yes)
        return 0
        ;;
      n|N|no|NO|No|non|NON|Non)
        return 1
        ;;
      *)
        FN_ECHO_JAUNE "Reponse invalide. Saisir oui ou non."
        ;;
    esac
  done
}

# @description Verifie la presence d'une ou plusieurs commandes dans le PATH.
# @arg $@ string Noms des binaires requis.
# @stdout Erreurs sur stderr pour chaque binaire manquant.
# @exitcode 0 Si toutes les commandes existent, 69 (EX_UNAVAILABLE) sinon.
# @example FN_CHECK_DEPS curl jq rsync
FN_CHECK_DEPS()
{
  if [ "$1" = "-h" ] || [ "$1" = "--help" ]
  then
    echo "Usage : FN_CHECK_DEPS <cmd1> [cmd2 ...]"
    return $EX_OK
  fi

  SH_MISSING=0
  for SH_CMD in "$@"
  do
    if ! command -v "$SH_CMD" >/dev/null 2>&1
    then
      FN_LOG_ERR "Commande introuvable : $SH_CMD"
      SH_MISSING=1
    fi
  done

  if [ $SH_MISSING -eq 1 ]
  then
    return $EX_UNAVAILABLE
  fi
  return $EX_OK
}

# @description Verifie que le script est execute avec les privileges root.
# @arg Aucun.
# @stdout Erreur fatale sur stderr si non root.
# @exitcode 0 Si root, quitte avec 77 (EX_NOPERM) sinon.
# @example FN_CHECK_ROOT
FN_CHECK_ROOT()
{
  if [ "$(id -u)" -ne 0 ]
  then
    FN_ERREUR $EX_NOPERM "Ce script doit etre execute en tant que root."
  fi
}

# @description Verifie l'existence et la lisibilite d'un fichier.
# @arg $1 string Chemin du fichier.
# @stdout Erreur sur stderr si absent ou illisible.
# @exitcode 0 Si valide, 66 (EX_NOINPUT) sinon.
# @example FN_CHECK_FILE /etc/hosts
FN_CHECK_FILE()
{
  if [ -z "$1" ] || [ ! -f "$1" ] || [ ! -r "$1" ]
  then
    FN_LOG_ERR "Fichier introuvable ou illisible : $1"
    return $EX_NOINPUT
  fi
  return $EX_OK
}

# @description Verifie l'existence d'un repertoire.
# @arg $1 string Chemin du repertoire.
# @stdout Erreur sur stderr si absent.
# @exitcode 0 Si valide, 66 (EX_NOINPUT) sinon.
# @example FN_CHECK_DIR /var/log
FN_CHECK_DIR()
{
  if [ -z "$1" ] || [ ! -d "$1" ]
  then
    FN_LOG_ERR "Repertoire introuvable : $1"
    return $EX_NOINPUT
  fi
  return $EX_OK
}

# @description Verifie si une chaine est un nombre valide (entier ou decimal).
# @arg $1 string Valeur a tester.
# @stdout Aucun.
# @exitcode 0 Si numerique, 1 sinon.
# @example FN_IS_NUM "42.5"
FN_IS_NUM()
{
  printf '%s\n' "$1" | grep -Eq "$INTEGER"
}

# @description Propose un menu numerote et stocke le choix dans SELECTED_ITEM.
# @arg $1 string Titre du menu.
# @arg $2..N string Elements proposes.
# @stdout Menu interactif.
# @exitcode 0 Si selection valide, 64 si arguments insuffisants.
# @example FN_SELECT_FROM_LIST "Environnement" "DEV" "PROD"
FN_SELECT_FROM_LIST()
{
  if [ "$1" = "-h" ] || [ "$1" = "--help" ]
  then
    echo "Usage : FN_SELECT_FROM_LIST \"Titre\" \"choix1\" [choix2 ...]"
    echo "Resultat stocke dans la variable globale SELECTED_ITEM."
    return $EX_OK
  fi

  if [ $# -lt 2 ]
  then
    FN_LOG_ERR "Syntaxe : FN_SELECT_FROM_LIST \"Titre\" \"choix1\" [choix2 ...]"
    return $EX_USAGE
  fi

  SH_TITRE="$1"
  shift
  SH_NB=$#
  SH_IDX=1

  FN_ECHO_JAUNE "$SH_TITRE"
  for SH_ITEM in "$@"
  do
    echo "  ${SH_IDX}) ${SH_ITEM}"
    SH_IDX=$((SH_IDX + 1))
  done

  while true
  do
    printf "Votre choix (1-%s) : " "$SH_NB"
    read -r SH_CHOIX
    if [ -n "$SH_CHOIX" ] && [ "$SH_CHOIX" -eq "$SH_CHOIX" ] 2>/dev/null \
      && [ "$SH_CHOIX" -ge 1 ] && [ "$SH_CHOIX" -le "$SH_NB" ]
    then
      SH_CNT=1
      for SH_ITEM in "$@"
      do
        if [ $SH_CNT -eq "$SH_CHOIX" ]
        then
          SELECTED_ITEM="$SH_ITEM"
          return $EX_OK
        fi
        SH_CNT=$((SH_CNT + 1))
      done
    else
      FN_ECHO_ROUGE "Choix invalide. Veuillez reessayer."
    fi
  done
}

# @description Acquiert un verrou atomique POSIX pour eviter les executions doubles.
# @arg $1 string Chemin du repertoire de verrou (ex: /tmp/mon-script.lock).
# @stdout Erreur si le verrou est deja pris.
# @exitcode 0 Si verrou acquis, 75 (EX_TEMPFAIL) sinon.
# @example FN_LOCK_ACQUIRE /tmp/backup.lock
FN_LOCK_ACQUIRE()
{
  if [ -z "$1" ]
  then
    return $EX_USAGE
  fi
  if mkdir "$1" 2>/dev/null
  then
    echo "$$" > "${1}/pid"
    return $EX_OK
  fi
  FN_LOG_ERR "Verrou actif (execution deja en cours) : $1"
  return $EX_TEMPFAIL
}

# @description Libere un verrou acquis par FN_LOCK_ACQUIRE.
# @arg $1 string Chemin du repertoire de verrou.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_LOCK_RELEASE /tmp/backup.lock
FN_LOCK_RELEASE()
{
  if [ -n "$1" ] && [ -d "$1" ]
  then
    rm -rf "$1"
  fi
}

# @description Cree un dossier temporaire securise et retourne son chemin.
# @arg $1 string Prefixe optionnel (defaut: shlib).
# @stdout Chemin du dossier temporaire cree.
# @exitcode 0 Si la creation reussit.
# @example TMP_DIR=$(FN_TEMP_DIR "monscript")
FN_TEMP_DIR()
{
  SH_PREFIX="${1:-shlib}"
  mktemp -d "/tmp/${SH_PREFIX}.XXXXXX"
}

# @description Reessaie une commande N fois avec pause entre tentatives.
# @arg $1 int Nombre maximal de tentatives.
# @arg $2 int Delai en secondes entre tentatives.
# @arg $3..N string Commande et ses arguments.
# @stdout Sortie de la commande et avertissements en cas de nouvel essai.
# @exitcode 0 Si la commande reussit, dernier code retour sinon.
# @example FN_RETRY 3 5 curl -fsS https://example.com
FN_RETRY()
{
  if [ $# -lt 3 ]
  then
    echo "Usage : FN_RETRY <tentatives> <delai-sec> <commande...>" >&2
    return $EX_USAGE
  fi
  SH_MAX="$1"
  SH_DELAY="$2"
  shift 2
  SH_TRY=1
  while [ $SH_TRY -le "$SH_MAX" ]
  do
    if "$@"
    then
      return $EX_OK
    fi
    SH_RC=$?
    if [ $SH_TRY -lt "$SH_MAX" ]
    then
      FN_LOG_WARN "Echec ($SH_TRY/$SH_MAX), nouvel essai dans ${SH_DELAY}s..."
      sleep "$SH_DELAY"
    fi
    SH_TRY=$((SH_TRY + 1))
  done
  return $SH_RC
}

# @description Execute une commande ou l'affiche seulement si DRY_RUN=1.
# @arg $@ string Commande et arguments a executer.
# @stdout Sortie de la commande ou trace [DRY-RUN].
# @exitcode 0 Si dry-run ou succes, code retour de la commande sinon.
# @example FN_RUN systemctl reload nginx
FN_RUN()
{
  if [ "$DRY_RUN" = "1" ]
  then
    FN_LOG_INFO "[DRY-RUN] $*"
    return $EX_OK
  fi
  "$@"
}

# @description Charge un fichier .conf apres controle d'existence et de droits.
# @arg $1 string Chemin du fichier .conf.
# @stdout Erreur sur stderr si absent, illisible ou modifiable par tous.
# @exitcode 0 Si charge, 66 (EX_NOINPUT) ou 77 (EX_NOPERM) sinon.
# @example FN_LOAD_CONF /etc/mon-outil/app.conf
FN_LOAD_CONF()
{
  FN_CHECK_FILE "$1" || return $EX_NOINPUT
  if [ -n "$(find "$1" -prune -perm -0002 2>/dev/null)" ]
  then
    FN_LOG_ERR "Fichier conf modifiable par tous (refuse) : $1"
    return $EX_NOPERM
  fi
  . "$1"
}

# @description Verifie qu'une ou plusieurs variables sont definies et non vides.
# @arg $@ string Noms des variables (sans le signe $).
# @stdout Erreur sur stderr pour chaque variable manquante.
# @exitcode 0 Si toutes sont definies, 78 (EX_CONFIG) sinon.
# @example FN_REQUIRE_VAR BACKUP_DIR TARGET_HOST
FN_REQUIRE_VAR()
{
  SH_ERR=0
  for SH_VAR in "$@"
  do
    case "$SH_VAR" in
      *[!A-Za-z0-9_]*|[0-9]*|"")
        FN_LOG_ERR "Nom de variable invalide : $SH_VAR"
        SH_ERR=1
        continue
        ;;
    esac
    eval "SH_VAL=\"\${${SH_VAR}:-}\""
    if [ -z "$SH_VAL" ]
    then
      FN_LOG_ERR "Variable obligatoire manquante : $SH_VAR"
      SH_ERR=1
    fi
  done
  if [ $SH_ERR -eq 1 ]
  then
    return $EX_CONFIG
  fi
  return $EX_OK
}

# @description Verifie que le script tourne sous un utilisateur precis.
# @arg $1 string Nom du compte attendu (ex: ansible).
# @stdout Erreur fatale sur stderr si le compte ne correspond pas.
# @exitcode 0 Si conforme, quitte avec 77 (EX_NOPERM) sinon.
# @example FN_CHECK_USER ansible
FN_CHECK_USER()
{
  SH_CUR=$(id -un)
  if [ "$SH_CUR" != "$1" ]
  then
    FN_ERREUR $EX_NOPERM "Execution requise sous '$1' (actuel: $SH_CUR)."
  fi
}

# @description Verifie qu'un fichier ou son dossier parent est inscriptible.
# @arg $1 string Chemin du fichier ou repertoire cible.
# @stdout Erreur sur stderr si ecriture impossible.
# @exitcode 0 Si inscriptible, 73 (EX_CANTCREAT) sinon.
# @example FN_CHECK_WRITABLE /var/log/mon-script.log
FN_CHECK_WRITABLE()
{
  if [ -e "$1" ]
  then
    if [ -w "$1" ]
    then
      return $EX_OK
    fi
  else
    SH_PARENT=$(dirname "$1")
    if [ -d "$SH_PARENT" ] && [ -w "$SH_PARENT" ]
    then
      return $EX_OK
    fi
  fi
  FN_LOG_ERR "Ecriture impossible sur : $1"
  return $EX_CANTCREAT
}

# @description Verifie qu'un chemin dispose d'au moins N MiB d'espace libre.
# @arg $1 string Chemin ou point de montage a controler.
# @arg $2 int Seuil minimal en MiB.
# @stdout Erreur sur stderr si espace insuffisant.
# @exitcode 0 Si suffisant, 73 (EX_CANTCREAT) sinon.
# @example FN_CHECK_DISK_FREE /var/backups 500
FN_CHECK_DISK_FREE()
{
  SH_AVAIL=$(df -Pk "$1" 2>/dev/null | awk 'NR==2 {print int($4/1024)}')
  if [ -z "$SH_AVAIL" ] || [ "$SH_AVAIL" -lt "$2" ]
  then
    FN_LOG_ERR "Espace libre insuffisant sur $1 (${SH_AVAIL:-0} MiB < $2 MiB)"
    return $EX_CANTCREAT
  fi
  return $EX_OK
}

# @description Valide strictement une adresse IPv4 (4 octets de 0 a 255).
# @arg $1 string Adresse IPv4 a tester.
# @stdout Aucun.
# @exitcode 0 Si valide, 1 sinon.
# @example FN_IS_IPV4 "198.18.10.1"
FN_IS_IPV4()
{
  printf '%s\n' "$1" | awk -F. '
    NF != 4 { exit 1 }
    {
      for (i = 1; i <= 4; i++) {
        if ($i !~ /^[0-9]+$/ || $i < 0 || $i > 255) exit 1
      }
    }
  '
}

# @description Verifie si une unite systemd est active.
# @arg $1 string Nom de l'unite systemd.
# @stdout Aucun.
# @exitcode 0 Si active, non-nul sinon.
# @example FN_IS_SERVICE_ACTIVE nginx.service
FN_IS_SERVICE_ACTIVE()
{
  command -v systemctl >/dev/null 2>&1 || return $EX_UNAVAILABLE
  systemctl is-active --quiet "$1"
}

# @description Retourne l'identifiant de distribution (debian, ubuntu...).
# @arg Aucun.
# @stdout Identifiant OS en minuscules (ou unknown).
# @exitcode 0 Toujours.
# @example OS_ID=$(FN_GET_OS)
FN_GET_OS()
{
  if [ -r /etc/os-release ]
  then
    awk -F= '$1 == "ID" { gsub(/"/, "", $2); print $2; exit }' /etc/os-release
    return $EX_OK
  fi
  echo "unknown"
}

# @description Cree une copie horodatee d'un fichier avant modification.
# @arg $1 string Chemin du fichier source.
# @stdout Chemin du fichier de sauvegarde cree.
# @exitcode 0 Si copie reussie, 66 (EX_NOINPUT) sinon.
# @example BAK=$(FN_BACKUP_FILE /etc/hosts)
FN_BACKUP_FILE()
{
  FN_CHECK_FILE "$1" || return $EX_NOINPUT
  SH_BAK="${1}.bak.$(FN_TIMESTAMP)"
  cp -p "$1" "$SH_BAK" || return $EX_IOERR
  echo "$SH_BAK"
}

# @description Cree un fichier temporaire securise et retourne son chemin.
# @arg $1 string Prefixe optionnel (defaut: shlib).
# @stdout Chemin du fichier temporaire cree.
# @exitcode 0 Si la creation reussit.
# @example TMP_FILE=$(FN_TEMP_FILE "sync")
FN_TEMP_FILE()
{
  SH_PREFIX="${1:-shlib}"
  mktemp "/tmp/${SH_PREFIX}.XXXXXX"
}

# @description Ecrit stdin dans un fichier cible de facon atomique (mktemp+mv).
# @arg $1 string Chemin du fichier destination.
# @arg $2 string Mode chmod optionnel (defaut: 0644).
# @stdout Aucun.
# @exitcode 0 Si ecriture reussie, 73 (EX_CANTCREAT) sinon.
# @example printf 'ok\n' | FN_ATOMIC_WRITE /etc/mon-app.conf 0640
FN_ATOMIC_WRITE()
{
  SH_DEST="$1"
  SH_MODE="${2:-0644}"
  SH_DIR=$(dirname "$SH_DEST")
  SH_TMP=$(mktemp "${SH_DIR}/.tmp.XXXXXX") || return $EX_CANTCREAT
  if cat > "$SH_TMP" && chmod "$SH_MODE" "$SH_TMP" && mv -f "$SH_TMP" "$SH_DEST"
  then
    return $EX_OK
  fi
  rm -f "$SH_TMP"
  return $EX_IOERR
}

# @description Envoie un message dans syslog/journald via logger.
# @arg $1 string Tag applicatif (ex: mon-script).
# @arg $2 string Priorite syslog (info, warning, err).
# @arg $3 string Message a journaliser.
# @stdout Aucun.
# @exitcode 0 Si envoye, 69 (EX_UNAVAILABLE) si logger absent.
# @example FN_LOG_SYSLOG "backup-oci" "err" "Echec restic"
FN_LOG_SYSLOG()
{
  command -v logger >/dev/null 2>&1 || return $EX_UNAVAILABLE
  logger -t "$1" -p "user.${2}" -- "$3"
}

# @description Effectue une rotation simple d'un fichier de log s'il depasse N Ko.
# @arg $1 string Chemin du fichier de log (defaut: $LOG_FILE).
# @arg $2 int Taille maximale en Ko (defaut: 1024).
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_LOG_ROTATE /var/log/mon-script.log 2048
FN_LOG_ROTATE()
{
  SH_LF="${1:-$LOG_FILE}"
  SH_MAX_KB="${2:-1024}"
  if [ -z "$SH_LF" ] || [ ! -f "$SH_LF" ]
  then
    return $EX_OK
  fi
  SH_BYTES=$(wc -c < "$SH_LF" | tr -d ' ')
  SH_CUR_KB=$((SH_BYTES / 1024))
  if [ $SH_CUR_KB -ge "$SH_MAX_KB" ]
  then
    mv -f "$SH_LF" "${SH_LF}.1"
  fi
}

# @description Convertit un nombre d'octets en unite lisible (B/KiB/MiB/GiB).
# @arg $1 int Taille en octets.
# @stdout Taille formatee (ex: 12.40 MiB).
# @exitcode 0 Toujours.
# @example FN_HUMAN_BYTES 10485760
FN_HUMAN_BYTES()
{
  awk -v B="$1" 'BEGIN {
    split("B KiB MiB GiB TiB", U, " ")
    I = 1
    while (B >= 1024 && I < 5) { B /= 1024; I++ }
    printf "%.2f %s\n", B, U[I]
  }'
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

# 1. Extensions Bash globales (uniquement si /bin/bash)
if [ -n "$BASH_VERSION" ] && [ -r "$SH_LIB_DIR/common-bash.bash" ]
then
  . "$SH_LIB_DIR/common-bash.bash"
fi

# 2. Surcharges et fonctions POSIX locales a la machine (/bin/sh et /bin/bash)
if [ -r "$SH_LIB_DIR/common-local.sh" ]
then
  . "$SH_LIB_DIR/common-local.sh"
fi

# 3. Surcharges et fonctions Bash locales a la machine (uniquement si /bin/bash)
if [ -n "$BASH_VERSION" ] && [ -r "$SH_LIB_DIR/common-local-bash.bash" ]
then
  . "$SH_LIB_DIR/common-local-bash.bash"
fi

# Mode execution directe (./common.sh -h ou -v)
if [ "$(basename "$0")" = "common.sh" ]
then
  for SH_CLI_ARG in "$@"
  do
    if [ "$SH_CLI_ARG" = "-h" ] || [ "$SH_CLI_ARG" = "--help" ]
    then
      FN_AIDE
      exit $EX_OK
    fi
    if [ "$SH_CLI_ARG" = "-v" ] || [ "$SH_CLI_ARG" = "--version" ]
    then
      echo "common.sh version $SH_LIB_VERSION"
      exit $EX_OK
    fi
  done
  FN_AIDE
  exit $EX_OK
fi

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
