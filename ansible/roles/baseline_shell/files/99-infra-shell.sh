#! /bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : 99-infra-shell.sh
# Description  : Export SH_LIB et chargement de secours de /etc/bashrc.d.
#
################################################################################

# ------------------------------------ #
#    DEBUT      99-infra-shell.sh      #
# ------------------------------------ #

export SH_LIB="/usr/local/lib/sh/common.sh"

if [ -n "$BASH_VERSION" ] && [ -z "$INFRA_SHELL_LOADED" ]
then
  case "$-" in
    *i*)
      for INFRA_RC in /etc/bashrc.d/*.bashrc
      do
        [ -r "$INFRA_RC" ] && . "$INFRA_RC"
      done
      unset INFRA_RC
      ;;
  esac
fi

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
