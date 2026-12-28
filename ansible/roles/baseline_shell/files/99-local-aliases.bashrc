#
# Auteur       : Julien Bierme
# Fichier      : 99-local-aliases.bashrc
# Description  : Alias et fonctions interactives propres a cette machine.
#
################################################################################

# ------------------------------------ #
#    DEBUT      99-local-aliases       #
# ------------------------------------ #

# Ne rien executer en shell non interactif
case "$-" in
  *i*) ;;
  *) return ;;
esac

# Exemples (automatiquement detectes par ahelp et ahelp -l) :
# @cat Proxmox local
# alias pcts='pct list' ## Liste les conteneurs LXC
# alias qms='qm list' ## Liste les VM QEMU

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
