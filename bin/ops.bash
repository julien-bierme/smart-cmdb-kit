#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : ops.bash
# Description  : Cockpit interactif fzf et CLI pour piloter les outils CMDB.
# Usage        : ops.bash [commande] [args...] [--no-fzf] [-h] [-v]
# Dependances  : bash, readlink, dirname, basename, awk, grep, cut, find,
#                sort, mktemp, mkdir, chmod, rm, cat, git, ansible-vault
#
################################################################################

# ------------------------------------ #
#    DEBUT      ops                    #
# ------------------------------------ #

# Dependances #
SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/ops.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="ops"
VERSION_SCRIPT="2.0.0"
LISTE_DEPS="readlink dirname basename awk grep cut find sort mktemp mkdir"
LISTE_DEPS="$LISTE_DEPS chmod rm cat git ansible-vault"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_DATAERR=65
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_CONFIG=78

USE_FZF=0
FORCE_NO_FZF=0
MODE_PREVIEW=0
PREVIEW_ID=""
CMD_DIRECTE=""
ARGS_EXTRA=()

TMP_DIR_RAM=""
DERNIER_CHOIX=""
EDITEUR_ACTIF="vim"

# ---------------------------------------------------------------------------- #
# Fonctions                                                                    #
# ---------------------------------------------------------------------------- #

