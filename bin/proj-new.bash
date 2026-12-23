#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : proj-new.bash
# Description  : Initialise un nouveau projet IT en cascade (Forgejo et CMDB).
# Usage        : proj-new.bash <org> <nom> --machine <cible> [--public|--private]
#                [--desc "texte"] [--dry-run] [-h] [-v]
# Dependances  : bash, readlink, dirname, awk, grep, cp, rm, mkdir, mktemp,
#                chmod, date, curl, jq, git, ansible-vault, ssh
#
################################################################################

# ------------------------------------ #
#    DEBUT      proj-new               #
# ------------------------------------ #

# Dependances #

SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/proj-new.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="proj-new"
VERSION_SCRIPT="1.0.0"
LISTE_DEPS="readlink dirname awk grep cp rm mkdir mktemp chmod date curl jq"
LISTE_DEPS="$LISTE_DEPS git ansible-vault ssh"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_DATAERR=65
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_CANTCREAT=73
EX_IOERR=74
EX_CONFIG=78

ORG_NOM=""
PROJET_NOM=""
MACHINE_CIBLE=""
EST_PUBLIC="false"
DESC_PROJET=""
MODE_DRY_RUN=0
ATTEND_VAL=""

TMP_DIR_RAM=""
TMP_VAULT_PASS=""
TMP_ENV=""
SSH_CTL=""
API_BASE=""
FORGEJO_API_TOKEN=""

DATE_JOUR=""
REPO_DIR=""
INFRA_CONF_DIR=""
FIC_PROJET_MD=""
FIC_MACHINE_MD=""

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
  echo "Usage : $NOM_SCRIPT <org> <nom> --machine <cible> [options]"
  echo "  org              Organisation Forgejo cible (ex: linux, web)."
  echo "  nom              Nom du projet en kebab-case ASCII."
  echo "  --machine cible  short_name present dans inventory.csv."
  echo "  --public         Active le miroir public et copie Pipeline A."
  echo "  --private        Projet prive sans miroir public (defaut)."
  echo "  --desc \"texte\"   Description courte pour Forgejo et la fiche."
  echo "  --dry-run        Simule sans creer ni modifier aucun fichier."
  echo "  -h, --help       Affiche cette aide."
  echo "  -v, --version    Affiche la version."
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

# @description Ferme le tunnel SSH ephemere et purge les fichiers RAM.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example trap FN_NETTOYER EXIT INT TERM
FN_NETTOYER()
{
  if [ -n "$SSH_CTL" ] && [ -S "$SSH_CTL" ]
  then
    ssh -S "$SSH_CTL" -O exit dummy >/dev/null 2>&1
  fi

  if [ -n "$TMP_DIR_RAM" ] && [ -d "$TMP_DIR_RAM" ]
  then
    rm -rf "$TMP_DIR_RAM"
  fi
}

# @description Valide le format kebab-case, l'inventaire et les chemins locaux.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Si tous les controles passent.
# @exitcode 65 Si un format ou une machine est invalide.
# @exitcode 73 Si le dossier projet existe deja.
# @example FN_VALIDER_PREREQUIS
FN_VALIDER_PREREQUIS()
{
  if ! echo "$ORG_NOM" | grep -Eq '^[a-z0-9]+(-[a-z0-9]+)*$'
  then
    FN_ANOMALIE $EX_DATAERR "Organisation invalide (kebab-case) : $ORG_NOM"
  fi

  if ! echo "$PROJET_NOM" | grep -Eq '^[a-z0-9]+(-[a-z0-9]+)*$'
  then
    FN_ANOMALIE $EX_DATAERR "Nom projet invalide (kebab-case) : $PROJET_NOM"
  fi

  if [ ! -f "$CSV_INVENTORY" ] || [ ! -f "$CSV_DEPLOY" ]
  then
    FN_ANOMALIE $EX_NOINPUT "inventory.csv ou deploy-map.csv introuvable."
  fi

  EXIST_MACH=$(awk -F';' -v CIBLE="$MACHINE_CIBLE" \
    'NR > 1 && $1 == CIBLE { print "OK"; exit }' "$CSV_INVENTORY")

  if [ "$EXIST_MACH" != "OK" ]
  then
    FN_ANOMALIE $EX_DATAERR "Machine absente de inventory.csv : $MACHINE_CIBLE"
  fi

  if [ -d "$REPO_DIR" ]
  then
    FN_ANOMALIE $EX_CANTCREAT "Le dossier projet existe deja : $REPO_DIR"
  fi

  if [ -f "$FIC_PROJET_MD" ]
  then
    FN_ANOMALIE $EX_CANTCREAT "La fiche projet existe deja : $FIC_PROJET_MD"
  fi
}

