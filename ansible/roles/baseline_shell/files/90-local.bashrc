#
# Auteur       : Julien Bierme
# Fichier      : 90-local.bashrc
# Description  : Surcharges locales de session propres a cette machine.
#
################################################################################

# ------------------------------------ #
#    DEBUT      90-local.bashrc        #
# ------------------------------------ #

# Ne rien executer en shell non interactif
case "$-" in
  *i*) ;;
  *) return ;;
esac

# Exemples de surcharges locales (non ecrasees par Ansible) :
# PROMPT_ENV="PVE"
# TMOUT=1800
# export PATH="$PATH:/opt/outils/bin"

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
