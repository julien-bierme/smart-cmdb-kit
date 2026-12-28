#
# Auteur       : Julien Bierme
# Fichier      : 10-aliases.bashrc
# Description  : Alias, fonctions interactives et aide dynamique (ahelp).
# Usage        : Charge automatiquement par /etc/bashrc.d/*.bashrc
# Dependances  : bash, awk, ip, ss, journalctl, systemctl, openssl, curl, git
#
################################################################################

# ------------------------------------ #
#    DEBUT      10-aliases.bashrc      #
# ------------------------------------ #

# Dependances #

# Ne rien executer en shell non interactif
case "$-" in
  *i*) ;;
  *) return ;;
esac

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

EX_OK=0
EX_USAGE=64

ALIASES_GLOBAL_FILE="/etc/bashrc.d/10-aliases.bashrc"
ALIASES_LOCAL_FILE="/etc/bashrc.d/99-local-aliases.bashrc"

# ---------------------------------------------------------------------------- #
# Fonctions                                                                    #
# ---------------------------------------------------------------------------- #

# @description Cree un repertoire et s'y deplace immediatement.
# @arg $1 string Chemin du repertoire a creer.
# @stdout Aucun.
# @exitcode 0 Si la creation et le deplacement reussissent.
# @example mkcd /tmp/test
FN_MKCD()
{
  if [ -z "$1" ]
  then
    echo "Usage : mkcd <dossier>" >&2
    return $EX_USAGE
  fi
  mkdir -p "$1" && cd "$1"
}

# @description Affiche un fichier de config sans commentaires ni lignes vides.
# @arg $1 string Chemin du fichier a lire.
# @stdout Lignes actives du fichier.
# @exitcode 0 Si la lecture reussit.
# @example cleanconf /etc/ssh/sshd_config
FN_CLEANCONF()
{
  if [ -z "$1" ] || [ ! -r "$1" ]
  then
    echo "Usage : cleanconf <fichier>" >&2
    return $EX_USAGE
  fi
  grep -Ev '^[[:space:]]*(#|$)' "$1"
}

# @description Affiche les 20 plus gros fichiers sous le dossier courant.
# @arg $1 string Dossier cible optionnel (defaut: .).
# @stdout Tailles lisibles et chemins tries decroissants.
# @exitcode 0 Toujours.
# @example bigfiles /var/log
FN_BIGFILES()
{
  BF_DIR="${1:-.}"
  find "$BF_DIR" -type f -printf '%s %p\n' 2>/dev/null \
    | sort -nr | head -n 20 | numfmt --to=iec --field=1
}

# @description Liste les 20 fichiers modifies le plus recemment.
# @arg $1 string Dossier cible optionnel (defaut: .).
# @stdout Date de modification et chemins.
# @exitcode 0 Toujours.
# @example recent /etc
FN_RECENT()
{
  REC_DIR="${1:-.}"
  find "$REC_DIR" -type f -printf '%TY-%Tm-%Td %TH:%TM %p\n' 2>/dev/null \
    | sort -r | head -n 20
}

# @description Affiche une arborescence (tree ou repli find natif).
# @arg $1 int Profondeur maximale (defaut: 2).
# @stdout Arborescence du dossier courant.
# @exitcode 0 Toujours.
# @example tree2 3
FN_TREE()
{
  TR_DEPTH="${1:-2}"
  if command -v tree >/dev/null 2>&1
  then
    tree -L "$TR_DEPTH" -C
    return $EX_OK
  fi
  find . -maxdepth "$TR_DEPTH" 2>/dev/null | sed 's|[^/]*/|  |g'
}

# @description Cree une sauvegarde horodatee d'un fichier avant modification.
# @arg $1 string Chemin du fichier ou dossier a sauvegarder.
# @stdout Chemin de la copie creee.
# @exitcode 0 Si la copie reussit.
# @example bak /etc/nginx/nginx.conf
FN_BACKUP()
{
  if [ -z "$1" ] || [ ! -e "$1" ]
  then
    echo "Usage : bak <fichier-ou-dossier>" >&2
    return $EX_USAGE
  fi
  BAK_DEST="${1}.bak.$(date +%Y%m%d-%H%M%S)"
  cp -a "$1" "$BAK_DEST" && echo "Sauvegarde creee : $BAK_DEST"
}