# @description Dechiffre forgejo-api.vault.env uniquement en RAM (/dev/shm).
# @arg Aucun.
# @stdout Invite de mot de passe sur stderr.
# @exitcode 0 Si le jeton est charge.
# @exitcode 65 Si le dechiffrement echoue.
# @example FN_CHARGER_API_TOKEN
FN_CHARGER_API_TOKEN()
{
  if [ ! -x "$VAULT_CLIENT" ]
  then
    FN_ANOMALIE $EX_NOINPUT "Client vault non executable : $VAULT_CLIENT"
  fi

  CONTENU_ENV=$(OPS_VAULT_KEY="admin" ansible-vault view \
    --vault-password-file "$VAULT_CLIENT" "$VAULT_API" 2>/dev/null)

  if [ $? -ne 0 ] || [ -z "$CONTENU_ENV" ]
  then
    FN_ANOMALIE $EX_DATAERR "Echec dechiffrement : $VAULT_API"
  fi

  FORGEJO_API_TOKEN=$(echo "$CONTENU_ENV" \
    | awk -F'=' '/^FORGEJO_API_TOKEN=/ {
        sub(/^FORGEJO_API_TOKEN=/, "", $0)
        gsub(/^"|"$/, "", $0)
        print $0
        exit
      }')
  CONTENU_ENV=""

  if [ -z "$FORGEJO_API_TOKEN" ]
  then
    FN_ANOMALIE $EX_DATAERR "FORGEJO_API_TOKEN absent dans $VAULT_API"
  fi
}

# @description Initialise l'endpoint API Forgejo (HTTPS direct ou tunnel SSH).
# @arg Aucun.
# @stdout Statut de connexion Forgejo.
# @exitcode 0 Si l'API repond.
# @exitcode 69 Si l'API est inaccessible.
# @example FN_PREPARER_API
FN_PREPARER_API()
{
  if [ "$USE_SSH_TUNNEL" = "true" ]
  then
    SSH_CTL="$TMP_DIR_RAM/fj_tunnel.sock"
    if ! ssh -fN -M -S "$SSH_CTL" \
      -L "127.0.0.1:$TUNNEL_LOCAL_PORT:127.0.0.1:6000" \
      "$YNH_SSH_ALIAS"
    then
      FN_ANOMALIE $EX_UNAVAILABLE "Echec tunnel SSH vers $YNH_SSH_ALIAS"
    fi
    API_BASE="http://127.0.0.1:$TUNNEL_LOCAL_PORT/api/v1"
  else
    API_BASE="$FORGEJO_API_URL"
  fi

  REP_VER=$(curl -sS -H "Authorization: token $FORGEJO_API_TOKEN" \
    "$API_BASE/version" 2>/dev/null)

  if ! echo "$REP_VER" | jq -e '.version' >/dev/null 2>&1
  then
    FN_ANOMALIE $EX_UNAVAILABLE "API Forgejo inaccessible : $API_BASE"
  fi
}