# @description Affiche l'aide CLI du cockpit ops.
# @arg Aucun.
# @stdout Texte d'aide.
# @exitcode 0 Toujours.
# @example FN_AIDE
FN_AIDE()
{
  echo "Usage : $NOM_SCRIPT [commande] [cible/options...] [--no-fzf] [-h] [-v]"
  echo "  Sans argument  : ouvre le cockpit interactif (fzf ou menu Bash)."
  echo "  sync [org]     : previsualise (--dry-run) puis synchro Forge -> Workspace."
  echo "  push [cible]   : controle, commit et push groupes (ws-push)."
  echo "  diff [cible]   : compare les fichiers Niveau 1 (sync-target diff)."
  echo "  deploy [cible] : affiche le diff puis deploie en Niveau 1 (sync-target push)."
  echo "  pull [args...] : rapatrie depuis une cible (--only-missing, --dry-run)."
  echo "  drift [args..] : audit de derive 3 couches (drift-check)."
  echo "  ssot           : regenere Mermaid et tables AUTO (ssot-gen)."
  echo "  new            : assistant de creation projet (proj-new)."
  echo "  vault          : cree, consulte, edite ou rekey un fichier ansible-vault."
  echo "  doc            : affiche la mini-doc et les guides quotidiens."
  echo "  --no-fzf       : force le menu numerote Bash natif."
  echo "  -h, --help     : affiche cette aide."
  echo "  -v, --version  : affiche la version."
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

# @description Purge integralement le dossier temporaire en RAM (/dev/shm).
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example trap FN_NETTOYER EXIT INT TERM
FN_NETTOYER()
{
  if [ -n "$TMP_DIR_RAM" ] && [ -d "$TMP_DIR_RAM" ]
  then
    rm -rf "$TMP_DIR_RAM"
  fi
}

# @description Retourne l'etat lisible d'une cle vault (infra ou admin).
# @arg $1 string Type de cle : infra ou admin.
# @stdout Etat court de la cle.
# @exitcode 0 Toujours.
# @example ETAT=$(FN_ETAT_CLE "infra")
FN_ETAT_CLE()
{
  if [ "$1" = "infra" ] && [ -r "$PI_VAULT_PASS_FILE" ]
  then
    echo "Controleur /etc/ansible"
    return $EX_OK
  fi

  if [ "$1" = "admin" ]
  then
    FIC_CR="$CRYPTOMATOR_VAULT_DIR/$VAULT_FILE_ADMIN"
  else
    FIC_CR="$CRYPTOMATOR_VAULT_DIR/$VAULT_FILE_INFRA"
  fi

  if [ -r "$FIC_CR" ] && [ -s "$FIC_CR" ]
  then
    echo "Cryptomator OK"
    return $EX_OK
  fi

  echo "Saisie manuelle"
}

# @description Affiche la previsualisation dynamique pour fzf (--preview).
# @arg $1 string Identifiant d'action du menu principal.
# @stdout Fiche de previsualisation dans le panneau droit de fzf.
# @exitcode 0 Toujours.
# @example FN_AFFICHER_PREVIEW "push"
FN_AFFICHER_PREVIEW()
{
  ETAT_I=$(FN_ETAT_CLE "infra")
  ETAT_A=$(FN_ETAT_CLE "admin")

  echo "=========================================="
  echo "Cles Vault : infra=[$ETAT_I] | admin=[$ETAT_A]"
  echo "=========================================="
  echo ""

  if [ "$1" = "sync" ]
  then
    echo "OUTIL : ws-sync.bash (cle admin)"
    echo "ROLE  : Previsualise (--dry-run), demande confirmation, clone les"
    echo "        depots manquants, pull --ff-only et synchro AGENTS.md."
    echo ""
    echo "Organisations locales presentes :"
    ls -1 "$WORKSPACE_ROOT" 2>/dev/null | grep -v '^AGENTS.md$'
    return $EX_OK
  fi

  if [ "$1" = "push" ]
  then
    echo "OUTIL : ws-push.bash (aucune cle requise)"
    echo "ROLE  : Propose ssot-gen, verifie l'absence de fuite locale,"
    echo "        affiche le diff puis commit et push vers la forge."
    echo ""
    echo "Depots actuellement modifies :"
    NB_M=0
    OLD_IFS="$IFS"
    IFS='
'
    for G_DIR in $(find "$WORKSPACE_ROOT" -mindepth 3 -maxdepth 3 \
      -type d -name ".git" | sort)
    do
      IFS="$OLD_IFS"
      R_DIR=$(dirname "$G_DIR")
      ST_R=$(git -C "$R_DIR" status --porcelain 2>/dev/null)
      if [ -n "$ST_R" ]
      then
        echo "  * ${R_DIR#$WORKSPACE_ROOT/}"
        NB_M=$((NB_M + 1))
      fi
      IFS='
'
    done
    IFS="$OLD_IFS"
    if [ $NB_M -eq 0 ]
    then
      echo "  (Workspace propre)"
    fi
    return $EX_OK
  fi

  if [ "$1" = "diff" ] || [ "$1" = "deploy" ] || [ "$1" = "pull" ]
  then
    echo "OUTIL : sync-target.bash (cle infra + SSH strict)"
    echo "ROLE  : Deploiement Niveau 1 pilote par deploy-map.csv."
    echo "  diff   : compare sha256sum et droits sans rien ecrire."
    echo "  deploy : lance diff puis pousse code + conf + vault (RAM)."
    echo "  pull   : rapatrie une modif SSH (--only-missing disponible)."
    echo ""
    echo "Entrees actives dans deploy-map.csv :"
    awk -F';' 'NR > 1 && $9 == "true" {
      printf "  * %-16s -> %-15s (%s)\n", $1, $2, $3
    }' "$CSV_DEPLOY" 2>/dev/null | sort -u
    return $EX_OK
  fi

  if [ "$1" = "drift" ]
  then
    echo "OUTIL : drift-check.bash (cle infra + SSH strict)"
    echo "ROLE  : Audit 3 couches (fichiers L1, ports/OS/systemd, snapshots 30j)"
    echo "        et generation de drift-report.md."
    echo ""
    if [ -f "$DRIFT_REPORT" ]
    then
      echo "Dernier rapport ($DRIFT_REPORT) :"
      grep -E '^\* \*\*(Execution|Synthese)' "$DRIFT_REPORT"
    else
      echo "Aucun drift-report.md genere pour l'instant."
    fi
    return $EX_OK
  fi

  if [ "$1" = "ssot" ]
  then
    echo "OUTIL : ssot-gen.bash (100% local)"
    echo "ROLE  : Lit inventory.csv, network-flows.csv et deploy-map.csv,"
    echo "        regenere topo-sites.md, flux-par-projet.md et les blocs AUTO."
    return $EX_OK
  fi

  if [ "$1" = "new" ]
  then
    echo "OUTIL : proj-new.bash (cle admin)"
    echo "ROLE  : Cree un projet en cascade : depot Forge, squelette local,"
    echo "        dossier prod infra-ops, deploy-map.csv et fiche projet."
    return $EX_OK
  fi

  if [ "$1" = "vault" ]
  then
    echo "OUTIL : Gestionnaire ansible-vault (2 cles : infra et admin)"
    echo "ROLE  : Cree un nouveau coffre (NEW_VAULT) ou gere les fichiers"
    echo "        chiffres existants (view / edit / rekey)."
    echo ""
    echo "Fichiers chiffres detectes :"
    for FIC_V in $(find "$INFRA_OPS_DIR" -path '*/.git' -prune -o \
      -type f \( -name '*.vault.*' -o -name 'vault.yml' \) -print | sort)
    do
      echo "  * ${FIC_V#$INFRA_OPS_DIR/}"
    done
    return $EX_OK
  fi

  if [ "$1" = "doc" ]
  then
    echo "OUTIL : Mini-doc integree et guides quotidiens"
    echo "ROLE  : Affiche l'aide-memoire rapide ou ouvre une fiche de"
    echo "        core/smart-cmdb/00_SYSTEM/guides/."
    return $EX_OK
  fi

  echo "Quitte le cockpit et purge la memoire temporaire (/dev/shm)."
}

