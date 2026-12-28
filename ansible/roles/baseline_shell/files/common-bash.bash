#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : common-bash.bash
# Description  : Extensions Bash chargees automatiquement par common.sh.
# Usage        : Charge automatiquement par /usr/local/lib/sh/common.sh
# Dependances  : bash (>= 4.0), timeout
#
################################################################################

# ------------------------------------ #
#    DEBUT      common-bash.bash       #
# ------------------------------------ #

# Ne rien charger hors Bash
if [ -z "$BASH_VERSION" ]
then
  return 0 2>/dev/null || exit 0
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

SH_LIB_BASH_LOADED=1

# ---------------------------------------------------------------------------- #
# Fonctions                                                                    #
# ---------------------------------------------------------------------------- #

# @description Gestionnaire de trap ERR affichant la ligne et la commande.
# @arg $1 int Code retour de la commande en echec.
# @arg $2 int Numero de ligne de l'erreur.
# @arg $3 string Commande fautive.
# @stdout Diagnostic detaille sur stderr.
# @exitcode $1 Code d'erreur transmis.
# @example trap 'FN_ON_ERR $? $LINENO "$BASH_COMMAND"' ERR
FN_ON_ERR()
{
  ERR_RC="$1"
  ERR_LINE="$2"
  ERR_CMD="$3"
  ERR_FUNC="${FUNCNAME[1]:-main}"
  FN_LOG_ERR "Echec (rc=${ERR_RC}) ligne ${ERR_LINE} dans ${ERR_FUNC} : ${ERR_CMD}"
  exit $ERR_RC
}

# @description Active le mode strict Bash (erreurs, vars non definies, pipefail).
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_STRICT_MODE
FN_STRICT_MODE()
{
  set -eEuo pipefail
  IFS=$'\n\t'
  trap 'FN_ON_ERR $? $LINENO "$BASH_COMMAND"' ERR
}

# @description Verifie si une valeur appartient a une liste ou un tableau Bash.
# @arg $1 string Valeur recherchee.
# @arg $2..N string Elements de la liste/tableau.
# @stdout Aucun.
# @exitcode 0 Si trouvee, 1 sinon.
# @example FN_IN_ARRAY "prod" "${ENVS[@]}"
FN_IN_ARRAY()
{
  ARR_NEEDLE="$1"
  shift
  for ARR_ITEM in "$@"
  do
    if [ "$ARR_ITEM" = "$ARR_NEEDLE" ]
    then
      return 0
    fi
  done
  return 1
}

# @description Joint plusieurs arguments avec un delimiteur (sans sous-shell).
# @arg $1 string Separateur (caractere ou chaine).
# @arg $2..N string Elements a joindre.
# @stdout Chaine jointe.
# @exitcode 0 Toujours.
# @example FN_JOIN_BY ", " "web1" "web2" "web3"
FN_JOIN_BY()
{
  JOIN_SEP="$1"
  shift
  JOIN_OUT="$1"
  shift || return 0
  for JOIN_ITEM in "$@"
  do
    JOIN_OUT="${JOIN_OUT}${JOIN_SEP}${JOIN_ITEM}"
  done
  printf '%s\n' "$JOIN_OUT"
}

