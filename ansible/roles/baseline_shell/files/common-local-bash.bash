#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : common-local-bash.bash
# Description  : Extensions Bash locales propres a cette machine.
# Usage        : Charge automatiquement par /usr/local/lib/sh/common.sh (Bash)
# Dependances  : bash (>= 4.0)
#
################################################################################

# ------------------------------------ #
#    DEBUT      common-local-bash      #
# ------------------------------------ #

# Dependances #

if [ -z "$BASH_VERSION" ]
then
  return 0 2>/dev/null || exit 0
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

# Variables ou tableaux Bash specifiques a cette machine.

# ---------------------------------------------------------------------------- #
# Fonctions                                                                    #
# ---------------------------------------------------------------------------- #

# Ajouter ici les fonctions avancees Bash propres a cette machine.

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

# Aucun traitement direct : fichier destine a etre source par common.sh.

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