# @description Decompresse automatiquement une archive selon son extension.
# @arg $1 string Chemin du fichier archive.
# @stdout Sortie de l'extracteur.
# @exitcode 0 Si l'extraction reussit.
# @example extract archive.tar.gz
FN_EXTRACT()
{
  if [ -z "$1" ] || [ ! -f "$1" ]
  then
    echo "Usage : extract <archive>" >&2
    return $EX_USAGE
  fi
  case "$1" in
    *.tar.bz2|*.tbz2) tar xjf "$1" ;;
    *.tar.gz|*.tgz)   tar xzf "$1" ;;
    *.tar.xz|*.txz)   tar xJf "$1" ;;
    *.tar.zst)        tar --zstd -xf "$1" ;;
    *.tar)            tar xf "$1" ;;
    *.bz2)            bunzip2 "$1" ;;
    *.gz)             gunzip "$1" ;;
    *.xz)             unxz "$1" ;;
    *.zip)            unzip "$1" ;;
    *.7z)             7z x "$1" ;;
    *.rar)            unrar x "$1" ;;
    *)
      echo "Format non supporte : $1" >&2
      return 1
      ;;
  esac
}

# @description Affiche les N dernieres lignes de journal d'une unite systemd.
# @arg $1 string Nom du service ou timer systemd.
# @arg $2 int Nombre de lignes optionnel (defaut: 50).
# @stdout Sortie journalctl sans pagination.
# @exitcode 0 Si la lecture reussit.
# @example jlog nginx.service 100
FN_JLOG()
{
  if [ -z "$1" ]
  then
    echo "Usage : jlog <unite-systemd> [nb-lignes]" >&2
    return $EX_USAGE
  fi
  JLOG_LINES="${2:-50}"
  journalctl -u "$1" -n "$JLOG_LINES" --no-pager
}

# @description Suit en temps reel les logs d'une unite systemd.
# @arg $1 string Nom du service systemd.
# @stdout Flux journalctl en continu.
# @exitcode 0 Si interrompu proprement.
# @example jfollow ssh.service
FN_JFOLLOW()
{
  if [ -z "$1" ]
  then
    echo "Usage : jfollow <unite-systemd>" >&2
    return $EX_USAGE
  fi
  journalctl -u "$1" -f -n 30
}

# @description Affiche les logs systeme des N dernieres minutes.
# @arg $1 int Nombre de minutes (defaut: 15).
# @stdout Sortie journalctl sans pagination.
# @exitcode 0 Toujours.
# @example jsince 30
FN_JSINCE()
{
  JS_MIN="${1:-15}"
  journalctl --since "${JS_MIN} min ago" --no-pager
}

# @description Verifie si la machine attend un redemarrage (Debian/Ubuntu).
# @arg Aucun.
# @stdout Statut et paquets declencheurs le cas echeant.
# @exitcode 0 Si aucun reboot requis, 1 si reboot requis.
# @example rebootreq
FN_REBOOT_CHECK()
{
  if [ -f /var/run/reboot-required ]
  then
    echo "REBOOT REQUIS sur $(hostname)"
    if [ -r /var/run/reboot-required.pkgs ]
    then
      echo "Paquets :"
      cat /var/run/reboot-required.pkgs
    fi
    return 1
  fi
  echo "Aucun reboot requis."
  return $EX_OK
}

# @description Resume le nombre de sockets TCP par etat.
# @arg Aucun.
# @stdout Compteur par etat TCP trie decroissant.
# @exitcode 0 Toujours.
# @example tcpstats
FN_TCPSTATS()
{
  ss -tan | awk 'NR>1 {S[$1]++} END {for (k in S) printf "%6d %s\n", S[k], k}' \
    | sort -nr
}