# @description Supprime les espaces en debut et fin de chaine en pur Bash.
# @arg $1 string Chaine d'entree.
# @stdout Chaine nettoyee.
# @exitcode 0 Toujours.
# @example CLEAN=$(FN_TRIM "  bonjour  ")
FN_TRIM()
{
  TRIM_VAL="$1"
  TRIM_VAL="${TRIM_VAL#"${TRIM_VAL%%[![:space:]]*}"}"
  TRIM_VAL="${TRIM_VAL%"${TRIM_VAL##*[![:space:]]}"}"
  printf '%s\n' "$TRIM_VAL"
}

# @description Convertit une chaine en minuscules en pur Bash 4+.
# @arg $* string Chaine d'entree.
# @stdout Chaine en minuscules.
# @exitcode 0 Toujours.
# @example LOWER=$(FN_LOWER "Hello World")
FN_LOWER()
{
  LOWER_VAL="$*"
  printf '%s\n' "${LOWER_VAL,,}"
}

# @description Convertit une chaine en majuscules en pur Bash 4+.
# @arg $* string Chaine d'entree.
# @stdout Chaine en majuscules.
# @exitcode 0 Toujours.
# @example UPPER=$(FN_UPPER "Hello World")
FN_UPPER()
{
  UPPER_VAL="$*"
  printf '%s\n' "${UPPER_VAL^^}"
}

# @description Teste un port TCP nativement via /dev/tcp avec timeout.
# @arg $1 string Hote ou IP.
# @arg $2 int Port TCP.
# @arg $3 int Timeout en secondes (defaut: 3).
# @stdout Aucun.
# @exitcode 0 Si le port est joignable, 1 sinon.
# @example FN_CHECK_TCP 10.0.0.1 443 2
FN_CHECK_TCP()
{
  TCP_HOST="$1"
  TCP_PORT="$2"
  TCP_TIMEOUT="${3:-3}"
  timeout "$TCP_TIMEOUT" bash -c "exec 3<>/dev/tcp/${TCP_HOST}/${TCP_PORT}" \
    2>/dev/null
}

# @description Attend l'appui sur n'importe quelle touche (sans Entree).
# @arg $1 string Message optionnel.
# @stdout Message d'attente.
# @exitcode 0 Toujours.
# @example FN_PAUSE "Appuyez sur une touche..."
FN_PAUSE()
{
  PAUSE_MSG="${1:-Appuyez sur une touche pour continuer...}"
  read -r -n 1 -s -p "$PAUSE_MSG"
  echo
}

# @description Lit un secret sans l'afficher et le stocke dans SECRET_VALUE.
# @arg $1 string Invite a afficher.
# @stdout Invite sans echo de la saisie.
# @exitcode 0 Si non vide, 1 si vide.
# @example FN_ASK_SECRET "Mot de passe Vault : "
FN_ASK_SECRET()
{
  SECRET_PROMPT="${1:-Secret : }"
  SECRET_VALUE=""
  read -r -s -p "$SECRET_PROMPT" SECRET_VALUE
  echo
  if [ -z "$SECRET_VALUE" ]
  then
    return 1
  fi
  return 0
}

# @description Execute en ordre inverse (LIFO) toutes les actions de nettoyage.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example trap 'FN_CLEANUP_RUN' EXIT
FN_CLEANUP_RUN()
{
  for (( SH_I=${#SH_CLEANUP_CMDS[@]}-1; SH_I>=0; SH_I-- ))
  do
    eval "${SH_CLEANUP_CMDS[$SH_I]}" 2>/dev/null || true
  done
  SH_CLEANUP_CMDS=()
}

# @description Enregistre une commande de nettoyage executee auto en fin de script.
# @arg $* string Commande a executer sur EXIT (ex: rm -rf /tmp/xxx).
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_CLEANUP_ADD "rm -rf '$TMP_DIR'"
FN_CLEANUP_ADD()
{
  SH_CLEANUP_CMDS+=("$*")
  trap 'FN_CLEANUP_RUN' EXIT
}

# @description Acquiert un verrou noyau flock (libere meme en cas de kill -9).
# @arg $1 string Chemin du fichier de verrou (ex: /run/lock/mon-script.lock).
# @stdout Erreur si le verrou est deja pris.
# @exitcode 0 Si verrou acquis, 75 (EX_TEMPFAIL) sinon.
# @example FN_FLOCK_LOCK /tmp/mon-job.lock
FN_FLOCK_LOCK()
{
  if [ -z "$1" ]
  then
    return $EX_USAGE
  fi
  exec {SH_LOCK_FD}>>"$1" || return $EX_CANTCREAT
  if ! flock -n "$SH_LOCK_FD"
  then
    FN_LOG_ERR "Verrou flock deja actif : $1"
    return $EX_TEMPFAIL
  fi
  printf '%s\n' "$$" > "$1"
  return $EX_OK
}

# @description Demarre le chronometre interne Bash (sans fork externe).
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_TIMER_START
FN_TIMER_START()
{
  SH_TIMER_REF=$SECONDS
}

# @description Affiche la duree ecoulee depuis FN_TIMER_START (format Xm Ys).
# @arg Aucun.
# @stdout Duree formatee.
# @exitcode 0 Toujours.
# @example echo "Termine en $(FN_TIMER_SHOW)"
FN_TIMER_SHOW()
{
  SH_ELAPSED=$((SECONDS - SH_TIMER_REF))
  printf '%dm %02ds\n' $((SH_ELAPSED / 60)) $((SH_ELAPSED % 60))
}

# @description Attend l'ouverture d'un port TCP jusqu'au delai maximal.
# @arg $1 string Hote ou IP cible.
# @arg $2 int Port TCP.
# @arg $3 int Timeout global en secondes (defaut: 30).
# @stdout Aucun.
# @exitcode 0 Des que le port repond, 75 (EX_TEMPFAIL) si delai depasse.
# @example FN_WAIT_TCP 198.18.10.2 22 60
FN_WAIT_TCP()
{
  SH_WHOST="$1"
  SH_WPORT="$2"
  SH_WMAX="${3:-30}"
  SH_DEADLINE=$((SECONDS + SH_WMAX))
  while [ $SECONDS -lt $SH_DEADLINE ]
  do
    if FN_CHECK_TCP "$SH_WHOST" "$SH_WPORT" 1
    then
      return $EX_OK
    fi
    sleep 1
  done
  FN_LOG_ERR "Timeout (${SH_WMAX}s) sur ${SH_WHOST}:${SH_WPORT}"
  return $EX_TEMPFAIL
}

# @description Saisie interactive avec valeur par defaut et regex optionnelle.
# @arg $1 string Invite a afficher.
# @arg $2 string Valeur par defaut optionnelle.
# @arg $3 string Expression reguliere de validation optionnelle.
# @stdout Invite interactive (resultat dans INPUT_VALUE).
# @exitcode 0 Toujours.
# @example FN_ASK_INPUT "Port SSH" "22" '^[0-9]+$'
FN_ASK_INPUT()
{
  SH_PROMPT="$1"
  SH_DEF="${2:-}"
  SH_REGEX="${3:-}"
  while true
  do
    if [ -n "$SH_DEF" ]
    then
      read -r -p "${SH_PROMPT} [${SH_DEF}] : " INPUT_VALUE
      INPUT_VALUE="${INPUT_VALUE:-$SH_DEF}"
    else
      read -r -p "${SH_PROMPT} : " INPUT_VALUE
    fi
    if [ -z "$SH_REGEX" ] || [[ "$INPUT_VALUE" =~ $SH_REGEX ]]
    then
      return $EX_OK
    fi
    FN_ECHO_ROUGE "Format invalide. Veuillez reessayer."
  done
}

# @description Teste si une chaine correspond a une regex ERE en pur Bash.
# @arg $1 string Chaine a tester.
# @arg $2 string Expression reguliere.
# @stdout Aucun.
# @exitcode 0 Si correspondance, 1 sinon.
# @example FN_IS_REGEX "pve-01" '^[a-z0-9-]+$'
FN_IS_REGEX()
{
  [[ "$1" =~ $2 ]]
}

# @description Decoupe une chaine selon un delimiteur dans le tableau SPLIT_ITEMS.
# @arg $1 string Caractere delimiteur (ex: ; ou ,).
# @arg $2 string Chaine a decouper.
# @stdout Aucun (remplit SPLIT_ITEMS).
# @exitcode 0 Toujours.
# @example FN_SPLIT ";" "a;b;c"
FN_SPLIT()
{
  SPLIT_ITEMS=()
  IFS="$1" read -r -a SPLIT_ITEMS <<< "$2"
}

# @description Dedoublonne une liste en conservant l'ordre dans UNIQUE_ITEMS.
# @arg $@ string Elements a dedoublonner.
# @stdout Aucun (remplit UNIQUE_ITEMS).
# @exitcode 0 Toujours.
# @example FN_ARRAY_UNIQUE "a" "b" "a" "c"
FN_ARRAY_UNIQUE()
{
  declare -A SH_SEEN=()
  UNIQUE_ITEMS=()
  for SH_EL in "$@"
  do
    if [ -z "${SH_SEEN[$SH_EL]:-}" ]
    then
      SH_SEEN["$SH_EL"]=1
      UNIQUE_ITEMS+=("$SH_EL")
    fi
  done
}

# @description Encode une chaine en pourcentage URL (RFC 3986) en pur Bash.
# @arg $1 string Chaine brute a encoder.
# @stdout Chaine encodee pour URL/webhook.
# @exitcode 0 Toujours.
# @example ENC=$(FN_URL_ENCODE "alerte serveur 100%")
FN_URL_ENCODE()
{
  (
    LC_ALL=C
    SH_RAW="$1"
    SH_OUT=""
    for (( SH_I=0; SH_I<${#SH_RAW}; SH_I++ ))
    do
      SH_C="${SH_RAW:SH_I:1}"
      case "$SH_C" in
        [a-zA-Z0-9.~_-]) SH_OUT="${SH_OUT}${SH_C}" ;;
        *)
          printf -v SH_HEX '%%%02X' "'$SH_C"
          SH_OUT="${SH_OUT}${SH_HEX}"
          ;;
      esac
    done
    printf '%s\n' "$SH_OUT"
  )
}

# @description Affiche la pile d'appels Bash complete sur stderr (debug).
# @arg Aucun.
# @stdout Trace des fonctions, fichiers et lignes sur stderr.
# @exitcode 0 Toujours.
# @example FN_STACKTRACE
FN_STACKTRACE()
{
  echo "Pile d'appels :" >&2
  for (( SH_I=1; SH_I<${#FUNCNAME[@]}; SH_I++ ))
  do
    printf '  #%d %s() (%s:%s)\n' \
      "$SH_I" "${FUNCNAME[$SH_I]}" \
      "${BASH_SOURCE[$SH_I]:-?}" "${BASH_LINENO[$((SH_I - 1))]}" >&2
  done
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

# Aucun traitement direct : fichier destine a etre source par common.sh.

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