# @description Permet de choisir une ligne dans un fichier CLE|Label (fzf/Bash).
# @arg $1 string Titre / invite affichee.
# @arg $2 string Chemin du fichier liste (format CLE|Description).
# @arg $3 int 1 pour activer le panneau preview fzf, 0 sinon.
# @stdout Menu interactif en mode Bash fallback.
# @exitcode 0 Si DERNIER_CHOIX contient une cle valide.
# @exitcode 1 Si l'utilisateur annule.
# @example FN_CHOISIR_ITEM "Action" "$TMP_MENU" 1
FN_CHOISIR_ITEM()
{
  DERNIER_CHOIX=""

  if [ $USE_FZF -eq 1 ]
  then
    if [ "$3" = "1" ]
    then
      CMD_PREV="bash \"$SCRIPT_CHEMIN\" --preview {1}"
      LIGNE_SEL=$(fzf --delimiter='|' --with-nth=1,2 \
        --height=85% --layout=reverse --border \
        --prompt="$1 > " \
        --preview "$CMD_PREV" \
        --preview-window="right:55%:wrap" < "$2")
    else
      LIGNE_SEL=$(fzf --delimiter='|' --with-nth=1,2 \
        --height=70% --layout=reverse --border \
        --prompt="$1 > " < "$2")
    fi

    if [ -z "$LIGNE_SEL" ]
    then
      return 1
    fi
    DERNIER_CHOIX=$(echo "$LIGNE_SEL" | cut -d'|' -f1)
    return 0
  fi

  echo ""
  echo "=== $1 ==="
  awk -F'|' '{ printf "  %2d) %-20s - %s\n", NR, $1, $2 }' "$2"
  echo "   0) Retour / Annuler"
  printf "Choix [numero] : "
  read -r NUM_SEL

  if [ -z "$NUM_SEL" ] || [ "$NUM_SEL" = "0" ]
  then
    return 1
  fi

  if ! echo "$NUM_SEL" | grep -Eq '^[0-9]+$'
  then
    echo "[ERREUR] Numero invalide." >&2
    return 1
  fi

  DERNIER_CHOIX=$(awk -F'|' -v N="$NUM_SEL" \
    'NR == N { print $1; exit }' "$2")

  if [ -z "$DERNIER_CHOIX" ]
  then
    return 1
  fi
  return 0
}

# @description Genere la liste des projets et machines actifs de deploy-map.csv.
# @arg $1 string Chemin du fichier liste a ecrire.
# @arg $2 int 1 pour inclure l'entree ALL en tete, 0 sinon.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_LISTER_CIBLES_DEPLOY "$TMP_LIST" 1
FN_LISTER_CIBLES_DEPLOY()
{
  : > "$1"
  if [ "$2" = "1" ]
  then
    echo "ALL|Toutes les cibles actives de deploy-map.csv" >> "$1"
  fi

  awk -F';' 'NR > 1 && $9 == "true" { print $1 "|[PROJET] deploy-map.csv" }' \
    "$CSV_DEPLOY" | sort -u >> "$1"
  awk -F';' 'NR > 1 && $9 == "true" { print $2 "|[MACHINE] deploy-map.csv" }' \
    "$CSV_DEPLOY" | sort -u >> "$1"
}

# @description Genere la liste des machines actives de inventory.csv.
# @arg $1 string Chemin du fichier liste a ecrire.
# @arg $2 int 1 pour inclure ALL et SNAPSHOTS en tete, 0 sinon.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_LISTER_MACHINES_INV "$TMP_LIST" 0
FN_LISTER_MACHINES_INV()
{
  : > "$1"
  if [ "$2" = "1" ]
  then
    echo "ALL|Parc complet (Couches 1 + 2 + 3)" >> "$1"
    echo "SNAPSHOTS|Couche 3 uniquement (fraicheur snapshots, sans SSH)" >> "$1"
  fi

  awk -F';' 'NR > 1 && $11 == "actif" {
    print $1 "|[" $2 "] " $12
  }' "$CSV_INVENTORY" | sort >> "$1"
}

# @description Verifie si une option figure deja dans une liste d'arguments.
# @arg $1 string Option recherchee (ex: --dry-run).
# @arg $@ string Arguments a inspecter.
# @stdout Aucun.
# @exitcode 0 Option presente, 1 sinon.
# @example FN_HAS_ARG "--dry-run" "$@"
FN_HAS_ARG()
{
  RECH="$1"
  shift
  for A_IT in "$@"
  do
    if [ "$A_IT" = "$RECH" ]
    then
      return 0
    fi
  done
  return 1
}