# @description Affiche les 30 derniers echecs d'authentification SSH du boot.
# @arg Aucun.
# @stdout Lignes SSH filtrees.
# @exitcode 0 Si des lignes existent.
# @example authfail
FN_AUTHFAIL()
{
  journalctl -u ssh -u sshd -b --no-pager \
    | grep -Ei 'failed|invalid|refused|disconnect' \
    | tail -n 30
}

# @description Inspecte le certificat TLS distant (sujet, emetteur, dates, SAN).
# @arg $1 string Nom d'hote ou IP.
# @arg $2 int Port optionnel (defaut: 443).
# @stdout Details du certificat X.509.
# @exitcode 0 Si la connexion TLS reussit.
# @example certinfo example.com 443
FN_CERTINFO()
{
  if [ -z "$1" ]
  then
    echo "Usage : certinfo <hote> [port]" >&2
    return $EX_USAGE
  fi
  CERT_HOST="$1"
  CERT_PORT="${2:-443}"
  echo | openssl s_client -servername "$CERT_HOST" \
    -connect "${CERT_HOST}:${CERT_PORT}" 2>/dev/null \
    | openssl x509 -noout -subject -issuer -dates -ext subjectAltName
}

# @description Inspecte un certificat X.509 local (.crt ou .pem).
# @arg $1 string Chemin du fichier certificat.
# @stdout Sujet, emetteur, dates et SAN.
# @exitcode 0 Si la lecture reussit.
# @example certfile /etc/ssl/certs/mon-cert.pem
FN_CERTFILE()
{
  if [ -z "$1" ] || [ ! -r "$1" ]
  then
    echo "Usage : certfile <fichier.crt|pem>" >&2
    return $EX_USAGE
  fi
  openssl x509 -in "$1" -noout -subject -issuer -dates -ext subjectAltName
}

# @description Teste rapidement l'ouverture d'un port TCP sans nc ni telnet.
# @arg $1 string Hote ou IP cible.
# @arg $2 int Port TCP cible.
# @arg $3 int Timeout en secondes (defaut: 3).
# @stdout Statut OPEN ou CLOSED.
# @exitcode 0 Si le port repond, 1 sinon.
# @example portcheck 10.0.0.1 22
FN_PORTCHECK()
{
  if [ -z "$1" ] || [ -z "$2" ]
  then
    echo "Usage : portcheck <hote> <port> [timeout]" >&2
    return $EX_USAGE
  fi
  PC_TIMEOUT="${3:-3}"
  if timeout "$PC_TIMEOUT" bash -c "exec 3<>/dev/tcp/$1/$2" 2>/dev/null
  then
    echo "OPEN : ${1}:${2}"
    return $EX_OK
  fi
  echo "CLOSED/FILTERED : ${1}:${2}"
  return 1
}

# @description Recherche un processus actif sans afficher la commande grep.
# @arg $1 string Motif de recherche.
# @stdout Lignes correspondantes de ps aux.
# @exitcode 0 Si au moins un processus correspond.
# @example psg nginx
FN_PSG()
{
  if [ -z "$1" ]
  then
    echo "Usage : psg <motif>" >&2
    return $EX_USAGE
  fi
  ps aux | grep -i --color=auto "[${1:0:1}]${1:1}"
}

# @description Recherche des fichiers par nom insensible a la casse.
# @arg $1 string Motif du nom de fichier.
# @stdout Chemins correspondants.
# @exitcode 0 Toujours.
# @example ff nginx
FN_FINDNAME()
{
  if [ -z "$1" ]
  then
    echo "Usage : ff <motif>" >&2
    return $EX_USAGE
  fi
  find . -iname "*${1}*" 2>/dev/null
}