# @description Cree le depot vide dans l'organisation Forgejo via API.
# @arg Aucun.
# @stdout Statut de creation Forgejo.
# @exitcode 0 Si le depot est cree.
# @exitcode 73 Si le depot existe deja ou si l'organisation est introuvable.
# @exitcode 74 Si l'appel API echoue.
# @example FN_CREER_DEPOT_FORGEJO
FN_CREER_DEPOT_FORGEJO()
{
  if [ $MODE_DRY_RUN -eq 1 ]
  then
    echo "[DRY-RUN] 1. Creation Forgejo : $ORG_NOM/$PROJET_NOM"
    return $EX_OK
  fi

  CODE_ORG=$(curl -sS -o /dev/null -w '%{http_code}' \
    -H "Authorization: token $FORGEJO_API_TOKEN" \
    "$API_BASE/orgs/$ORG_NOM")

  if [ "$CODE_ORG" != "200" ]
  then
    FN_ANOMALIE $EX_NOINPUT "Organisation Forgejo introuvable : $ORG_NOM"
  fi

  CODE_EX=$(curl -sS -o /dev/null -w '%{http_code}' \
    -H "Authorization: token $FORGEJO_API_TOKEN" \
    "$API_BASE/repos/$ORG_NOM/$PROJET_NOM")

  if [ "$CODE_EX" = "200" ]
  then
    FN_ANOMALIE $EX_CANTCREAT "Depot deja present sur Forgejo : $ORG_NOM/$PROJET_NOM"
  fi

  PAYLOAD=$(jq -n --arg n "$PROJET_NOM" --arg d "$DESC_PROJET" \
    '{name: $n, description: $d, private: true, auto_init: false, default_branch: "main"}')

  CODE_CR=$(curl -sS -o /dev/null -w '%{http_code}' -X POST \
    -H "Authorization: token $FORGEJO_API_TOKEN" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD" "$API_BASE/orgs/$ORG_NOM/repos")

  if [ "$CODE_CR" != "201" ]
  then
    FN_ANOMALIE $EX_IOERR "Echec creation Forgejo (HTTP $CODE_CR)."
  fi

  echo "[OK] 1. Depot Forgejo cree : $ORG_NOM/$PROJET_NOM"
}

# @description Clone le depot et genere le squelette standard du projet.
# @arg Aucun.
# @stdout Statut de creation du squelette local.
# @exitcode 0 Si le squelette est cree.
# @exitcode 74 Si le clonage echoue.
# @example FN_INIT_SQUELETTE_LOCAL
FN_INIT_SQUELETTE_LOCAL()
{
  if [ $MODE_DRY_RUN -eq 1 ]
  then
    echo "[DRY-RUN] 2. Clone et squelette local : $REPO_DIR (public=$EST_PUBLIC)"
    return $EX_OK
  fi

  mkdir -p "$WORKSPACE_ROOT/$ORG_NOM"
  if ! git clone "$FORGEJO_SSH_BASE/$ORG_NOM/$PROJET_NOM.git" "$REPO_DIR"
  then
    FN_ANOMALIE $EX_IOERR "Echec clonage : $ORG_NOM/$PROJET_NOM"
  fi

  git -C "$REPO_DIR" config core.filemode false
  git -C "$REPO_DIR" symbolic-ref HEAD refs/heads/main
  mkdir -p "$REPO_DIR/src"

  # Fichier .gitattributes (fin de ligne LF sur NTFS)
  echo "* text=auto eol=lf" > "$REPO_DIR/.gitattributes"

  # Fichier .gitignore Zero-Trust
  FIC_GI="$REPO_DIR/.gitignore"
  echo "# Configurations reelles et secrets (resides dans core/infra-ops)" \
    > "$FIC_GI"
  echo "src/*.conf" >> "$FIC_GI"
  echo "!src/*.conf.example" >> "$FIC_GI"
  echo "src/secrets.env" >> "$FIC_GI"
  echo "*.vault.*" >> "$FIC_GI"
  echo "*.secret" >> "$FIC_GI"
  echo "*.key" >> "$FIC_GI"
  echo ".env" >> "$FIC_GI"
  echo "*.swp" >> "$FIC_GI"
  echo ".DS_Store" >> "$FIC_GI"
  echo "Thumbs.db" >> "$FIC_GI"

  # Modele de configuration generique conforme aux normes
  FIC_EX="$REPO_DIR/src/$PROJET_NOM.conf.example"
  echo "#" > "$FIC_EX"
  echo "# Auteur       : Julien Bierme" >> "$FIC_EX"
  echo "# Fichier      : $PROJET_NOM.conf.example" >> "$FIC_EX"
  echo "# Description  : Modele de configuration pour $PROJET_NOM." >> "$FIC_EX"
  echo "#" >> "$FIC_EX"
  echo "################################################################################" \
    >> "$FIC_EX"
  echo "" >> "$FIC_EX"
  echo "# ------------------------------------ #" >> "$FIC_EX"
  printf "#    DEBUT      %-22s #\n" "$PROJET_NOM.conf" >> "$FIC_EX"
  echo "# ------------------------------------ #" >> "$FIC_EX"
  echo "" >> "$FIC_EX"
  echo "# Parametres generiques a adapter dans votre environnement" >> "$FIC_EX"
  echo "CHEMIN_TRAVAIL=\"/var/lib/$PROJET_NOM\"" >> "$FIC_EX"
  echo "" >> "$FIC_EX"
  echo "# ---------------------------------------------------------------------------- #" \
    >> "$FIC_EX"
  echo "#                                    FIN                                       #" \
    >> "$FIC_EX"
  echo "# ---------------------------------------------------------------------------- #" \
    >> "$FIC_EX"

  # Squelette README.md public en 6 sections
  FIC_RD="$REPO_DIR/README.md"
  echo "# $PROJET_NOM" > "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "$DESC_PROJET" >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "## 1. Presentation et cas d'usage" >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "[A_COMPLETER: besoin resolu et perimetre fonctionnel]" >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "## 2. Architecture technique" >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "[A_COMPLETER: composants, isolation et choix techniques]" >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "## 3. Prerequis" >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "* [A_COMPLETER: paquets, versions et comptes systeme]" >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "## 4. Installation" >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "[A_COMPLETER: commandes d'installation]" >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "## 5. Configuration" >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "Copier \`src/$PROJET_NOM.conf.example\` en \`$PROJET_NOM.conf\`." \
    >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "## 6. Exploitation et verification" >> "$FIC_RD"
  echo "" >> "$FIC_RD"
  echo "[A_COMPLETER: commandes de test et consultation des journaux]" \
    >> "$FIC_RD"

  if [ "$EST_PUBLIC" = "true" ]
  then
    if [ -f "$PIPELINE_A_FILE" ]
    then
      mkdir -p "$REPO_DIR/.forgejo/workflows"
      cp "$PIPELINE_A_FILE" "$REPO_DIR/.forgejo/workflows/publish-public.yml"
      echo "   [OK] Pipeline A copie depuis $PIPELINE_A_FILE"
    else
      echo "   [AVERTISSEMENT] Modele Pipeline A absent : $PIPELINE_A_FILE"
    fi
  fi

  echo "[OK] 2. Squelette local initialise : $REPO_DIR"
}

# @description Enregistre la config prod et deploy-map.csv dans core/infra-ops.
# @arg Aucun.
# @stdout Statut de l'enregistrement infra-ops.
# @exitcode 0 Toujours.
# @example FN_ENREGISTRER_INFRA_OPS
FN_ENREGISTRER_INFRA_OPS()
{
  if [ $MODE_DRY_RUN -eq 1 ]
  then
    echo "[DRY-RUN] 3. Dossier prod : $INFRA_CONF_DIR"
    echo "[DRY-RUN]    Ajout 2 lignes (actif=false) dans $CSV_DEPLOY"
    return $EX_OK
  fi

  mkdir -p "$INFRA_CONF_DIR"
  cp "$REPO_DIR/src/$PROJET_NOM.conf.example" \
    "$INFRA_CONF_DIR/$PROJET_NOM.conf"

  LIGNE_REPO="$PROJET_NOM;$MACHINE_CIBLE;repo;"
  LIGNE_REPO="$LIGNE_REPO$ORG_NOM/$PROJET_NOM/src/$PROJET_NOM.bash;"
  LIGNE_REPO="$LIGNE_REPO/opt/scripts/$PROJET_NOM/$PROJET_NOM.bash;"
  LIGNE_REPO="${LIGNE_REPO}root:root;0750;none;false"

  LIGNE_CONF="$PROJET_NOM;$MACHINE_CIBLE;infra;"
  LIGNE_CONF="${LIGNE_CONF}configs/$MACHINE_CIBLE/$PROJET_NOM/$PROJET_NOM.conf;"
  LIGNE_CONF="$LIGNE_CONF/opt/scripts/$PROJET_NOM/$PROJET_NOM.conf;"
  LIGNE_CONF="${LIGNE_CONF}root:root;0640;none;false"

  echo "$LIGNE_REPO" >> "$CSV_DEPLOY"
  echo "$LIGNE_CONF" >> "$CSV_DEPLOY"

  echo "[OK] 3. Enregistre dans core/infra-ops (deploy-map.csv, actif=false)"
}

# @description Cree la note maitre projet et ajoute le lien sur la machine.
# @arg Aucun.
# @stdout Statut de la documentation smart-cmdb.
# @exitcode 0 Toujours.
# @example FN_INIT_DOCUMENTATION
FN_INIT_DOCUMENTATION()
{
  if [ $MODE_DRY_RUN -eq 1 ]
  then
    echo "[DRY-RUN] 4. Note maitre : $FIC_PROJET_MD"
    echo "[DRY-RUN]    Lien [[$PROJET_NOM]] dans $FIC_MACHINE_MD"
    return $EX_OK
  fi

  mkdir -p "$PROJETS_IT_DIR/$PROJET_NOM"

  echo "---" > "$FIC_PROJET_MD"
  echo "type: projet-it" >> "$FIC_PROJET_MD"
  echo "id: $PROJET_NOM" >> "$FIC_PROJET_MD"
  echo "status: actif" >> "$FIC_PROJET_MD"
  echo "visibility: gemini-it" >> "$FIC_PROJET_MD"
  echo "repo_forgejo: $ORG_NOM/$PROJET_NOM" >> "$FIC_PROJET_MD"
  echo "public_mirror: $EST_PUBLIC" >> "$FIC_PROJET_MD"
  echo "deploy_level: 1" >> "$FIC_PROJET_MD"
  echo "machines:" >> "$FIC_PROJET_MD"
  echo "  - \"[[$MACHINE_CIBLE]]\"" >> "$FIC_PROJET_MD"
  echo "created: $DATE_JOUR" >> "$FIC_PROJET_MD"
  echo "updated: $DATE_JOUR" >> "$FIC_PROJET_MD"
  echo "tags:" >> "$FIC_PROJET_MD"
  echo "  - projet/it" >> "$FIC_PROJET_MD"
  echo "---" >> "$FIC_PROJET_MD"
  echo "" >> "$FIC_PROJET_MD"
  echo "# Projet : $PROJET_NOM" >> "$FIC_PROJET_MD"
  echo "" >> "$FIC_PROJET_MD"
  echo "## 1. Vue d'ensemble et objectif" >> "$FIC_PROJET_MD"
  echo "$DESC_PROJET" >> "$FIC_PROJET_MD"
  echo "" >> "$FIC_PROJET_MD"
  echo "## 2. Problematique et cahier des charges" >> "$FIC_PROJET_MD"
  echo "* **Besoin resolu :** [A_COMPLETER]" >> "$FIC_PROJET_MD"
  echo "* **Contraintes techniques et Zero-Trust :** [A_COMPLETER]" \
    >> "$FIC_PROJET_MD"
  echo "* **Criteres de validation :** [A_COMPLETER]" >> "$FIC_PROJET_MD"
  echo "" >> "$FIC_PROJET_MD"
  echo "## 3. Architecture, flux et emplacements reels" >> "$FIC_PROJET_MD"
  echo "* **Machines et services impliques :** [[$MACHINE_CIBLE]]" \
    >> "$FIC_PROJET_MD"
  echo "* **Schema de flux :** Voir \`10_INFRA_DATA/generated/flux-par-projet.md\`" \
    >> "$FIC_PROJET_MD"
  echo "* **Emplacements reels des fichiers (auto-genere depuis \`deploy-map.csv\`) :**" \
    >> "$FIC_PROJET_MD"
  echo "<!-- AUTO:DEPLOY_MAP:START -->" >> "$FIC_PROJET_MD"
  echo "<!-- AUTO:DEPLOY_MAP:END -->" >> "$FIC_PROJET_MD"
  echo "" >> "$FIC_PROJET_MD"
  echo "## 4. Configuration complete" >> "$FIC_PROJET_MD"
  echo "* **Parametres \`.conf\` :** [A_COMPLETER]" >> "$FIC_PROJET_MD"
  echo "* **Variables sensibles (vault) :** Aucune pour l'instant" \
    >> "$FIC_PROJET_MD"
  echo "* **Dependances systeme :** [A_COMPLETER]" >> "$FIC_PROJET_MD"
  echo "" >> "$FIC_PROJET_MD"
  echo "## 5. Procedure d'installation et de deploiement" >> "$FIC_PROJET_MD"
  echo "* **Deploiement Niveau 1 :**" >> "$FIC_PROJET_MD"
  echo '```bash' >> "$FIC_PROJET_MD"
  echo "bash /workspace/core/infra-ops/tools/sync-target.bash push $PROJET_NOM" \
    >> "$FIC_PROJET_MD"
  echo '```' >> "$FIC_PROJET_MD"
  echo "" >> "$FIC_PROJET_MD"
  echo "## 6. Exploitation, maintenance et decisions" >> "$FIC_PROJET_MD"
  echo "* **Utilisation courante et controles :** [A_COMPLETER]" \
    >> "$FIC_PROJET_MD"
  echo "* **Sauvegarde et restauration :** [A_COMPLETER]" >> "$FIC_PROJET_MD"
  echo "* **Depannage connu :** Aucun" >> "$FIC_PROJET_MD"
  echo "* **Journal des decisions structurelles :**" >> "$FIC_PROJET_MD"
  echo "  * \`$DATE_JOUR\` : Initialisation du projet via \`proj-new.bash\`." \
    >> "$FIC_PROJET_MD"
  echo "* **Prochaines etapes (To-Do) :**" >> "$FIC_PROJET_MD"
  echo "  - [ ] Adapter les chemins et passer \`actif=true\` dans \`deploy-map.csv\`" \
    >> "$FIC_PROJET_MD"
  echo "  - [ ] Declarer les flux reseau dans \`10_INFRA_DATA/network-flows.csv\`" \
    >> "$FIC_PROJET_MD"
  echo "" >> "$FIC_PROJET_MD"
  echo "<!-- PRIVATE -->" >> "$FIC_PROJET_MD"
  echo "<!-- /PRIVATE -->" >> "$FIC_PROJET_MD"

  FN_LIER_MACHINE

  echo "[OK] 4. Documentation initialisee : $FIC_PROJET_MD"
}

# @description Insere le Wikilink du projet dans la fiche machine cible.
# @arg Aucun.
# @stdout Statut d'insertion du lien.
# @exitcode 0 Toujours.
# @example FN_LIER_MACHINE
FN_LIER_MACHINE()
{
  if [ ! -f "$FIC_MACHINE_MD" ]
  then
    echo "   [INFO] Fiche machine absente ($FIC_MACHINE_MD), lien a ajouter."
    return $EX_OK
  fi

  if grep -Fq "[[$PROJET_NOM]]" "$FIC_MACHINE_MD"
  then
    return $EX_OK
  fi

  TMP_MACH=$(mktemp)
  awk -v LIEN="  * [[$PROJET_NOM]]" '
    BEGIN { AJOUTE = 0; ATTEND_COMP = 0 }
    ATTEND_COMP == 1 {
      ATTEND_COMP = 0
      if ($0 ~ /^[[:space:]]*\*[[:space:]]*\[A_COMPLETER\]/) {
        print LIEN
        AJOUTE = 1
        next
      }
      print LIEN
      AJOUTE = 1
      print $0
      next
    }
    /Projets rattaches/ && AJOUTE == 0 {
      print $0
      ATTEND_COMP = 1
      next
    }
    { print $0 }
    END {
      if (ATTEND_COMP == 1 && AJOUTE == 0) {
        print LIEN
      }
    }
  ' "$FIC_MACHINE_MD" > "$TMP_MACH"

  if grep -Fq "[[$PROJET_NOM]]" "$TMP_MACH"
  then
    cp -f "$TMP_MACH" "$FIC_MACHINE_MD"
    echo "   [OK] Lien [[$PROJET_NOM]] insere dans $FIC_MACHINE_MD"
  else
    echo "   [INFO] Section Projets rattaches absente de $FIC_MACHINE_MD"
  fi
  rm -f "$TMP_MACH"
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

trap FN_NETTOYER EXIT INT TERM

for ARG in "$@"
do
  if [ -n "$ATTEND_VAL" ]
  then
    if [ "$ATTEND_VAL" = "machine" ]
    then
      MACHINE_CIBLE="$ARG"
    elif [ "$ATTEND_VAL" = "desc" ]
    then
      DESC_PROJET="$ARG"
    fi
    ATTEND_VAL=""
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
  if [ "$ARG" = "--public" ]
  then
    EST_PUBLIC="true"
    continue
  fi
  if [ "$ARG" = "--private" ]
  then
    EST_PUBLIC="false"
    continue
  fi
  if [ "$ARG" = "--machine" ]
  then
    ATTEND_VAL="machine"
    continue
  fi
  if [ "$ARG" = "--desc" ]
  then
    ATTEND_VAL="desc"
    continue
  fi
  if [ -z "$ORG_NOM" ]
  then
    ORG_NOM="$ARG"
    continue
  fi
  if [ -z "$PROJET_NOM" ]
  then
    PROJET_NOM="$ARG"
    continue
  fi
  FN_ANOMALIE $EX_USAGE "Argument en trop : $ARG"
done

if [ -n "$ATTEND_VAL" ] || [ -z "$ORG_NOM" ] || [ -z "$PROJET_NOM" ] \
  || [ -z "$MACHINE_CIBLE" ]
then
  FN_AIDE
  FN_ANOMALIE $EX_USAGE "Arguments requis : <org> <nom> --machine <cible>"
fi

FN_VERIFIER_DEPS "$LISTE_DEPS"

if [ ! -f "$FICHIER_CONF" ]
then
  FN_ANOMALIE $EX_CONFIG "Configuration introuvable : $FICHIER_CONF"
fi

if [ -z "$DESC_PROJET" ]
then
  DESC_PROJET="Projet IT $PROJET_NOM deploye sur $MACHINE_CIBLE."
fi

DATE_JOUR=$(date +"%Y-%m-%d")
REPO_DIR="$WORKSPACE_ROOT/$ORG_NOM/$PROJET_NOM"
INFRA_CONF_DIR="$INFRA_OPS_DIR/configs/$MACHINE_CIBLE/$PROJET_NOM"
FIC_PROJET_MD="$PROJETS_IT_DIR/$PROJET_NOM/$PROJET_NOM.md"
FIC_MACHINE_MD="$MACHINES_DIR/$MACHINE_CIBLE.md"

FN_VALIDER_PREREQUIS

if [ $MODE_DRY_RUN -eq 0 ]
then
  if [ ! -f "$VAULT_API" ]
  then
    FN_ANOMALIE $EX_NOINPUT "Coffre API introuvable : $VAULT_API"
  fi
  FN_CHARGER_API_TOKEN
  FN_PREPARER_API
fi

FN_CREER_DEPOT_FORGEJO
FN_INIT_SQUELETTE_LOCAL
FN_ENREGISTRER_INFRA_OPS
FN_INIT_DOCUMENTATION

if [ $MODE_DRY_RUN -eq 0 ] && [ -f "$SSOT_SCRIPT" ]
then
  bash "$SSOT_SCRIPT"
fi

echo "Termine : projet $ORG_NOM/$PROJET_NOM pret (pousser ensuite via ws-push)."
exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