# @description Action sync : previsualise (--dry-run) puis confirme ws-sync.
# @arg $@ string Arguments optionnels passes en CLI.
# @stdout Sortie de ws-sync.bash.
# @exitcode 0 Toujours.
# @example FN_ACTION_SYNC "$@"
FN_ACTION_SYNC()
{
  SYNC_ARGS=("$@")

  if [ ${#SYNC_ARGS[@]} -eq 0 ] && [ -z "$CMD_DIRECTE" ]
  then
    TMP_L="$TMP_DIR_RAM/orgs.list"
    echo "ALL|Toutes les organisations Forge" > "$TMP_L"
    for ORG_I in $ORGS_DISPO
    do
      echo "$ORG_I|Organisation $ORG_I uniquement" >> "$TMP_L"
    done
    if ! FN_CHOISIR_ITEM "Organisation a synchroniser" "$TMP_L" 0
    then
      return $EX_OK
    fi
    if [ "$DERNIER_CHOIX" != "ALL" ]
    then
      SYNC_ARGS=("$DERNIER_CHOIX")
    fi
  fi

  if FN_HAS_ARG "--dry-run" "${SYNC_ARGS[@]}"
  then
    bash "$TOOLS_DIR/ws-sync.bash" "${SYNC_ARGS[@]}"
    return $EX_OK
  fi

  echo "[PREVISUALISATION] ws-sync.bash ${SYNC_ARGS[*]} --dry-run"
  bash "$TOOLS_DIR/ws-sync.bash" "${SYNC_ARGS[@]}" --dry-run

  printf "Confirmer la synchronisation reelle ? [o/N] : "
  read -r CONF_S
  if [ "$CONF_S" != "o" ] && [ "$CONF_S" != "O" ]
  then
    echo "[ANNULE] Aucune synchronisation effectuee."
    return $EX_OK
  fi

  bash "$TOOLS_DIR/ws-sync.bash" "${SYNC_ARGS[@]}"
}

# @description Action push : lance ws-push.bash sur tout ou un depot modifie.
# @arg $@ string Filtre ou options passes en CLI.
# @stdout Sortie de ws-push.bash.
# @exitcode 0 Toujours.
# @example FN_ACTION_PUSH "$@"
FN_ACTION_PUSH()
{
  PUSH_ARGS=("$@")

  if [ ${#PUSH_ARGS[@]} -eq 0 ] && [ -z "$CMD_DIRECTE" ]
  then
    TMP_L="$TMP_DIR_RAM/repos.list"
    echo "ALL|Tous les depots modifies du Workspace" > "$TMP_L"
    OLD_IFS="$IFS"
    IFS='
'
    for G_DIR in $(find "$WORKSPACE_ROOT" -mindepth 3 -maxdepth 3 \
      -type d -name ".git" | sort)
    do
      IFS="$OLD_IFS"
      R_DIR=$(dirname "$G_DIR")
      REL_R="${R_DIR#$WORKSPACE_ROOT/}"
      ST_R=$(git -C "$R_DIR" status --porcelain 2>/dev/null)
      if [ -n "$ST_R" ]
      then
        echo "$REL_R|Modifie localement" >> "$TMP_L"
      fi
      IFS='
'
    done
    IFS="$OLD_IFS"

    if ! FN_CHOISIR_ITEM "Depot a controler et pousser" "$TMP_L" 0
    then
      return $EX_OK
    fi
    if [ "$DERNIER_CHOIX" != "ALL" ]
    then
      PUSH_ARGS=("$DERNIER_CHOIX")
    fi
  fi

  bash "$TOOLS_DIR/ws-push.bash" "${PUSH_ARGS[@]}"
}

# @description Action Niveau 1 : lance sync-target (diff, push ou pull).
# @arg $1 string Sous-commande sync-target : diff, push ou pull.
# @arg $@ string Cible et options optionnelles passees en CLI.
# @stdout Sortie de sync-target.bash.
# @exitcode 0 Toujours.
# @example FN_ACTION_SYNC_TARGET "diff" "$@"
FN_ACTION_SYNC_TARGET()
{
  SOUS_CMD="$1"
  shift
  ST_ARGS=("$@")

  if [ ${#ST_ARGS[@]} -eq 0 ]
  then
    TMP_L="$TMP_DIR_RAM/deploy.list"
    if [ "$SOUS_CMD" = "diff" ] || [ "$SOUS_CMD" = "pull" ]
    then
      FN_LISTER_CIBLES_DEPLOY "$TMP_L" 1
    else
      FN_LISTER_CIBLES_DEPLOY "$TMP_L" 0
    fi
    if ! FN_CHOISIR_ITEM "Cible sync-target $SOUS_CMD" "$TMP_L" 0
    then
      return $EX_OK
    fi
    CIBLE_T="$DERNIER_CHOIX"

    if [ "$SOUS_CMD" = "pull" ]
    then
      TMP_OPT="$TMP_DIR_RAM/pull_opt.list"
      echo "MISSING_DRY|Simulation --only-missing --dry-run (recommande)" > "$TMP_OPT"
      echo "MISSING|Rapatrier uniquement les fichiers absents (--only-missing)" >> "$TMP_OPT"
      if [ "$CIBLE_T" != "ALL" ]
      then
        echo "FULL_DRY|Simulation pull complet (--dry-run)" >> "$TMP_OPT"
        echo "FULL|Pull complet avec ecrasement local (hors vault)" >> "$TMP_OPT"
      fi
      if ! FN_CHOISIR_ITEM "Mode de rapatriement ($CIBLE_T)" "$TMP_OPT" 0
      then
        return $EX_OK
      fi
      if [ "$CIBLE_T" != "ALL" ]
      then
        ST_ARGS=("$CIBLE_T")
      fi
      if [ "$DERNIER_CHOIX" = "MISSING_DRY" ]
      then
        ST_ARGS+=(--only-missing --dry-run)
      elif [ "$DERNIER_CHOIX" = "MISSING" ]
      then
        ST_ARGS+=(--only-missing)
      elif [ "$DERNIER_CHOIX" = "FULL_DRY" ]
      then
        ST_ARGS+=(--dry-run)
      fi
    elif [ "$CIBLE_T" != "ALL" ]
    then
      ST_ARGS=("$CIBLE_T")
    fi
  fi

  if [ "$SOUS_CMD" = "push" ]
  then
    if FN_HAS_ARG "--dry-run" "${ST_ARGS[@]}"
    then
      bash "$TOOLS_DIR/sync-target.bash" push "${ST_ARGS[@]}"
      return $EX_OK
    fi

    echo "[CONTROLE DIFF] sync-target diff ${ST_ARGS[*]}"
    bash "$TOOLS_DIR/sync-target.bash" diff "${ST_ARGS[@]}"
    printf "Confirmer le deploiement reel (%s) ? [o/N] : " "${ST_ARGS[*]}"
    read -r CONF_D
    if [ "$CONF_D" != "o" ] && [ "$CONF_D" != "O" ]
    then
      echo "[ANNULE] Aucun fichier envoye."
      return $EX_OK
    fi
    bash "$TOOLS_DIR/sync-target.bash" push "${ST_ARGS[@]}"
    return $EX_OK
  fi

  bash "$TOOLS_DIR/sync-target.bash" "$SOUS_CMD" "${ST_ARGS[@]}"
}

# @description Action drift : lance drift-check.bash avec selecteur d'options.
# @arg $@ string Machine ou options passees en CLI.
# @stdout Sortie de drift-check.bash.
# @exitcode 0 Toujours.
# @example FN_ACTION_DRIFT "$@"
FN_ACTION_DRIFT()
{
  DR_ARGS=("$@")

  if [ ${#DR_ARGS[@]} -eq 0 ] && [ -z "$CMD_DIRECTE" ]
  then
    TMP_L="$TMP_DIR_RAM/drift.list"
    FN_LISTER_MACHINES_INV "$TMP_L" 1
    if ! FN_CHOISIR_ITEM "Perimetre drift-check" "$TMP_L" 0
    then
      return $EX_OK
    fi
    CIBLE_DR="$DERNIER_CHOIX"

    if [ "$CIBLE_DR" = "SNAPSHOTS" ]
    then
      bash "$TOOLS_DIR/drift-check.bash" --only-snapshots --dry-run
      return $EX_OK
    fi

    TMP_DO="$TMP_DIR_RAM/drift_opt.list"
    echo "EXEC|Audit complet + mise a jour drift-report.md" > "$TMP_DO"
    echo "DRY|Simulation --dry-run (sans ecrire drift-report.md)" >> "$TMP_DO"
    if ! FN_CHOISIR_ITEM "Mode d'execution drift-check" "$TMP_DO" 0
    then
      return $EX_OK
    fi

    if [ "$CIBLE_DR" != "ALL" ]
    then
      DR_ARGS=("$CIBLE_DR")
    fi
    if [ "$DERNIER_CHOIX" = "DRY" ]
    then
      DR_ARGS+=(--dry-run)
    fi
  fi

  bash "$TOOLS_DIR/drift-check.bash" "${DR_ARGS[@]}"

  if [ -f "$DRIFT_REPORT" ] && ! FN_HAS_ARG "--dry-run" "${DR_ARGS[@]}"
  then
    printf "Afficher le rapport %s ? [o/N] : " "$(basename "$DRIFT_REPORT")"
    read -r AFF_R
    if [ "$AFF_R" = "o" ] || [ "$AFF_R" = "O" ]
    then
      cat "$DRIFT_REPORT"
    fi
  fi
}

# @description Action new : assistant guide de creation projet (proj-new.bash).
# @arg Aucun.
# @stdout Sortie de proj-new.bash.
# @exitcode 0 Toujours.
# @example FN_ACTION_NEW
FN_ACTION_NEW()
{
  TMP_O="$TMP_DIR_RAM/new_orgs.list"
  : > "$TMP_O"
  for ORG_I in $ORGS_DISPO
  do
    echo "$ORG_I|Organisation Forge $ORG_I" >> "$TMP_O"
  done
  if ! FN_CHOISIR_ITEM "1/5 Organisation Forge" "$TMP_O" 0
  then
    return $EX_OK
  fi
  N_ORG="$DERNIER_CHOIX"

  printf "2/5 Nom du projet (kebab-case ASCII) : "
  read -r N_NOM
  if [ -z "$N_NOM" ]
  then
    echo "[ANNULE] Nom vide."
    return $EX_OK
  fi

  TMP_M="$TMP_DIR_RAM/new_mach.list"
  FN_LISTER_MACHINES_INV "$TMP_M" 0
  if ! FN_CHOISIR_ITEM "3/5 Machine cible (inventory.csv)" "$TMP_M" 0
  then
    return $EX_OK
  fi
  N_MACH="$DERNIER_CHOIX"

  TMP_V="$TMP_DIR_RAM/new_vis.list"
  echo "--private|Projet prive (Forge uniquement)" > "$TMP_V"
  echo "--public|Projet public (Pipeline A GitLab/GitHub/Drive)" >> "$TMP_V"
  if ! FN_CHOISIR_ITEM "4/5 Visibilite du projet" "$TMP_V" 0
  then
    return $EX_OK
  fi
  N_VIS="$DERNIER_CHOIX"

  printf "5/5 Description courte : "
  read -r N_DESC

  echo ""
  echo "[SIMULATION] proj-new $N_ORG $N_NOM --machine $N_MACH $N_VIS"
  if [ -n "$N_DESC" ]
  then
    bash "$TOOLS_DIR/proj-new.bash" "$N_ORG" "$N_NOM" \
      --machine "$N_MACH" "$N_VIS" --desc "$N_DESC" --dry-run
  else
    bash "$TOOLS_DIR/proj-new.bash" "$N_ORG" "$N_NOM" \
      --machine "$N_MACH" "$N_VIS" --dry-run
  fi

  printf "Confirmer la creation reelle ? [o/N] : "
  read -r CONF_N
  if [ "$CONF_N" != "o" ] && [ "$CONF_N" != "O" ]
  then
    echo "[ANNULE] Creation annulee."
    return $EX_OK
  fi

  if [ -n "$N_DESC" ]
  then
    bash "$TOOLS_DIR/proj-new.bash" \
      "$N_ORG" "$N_NOM" --machine "$N_MACH" "$N_VIS" --desc "$N_DESC"
  else
    bash "$TOOLS_DIR/proj-new.bash" \
      "$N_ORG" "$N_NOM" --machine "$N_MACH" "$N_VIS"
  fi
}

# @description Cree un nouveau coffre chiffre ansible-vault (infra ou admin).
# @arg Aucun.
# @stdout Sortie ansible-vault create.
# @exitcode 0 Toujours.
# @example FN_CREER_VAULT
FN_CREER_VAULT()
{
  TMP_VK="$TMP_DIR_RAM/vault_key.list"
  echo "infra|Cle INFRA (secrets prod, host_vars, snapshots)" > "$TMP_VK"
  echo "admin|Cle ADMIN (jetons API Forge uniquement, jamais sur controleur)" >> "$TMP_VK"

  if ! FN_CHOISIR_ITEM "Cle de chiffrement du nouveau coffre" "$TMP_VK" 0
  then
    return $EX_OK
  fi
  TYPE_CLE="$DERNIER_CHOIX"

  echo "Chemin relatif dans core/infra-ops/"
  echo "  Exemples : inventory/host_vars/srv-01/vault.yml"
  echo "             configs/srv-01/app/secrets.vault.env"
  printf "Chemin relatif : "
  read -r REL_NEW

  if [ -z "$REL_NEW" ]
  then
    echo "[ANNULE] Chemin vide."
    return $EX_OK
  fi

  case "$REL_NEW" in
    /*|*..*)
      echo "[ERREUR] Chemin relatif strict attendu (sans / initial ni ..)." >&2
      return $EX_OK
      ;;
  esac

  CIBLE_NEW="$INFRA_OPS_DIR/$REL_NEW"
  if [ -e "$CIBLE_NEW" ]
  then
    echo "[ERREUR] Le fichier existe deja : $REL_NEW" >&2
    return $EX_OK
  fi

  mkdir -p "$(dirname "$CIBLE_NEW")"
  OPS_VAULT_KEY="$TYPE_CLE" EDITOR="$EDITEUR_ACTIF" ansible-vault create \
    --vault-password-file "$VAULT_CLIENT" "$CIBLE_NEW"
}

# @description Action vault : create (NEW_VAULT), view, edit ou rekey.
# @arg Aucun.
# @stdout Sortie ansible-vault.
# @exitcode 0 Toujours.
# @example FN_ACTION_VAULT
FN_ACTION_VAULT()
{
  TMP_VF="$TMP_DIR_RAM/vaults.list"
  echo "NEW_VAULT|[CREER] Nouveau fichier chiffre ansible-vault (infra ou admin)" > "$TMP_VF"

  for FIC_V in $(find "$INFRA_OPS_DIR" -path '*/.git' -prune -o \
    -type f \( -name '*.vault.*' -o -name 'vault.yml' \) -print | sort)
  do
    REL_V="${FIC_V#$INFRA_OPS_DIR/}"
    if [ "$(basename "$FIC_V")" = "forgejo-api.vault.env" ]
    then
      echo "$REL_V|[cle ADMIN] Jeton API Forge" >> "$TMP_VF"
    else
      echo "$REL_V|[cle INFRA] Secret ou snapshot exploitation" >> "$TMP_VF"
    fi
  done

  if ! FN_CHOISIR_ITEM "Fichier ansible-vault" "$TMP_VF" 0
  then
    return $EX_OK
  fi

  if [ "$DERNIER_CHOIX" = "NEW_VAULT" ]
  then
    FN_CREER_VAULT
    return $EX_OK
  fi

  SEL_REL="$DERNIER_CHOIX"
  SEL_V="$INFRA_OPS_DIR/$SEL_REL"

  if [ "$(basename "$SEL_V")" = "forgejo-api.vault.env" ]
  then
    TYPE_CLE="admin"
  else
    TYPE_CLE="infra"
  fi

  TMP_VA="$TMP_DIR_RAM/vault_act.list"
  echo "view|Afficher le contenu en lecture seule" > "$TMP_VA"
  echo "edit|Modifier le fichier dans l'editeur ($EDITEUR_ACTIF)" >> "$TMP_VA"
  echo "rekey|Changer le mot de passe de ce fichier" >> "$TMP_VA"

  if ! FN_CHOISIR_ITEM "Operation sur $SEL_REL" "$TMP_VA" 0
  then
    return $EX_OK
  fi
  ACT_V="$DERNIER_CHOIX"

  if [ "$ACT_V" = "view" ]
  then
    OPS_VAULT_KEY="$TYPE_CLE" ansible-vault view \
      --vault-password-file "$VAULT_CLIENT" "$SEL_V"
  elif [ "$ACT_V" = "edit" ]
  then
    OPS_VAULT_KEY="$TYPE_CLE" EDITOR="$EDITEUR_ACTIF" ansible-vault edit \
      --vault-password-file "$VAULT_CLIENT" "$SEL_V"
  elif [ "$ACT_V" = "rekey" ]
  then
    OPS_VAULT_KEY="$TYPE_CLE" ansible-vault rekey \
      --vault-password-file "$VAULT_CLIENT" "$SEL_V"
  fi
}

# @description Affiche la mini-doc integree ou un guide de 00_SYSTEM/guides/.
# @arg Aucun.
# @stdout Aide-memoire ou contenu du guide choisi.
# @exitcode 0 Toujours.
# @example FN_ACTION_DOC
FN_ACTION_DOC()
{
  TMP_D="$TMP_DIR_RAM/docs.list"
  echo "CHEATSHEET|Aide-memoire rapide des commandes et cles Vault" > "$TMP_D"

  if [ -d "$GUIDES_DIR" ]
  then
    for FIC_G in $(find "$GUIDES_DIR" -maxdepth 1 -type f -name '*.md' | sort)
    do
      NOM_G=$(basename "$FIC_G")
      echo "$NOM_G|Guide quotidien ($NOM_G)" >> "$TMP_D"
    done
  fi

  if ! FN_CHOISIR_ITEM "Mini-doc et guides" "$TMP_D" 0
  then
    return $EX_OK
  fi

  if [ "$DERNIER_CHOIX" = "CHEATSHEET" ]
  then
    echo ""
    echo "=== AIDE-MEMOIRE COCKPIT OPS (v$VERSION_SCRIPT) ==="
    echo "  ops sync   : previsualise (--dry-run) puis synchro Forge -> Workspace"
    echo "  ops push   : ssot-gen + controle anti-fuite + commit/push Forge"
    echo "  ops diff   : compare sha256/droits entre Workspace et cibles Niveau 1"
    echo "  ops deploy : lance diff puis deploie en Niveau 1 (cle infra)"
    echo "  ops pull   : rapatrie depuis une cible (--only-missing disponible)"
    echo "  ops drift  : audit 3 couches -> drift-report.md (cle infra)"
    echo "  ops ssot   : regenere Mermaid + blocs AUTO (100% local)"
    echo "  ops new    : cree un nouveau projet en cascade (cle admin)"
    echo "  ops vault  : create (NEW_VAULT) / view / edit / rekey"
    echo ""
    echo "=== MODELE 2 CLES VAULT ==="
    echo "  infra : targets.vault.csv, secrets prod, host_vars, snapshots"
    echo "  admin : forgejo-api.vault.env uniquement (poste admin)"
    echo "  Auto  : monter Cryptomator (Encrypted Vault) avant 'ops'."
    return $EX_OK
  fi

  FIC_OUV="$GUIDES_DIR/$DERNIER_CHOIX"
  if command -v less >/dev/null 2>&1
  then
    less "$FIC_OUV"
  else
    cat "$FIC_OUV"
  fi
}

# @description Boucle interactive principale du cockpit ops.
# @arg Aucun.
# @stdout Menu principal et resultat des actions.
# @exitcode 0 Toujours.
# @example FN_BOUCLE_COCKPIT
FN_BOUCLE_COCKPIT()
{
  TMP_MENU="$TMP_DIR_RAM/main.menu"
  echo "sync|Synchroniser Forge -> Workspace (ws-sync + preview)" > "$TMP_MENU"
  echo "push|Controler, committer et pousser le Workspace (ws-push)" >> "$TMP_MENU"
  echo "diff|Comparer les fichiers deployes Niveau 1 (sync-target diff)" >> "$TMP_MENU"
  echo "deploy|Deployer un projet ou une machine (diff + sync-target push)" >> "$TMP_MENU"
  echo "pull|Rapatrier une config (--only-missing ou complet)" >> "$TMP_MENU"
  echo "drift|Audit de derive 3 couches (drift-check)" >> "$TMP_MENU"
  echo "ssot|Regenerer Mermaid et tables AUTO (ssot-gen)" >> "$TMP_MENU"
  echo "new|Assistant de creation projet en cascade (proj-new)" >> "$TMP_MENU"
  echo "vault|Creer, consulter, editer ou rekey un coffre ansible-vault" >> "$TMP_MENU"
  echo "doc|Mini-doc integree et guides quotidiens" >> "$TMP_MENU"
  echo "quit|Quitter le cockpit ops" >> "$TMP_MENU"

  for TOUR in $(seq 1 999)
  do
    if ! FN_CHOISIR_ITEM "Cockpit Smart CMDB (ops v$VERSION_SCRIPT)" "$TMP_MENU" 1
    then
      break
    fi

    if [ "$DERNIER_CHOIX" = "quit" ]
    then
      break
    fi

    echo ""
    FN_EXECUTER_COMMANDE "$DERNIER_CHOIX"
    echo ""
    printf "Appuyer sur Entree pour revenir au cockpit..."
    read -r PAUSE_TMP
  done
}

# @description Route une commande vers la fonction metier correspondante.
# @arg $1 string Nom de la commande (sync, push, diff, deploy, etc.).
# @arg $@ string Arguments supplementaires transmis a l'action.
# @stdout Sortie de la commande executee.
# @exitcode 0 Si la commande est connue.
# @exitcode 64 Si la commande est inconnue.
# @example FN_EXECUTER_COMMANDE "pull" "app-web" "--only-missing"
FN_EXECUTER_COMMANDE()
{
  CMD_ACT="$1"
  shift

  if [ "$CMD_ACT" = "sync" ]
  then
    FN_ACTION_SYNC "$@"
  elif [ "$CMD_ACT" = "push" ]
  then
    FN_ACTION_PUSH "$@"
  elif [ "$CMD_ACT" = "diff" ]
  then
    FN_ACTION_SYNC_TARGET "diff" "$@"
  elif [ "$CMD_ACT" = "deploy" ]
  then
    FN_ACTION_SYNC_TARGET "push" "$@"
  elif [ "$CMD_ACT" = "pull" ]
  then
    FN_ACTION_SYNC_TARGET "pull" "$@"
  elif [ "$CMD_ACT" = "drift" ]
  then
    FN_ACTION_DRIFT "$@"
  elif [ "$CMD_ACT" = "ssot" ]
  then
    bash "$SSOT_SCRIPT" "$@"
  elif [ "$CMD_ACT" = "new" ]
  then
    FN_ACTION_NEW
  elif [ "$CMD_ACT" = "vault" ]
  then
    FN_ACTION_VAULT
  elif [ "$CMD_ACT" = "doc" ]
  then
    FN_ACTION_DOC
  else
    FN_ANOMALIE $EX_USAGE "Commande inconnue : $CMD_ACT (voir ops --help)"
  fi
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

trap FN_NETTOYER EXIT INT TERM

for ARG in "$@"
do
  if [ "$MODE_PREVIEW" -eq 1 ] && [ -z "$PREVIEW_ID" ]
  then
    PREVIEW_ID="$ARG"
    continue
  fi
  if [ "$ARG" = "--no-fzf" ]
  then
    FORCE_NO_FZF=1
    continue
  fi
  if [ -z "$CMD_DIRECTE" ]
  then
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
    if [ "$ARG" = "--preview" ]
    then
      MODE_PREVIEW=1
      continue
    fi
    CMD_DIRECTE="$ARG"
    continue
  fi
  ARGS_EXTRA+=("$ARG")
done

if [ ! -f "$FICHIER_CONF" ]
then
  FN_ANOMALIE $EX_CONFIG "Configuration introuvable : $FICHIER_CONF"
fi

if [ "$MODE_PREVIEW" -eq 1 ]
then
  FN_AFFICHER_PREVIEW "$PREVIEW_ID"
  exit $EX_OK
fi

FN_VERIFIER_DEPS "$LISTE_DEPS"

if [ -n "$EDITOR" ]
then
  EDITEUR_ACTIF="$EDITOR"
fi

if [ "$FORCE_NO_FZF" -eq 0 ] && command -v fzf >/dev/null 2>&1
then
  USE_FZF=1
fi

umask 077
TMP_DIR_RAM=$(mktemp -d "$DIR_RAM/ops.XXXXXX")
chmod 700 "$TMP_DIR_RAM"

if [ -n "$CMD_DIRECTE" ]
then
  FN_EXECUTER_COMMANDE "$CMD_DIRECTE" "${ARGS_EXTRA[@]}"
else
  FN_BOUCLE_COCKPIT
fi

exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