# @description Recherche recursive d'une chaine de texte dans les fichiers.
# @arg $1 string Motif texte a chercher.
# @stdout Correspondances avec numeros de ligne.
# @exitcode 0 Si au moins une correspondance est trouvee.
# @example ft WireGuard
FN_GREP_TEXT()
{
  if [ -z "$1" ]
  then
    echo "Usage : ft <motif>" >&2
    return $EX_USAGE
  fi
  grep -rnI --color=auto "$1" .
}

# @description Genere un mot de passe aleatoire alphanumerique robuste.
# @arg $1 int Longueur souhaitee (defaut: 32).
# @stdout Chaine aleatoire sur stdout.
# @exitcode 0 Toujours.
# @example genpass 48
FN_GENPASS()
{
  GP_LEN="${1:-32}"
  LC_ALL=C tr -dc 'A-Za-z0-9@#%+=_-' </dev/urandom | head -c "$GP_LEN"
  echo
}

# @description Lance un serveur HTTP temporaire sur 127.0.0.1 uniquement.
# @arg $1 int Port local optionnel (defaut: 8000).
# @stdout Adresse locale d'ecoute et logs HTTP.
# @exitcode 0 Si interrompu proprement.
# @example serve 8080
FN_SERVE()
{
  SRV_PORT="${1:-8000}"
  echo "HTTP local uniquement : http://127.0.0.1:${SRV_PORT}"
  python3 -m http.server "$SRV_PORT" --bind 127.0.0.1
}

# @description Recharge l'ensemble de la configuration /etc/bashrc.d.
# @arg Aucun.
# @stdout Confirmation de rechargement.
# @exitcode 0 Toujours.
# @example reload
FN_RELOAD()
{
  for RELOAD_RC in /etc/bashrc.d/*.bashrc
  do
    if [ -r "$RELOAD_RC" ]
    then
      . "$RELOAD_RC"
    fi
  done
  unset RELOAD_RC
  echo "Configuration /etc/bashrc.d rechargee."
}

# @description Genere dynamiquement la doc des alias globaux et locaux.
# @arg $1 string Option (-h, -v, -l) ou mot-cle de filtre.
# @arg $2 string Mot-cle de filtre optionnel apres -v ou -l.
# @stdout Liste categorisee et coloree des alias et fonctions.
# @exitcode 0 Toujours.
# @example ahelp -v reseau
FN_ALIASES_HELP()
{
  AHELP_VERBOSE=0
  AHELP_LOCAL_ONLY=0
  AHELP_FILTER=""
  AHELP_FILES=""

  for AHELP_ARG in "$@"
  do
    if [ "$AHELP_ARG" = "-h" ] || [ "$AHELP_ARG" = "--help" ]
    then
      echo "Usage : ahelp [-v] [-l] [mot-cle]"
      echo "  -v      : Mode detaille (commande exacte + exemple shdoc)"
      echo "  -l      : Alias locaux uniquement (99-local-aliases.bashrc)"
      echo "  mot-cle : Filtre sur categorie, nom, commande ou description"
      return $EX_OK
    fi
    if [ "$AHELP_ARG" = "-v" ] || [ "$AHELP_ARG" = "--verbose" ]
    then
      AHELP_VERBOSE=1
      continue
    fi
    if [ "$AHELP_ARG" = "-l" ] || [ "$AHELP_ARG" = "--local" ]
    then
      AHELP_LOCAL_ONLY=1
      continue
    fi
    AHELP_FILTER="$AHELP_ARG"
  done

  if [ $AHELP_LOCAL_ONLY -eq 0 ] && [ -r "$ALIASES_GLOBAL_FILE" ]
  then
    AHELP_FILES="$ALIASES_GLOBAL_FILE"
  fi
  if [ -r "$ALIASES_LOCAL_FILE" ]
  then
    AHELP_FILES="$AHELP_FILES $ALIASES_LOCAL_FILE"
  fi
  if [ -z "$AHELP_FILES" ]
  then
    echo "Aucun fichier d'alias lisible." >&2
    return 1
  fi

  awk -v FILT="$AHELP_FILTER" -v VERB="$AHELP_VERBOSE" \
      -v LOCFILE="$ALIASES_LOCAL_FILE" '
  BEGIN {
    C_CAT = "\033[01;36m"
    C_CMD = "\033[01;32m"
    C_DIM = "\033[00;37m"
    C_YLW = "\033[00;33m"
    C_RST = "\033[00m"
    FILT_LC = tolower(FILT)
    TOTAL = 0
  }
  FNR == 1 {
    if (FILENAME == LOCFILE)
      CUR_CAT = "Local machine (99-local-aliases.bashrc)"
    else
      CUR_CAT = "General"
    LAST_CAT = ""
    CUR_FDESC = ""
    CUR_FEX = ""
  }
  /^# @description / {
    CUR_FDESC = substr($0, 16)
    next
  }
  /^# @example / {
    CUR_FEX = substr($0, 12)
    next
  }
  /^FN_[A-Z0-9_]+\(\)/ {
    FNAME = $0
    sub(/\(\).*$/, "", FNAME)
    FN_DESC[FNAME] = CUR_FDESC
    FN_EX[FNAME] = CUR_FEX
    CUR_FDESC = ""
    CUR_FEX = ""
    next
  }
  /^#[ \t]*@cat[ \t]+/ {
    CUR_CAT = $0
    sub(/^#[ \t]*@cat[ \t]+/, "", CUR_CAT)
    next
  }
  /^alias[ \t]+/ {
    LINE = $0
    sub(/^alias[ \t]+/, "", LINE)
    sub(/^--[ \t]+/, "", LINE)
    EQ = index(LINE, "=")
    if (EQ == 0)
      next
    NAME = substr(LINE, 1, EQ - 1)
    REST = substr(LINE, EQ + 1)
    DPOS = index(REST, " ## ")
    if (DPOS > 0) {
      CMD = substr(REST, 1, DPOS - 1)
      DESC = substr(REST, DPOS + 4)
    } else {
      CMD = REST
      DESC = ""
    }
    sub(/[ \t]+$/, "", CMD)
    F1 = substr(CMD, 1, 1)
    L1 = substr(CMD, length(CMD), 1)
    if ((F1 == "\047" && L1 == "\047") || (F1 == "\"" && L1 == "\""))
      CMD = substr(CMD, 2, length(CMD) - 2)
    if (DESC == "" && (CMD in FN_DESC))
      DESC = FN_DESC[CMD]
    EX_TXT = (CMD in FN_EX) ? FN_EX[CMD] : ""
    HAY = tolower(CUR_CAT " " NAME " " CMD " " DESC " " EX_TXT)
    if (FILT_LC != "" && index(HAY, FILT_LC) == 0)
      next
    if (CUR_CAT != LAST_CAT) {
      if (TOTAL > 0)
        printf "\n"
      printf "%s=== %s ===%s\n", C_CAT, CUR_CAT, C_RST
      LAST_CAT = CUR_CAT
    }
    if (DESC != "")
      printf "  %s%-13s%s %s\n", C_CMD, NAME, C_RST, DESC
    else
      printf "  %s%-13s%s %s-> %s%s\n", C_CMD, NAME, C_RST, C_DIM, CMD, C_RST
    if (VERB == 1) {
      if (EX_TXT != "")
        printf "  %-13s %scmd: %s | ex: %s%s\n", "", C_YLW, CMD, EX_TXT, C_RST
      else
        printf "  %-13s %scmd: %s%s\n", "", C_DIM, CMD, C_RST
    }
    TOTAL++
  }
  END {
    if (TOTAL == 0) {
      if (FILT != "")
        printf "Aucun alias trouve pour : %s\n", FILT
      else
        printf "Aucun alias actif trouve.\n"
    } else {
      printf "\n%sTotal : %d commandes (ahelp -v [filtre] pour details)%s\n",
        C_DIM, TOTAL, C_RST
    }
  }
  ' $AHELP_FILES
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

# @cat Couleurs standards
alias ls='ls --color=auto' ## Liste coloree
alias grep='grep --color=auto' ## Recherche coloree
alias fgrep='grep -F --color=auto' ## Recherche chaine fixe coloree
alias egrep='grep -E --color=auto' ## Recherche regex etendue coloree
alias diff='diff --color=auto' ## Comparaison coloree

# @cat Navigation et fichiers
alias ll='ls -alFh --color=auto' ## Liste detaillee avec tailles lisibles
alias la='ls -AF --color=auto' ## Liste avec fichiers caches
alias l='ls -CF --color=auto' ## Liste en colonnes
alias lt='ls -alFhtr --color=auto' ## Liste triee par date (recent en bas)
alias lsize='ls -alFhSr --color=auto' ## Liste triee par taille
alias ..='cd ..' ## Remonter d'un niveau
alias ...='cd ../..' ## Remonter de deux niveaux
alias ....='cd ../../..' ## Remonter de trois niveaux
alias -- -='cd -' ## Revenir au repertoire precedent
alias mkdir='mkdir -pv' ## Creation de dossiers recursive et verbeuse
alias cpv='cp -iv' ## Copie interactive et verbeuse
alias mvv='mv -iv' ## Deplacement interactif et verbeux
alias rmi='rm -i' ## Suppression avec confirmation
alias mkcd='FN_MKCD' ## Cree un dossier et y entre
alias bak='FN_BACKUP' ## Sauvegarde horodatee .bak avant modif
alias extract='FN_EXTRACT' ## Decompression auto selon extension
alias ff='FN_FINDNAME' ## Recherche fichier par nom (insensible casse)
alias ft='FN_GREP_TEXT' ## Recherche texte recursive dans fichiers
alias cleanconf='FN_CLEANCONF' ## Lit une conf sans commentaires/lignes vides
alias octal='stat -c "%a %U:%G %n"' ## Droits octaux et proprietaire
alias bigfiles='FN_BIGFILES' ## Top 20 des plus gros fichiers
alias recent='FN_RECENT' ## 20 derniers fichiers modifies
alias tree2='FN_TREE' ## Arborescence (tree ou repli find)
alias sha='sha256sum' ## Calcul rapide empreinte SHA-256
alias path='printf "%s\n" "$PATH" | tr ":" "\n"' ## Affiche PATH ligne par ligne

# @cat Stockage et systeme
alias dfh='df -hT -x tmpfs -x devtmpfs -x squashfs' ## Espace disques reels
alias duh='du -h --max-depth=1 | sort -h' ## Taille des sous-dossiers niveau 1
alias duhs='du -ah --max-depth=2 2>/dev/null | sort -hr | head -n 20' ## Top 20
alias lsblkf='lsblk -f -o NAME,SIZE,FSTYPE,LABEL,FSUSE%,MOUNTPOINTS' ## Disques
alias mounts='mount | column -t' ## Points de montage alignes
alias freeh='free -h' ## Memoire RAM et swap lisibles
alias memtop='ps aux --sort=-%mem | head -n 15' ## Top 15 processus RAM
alias cputop='ps aux --sort=-%cpu | head -n 15' ## Top 15 processus CPU
alias psg='FN_PSG' ## Recherche un processus actif
alias zombies='ps aux | awk "\$8 ~ /Z/ {print}"' ## Processus zombies
alias lastboot='who -b; uptime -p' ## Date de dernier boot et uptime
alias dmesge='sudo dmesg -T --level=err,warn' ## Erreurs/warnings noyau
alias rebootreq='FN_REBOOT_CHECK' ## Verifie si reboot systeme requis
alias aptup='sudo apt update && apt list --upgradable' ## Paquets a mettre a jour
alias aptclean='sudo apt autoremove --purge -y && sudo apt clean' ## Nettoyage

# @cat Reseau et securite
alias ports='ss -tulpen' ## Ports en ecoute (IPv4/IPv6 + processus)
alias ports4='ss -tulpen4' ## Ports en ecoute IPv4
alias ports6='ss -tulpen6' ## Ports en ecoute IPv6
alias estab='ss -tunp state established' ## Connexions reseau etablies
alias tcpstats='FN_TCPSTATS' ## Compteur d'etats TCP
alias ipa='ip -br -c a' ## Interfaces reseau et adresses IP
alias routes='ip -c route' ## Table de routage
alias neigh='ip -c neigh' ## Table ARP/NDP (voisins)
alias myip='curl -4 -sS --max-time 5 https://ifconfig.me/ip; echo' ## IPv4 pub
alias myip6='curl -6 -sS --max-time 5 https://ifconfig.me/ip; echo' ## IPv6 pub
alias ping5='ping -c 5' ## Ping limite a 5 paquets
alias digs='dig +short' ## Resolution DNS concise
alias revdns='dig +short -x' ## Resolution DNS inverse (PTR)
alias httphead='curl -I -L -sS --max-time 5' ## En-tetes HTTP distants
alias certinfo='FN_CERTINFO' ## Inspecte un certificat TLS distant
alias certfile='FN_CERTFILE' ## Inspecte un certificat X.509 local
alias portcheck='FN_PORTCHECK' ## Test rapide port TCP sans nc/telnet
alias authlog='journalctl -u ssh -u sshd -n 50 --no-pager' ## 50 logs SSH
alias authfail='FN_AUTHFAIL' ## 30 derniers echecs SSH du boot
alias nftlist='sudo nft list ruleset' ## Regles pare-feu nftables actives
alias wgshow='sudo wg show' ## Etat des tunnels WireGuard
alias f2bs='sudo fail2ban-client status' ## Statut Fail2ban

# @cat Systemd et journaux
alias st='systemctl status' ## Statut d'une unite systemd
alias sfail='systemctl --failed' ## Unites systemd en echec
alias slist='systemctl list-units --type=service --state=running' ## Services OK
alias stimers='systemctl list-timers --all' ## Liste de tous les timers
alias scat='systemctl cat' ## Contenu d'une unite + drop-ins
alias sdaemon='sudo systemctl daemon-reload' ## Recharge les fichiers systemd
alias sstart='sudo systemctl start' ## Demarre un service
alias sstop='sudo systemctl stop' ## Arrete un service
alias srestart='sudo systemctl restart' ## Redemarre un service
alias sreload='sudo systemctl reload' ## Recharge la conf d'un service
alias jerr='journalctl -p err -b --no-pager' ## Erreurs depuis le boot
alias jwarn='journalctl -p warning -b --no-pager' ## Warnings+erreurs du boot
alias jboot='journalctl -b --no-pager' ## Journal complet du boot
alias jlog='FN_JLOG' ## Dernieres lignes d'un service systemd
alias jfollow='FN_JFOLLOW' ## Logs d'un service en temps reel
alias jsince='FN_JSINCE' ## Logs systeme des N dernieres minutes

# @cat Git et outils
alias gs='git status -sb' ## Statut Git compact
alias gd='git diff' ## Diff espace de travail
alias gds='git diff --staged' ## Diff fichiers indexes
alias gl='git log --oneline --decorate -n 20' ## 20 derniers commits
alias ggraph='git log --graph --oneline --decorate -n 20' ## Graphe commits
alias gb='git branch -a' ## Liste toutes les branches
alias gpull='git pull --ff-only' ## Pull securise sans merge implicite
alias groot='cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"' ## Racine
alias jsonpp='python3 -m json.tool' ## Formate un flux JSON proprement
alias serve='FN_SERVE' ## Serveur HTTP local 127.0.0.1 uniquement
alias genpass='FN_GENPASS' ## Mot de passe aleatoire robuste
alias reload='FN_RELOAD' ## Recharge /etc/bashrc.d/*.bashrc
alias cls='clear' ## Efface le terminal
alias ahelp='FN_ALIASES_HELP' ## Aide dynamique des alias (-v, -l, filtre)

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
