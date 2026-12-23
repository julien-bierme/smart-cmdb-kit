#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : ssot-gen.bash
# Description  : Genere les schemas Mermaid et tables AUTO depuis les CSV SSOT.
# Usage        : ssot-gen.bash [-h] [-v] [--dry-run]
# Dependances  : bash, readlink, dirname, basename, awk, sort, uniq, mktemp,
#                cmp, mv, rm, mkdir, grep
#
################################################################################

# ------------------------------------ #
#    DEBUT      ssot-gen               #
# ------------------------------------ #

# Dependances #

SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/ssot-gen.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="ssot-gen"
VERSION_SCRIPT="1.0.0"
MODE_DRY_RUN=0
LISTE_DEPS="readlink dirname basename awk sort uniq mktemp cmp mv rm mkdir grep"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_IOERR=74
EX_CONFIG=78

TMP_FILE=""
TMP_BLOCK=""
TMP_OUT=""
LISTE_SITES=""
LISTE_PROJETS=""
FICHIER_MD=""
ID_CIBLE=""
DIR_PROJET=""
NOM_PROJET=""
NB_MAJ=0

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
  echo "Usage : $NOM_SCRIPT [-h] [-v] [--dry-run]"
  echo "  -h, --help     Affiche cette aide."
  echo "  -v, --version  Affiche la version du script."
  echo "  --dry-run      Simule sans modifier aucun fichier."
}

# @description Affiche une erreur sur stderr et quitte le script.
# @arg $1 int Code de sortie sysexits.
# @arg $2 string Message d'erreur.
# @stdout Aucun.
# @exitcode $1 Code transmis.
# @example FN_ANOMALIE $EX_NOINPUT "CSV introuvable"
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

# @description Ecrit un fichier temporaire vers sa destination si modifie.
# @arg $1 string Chemin du fichier temporaire source.
# @arg $2 string Chemin du fichier de destination final.
# @stdout Statut de mise a jour ou d'absence de changement.
# @exitcode 0 Toujours.
# @example FN_APPLIQUER_FICHIER "$TMP_FILE" "$FICHIER_TOPO"
FN_APPLIQUER_FICHIER()
{
  if [ -f "$2" ] && cmp -s "$1" "$2"
  then
    rm -f "$1"
    return $EX_OK
  fi

  NB_MAJ=$((NB_MAJ + 1))

  if [ $MODE_DRY_RUN -eq 1 ]
  then
    echo "[DRY-RUN] Mise a jour prevue : $2"
    rm -f "$1"
    return $EX_OK
  fi

  mv "$1" "$2" || FN_ANOMALIE $EX_IOERR "Echec ecriture : $2"
  echo "[MAJ] $2"
}

# @description Genere un diagramme Mermaid lisible par site (empilement LR).
# @arg Aucun.
# @stdout Statut de generation de topo-sites.md.
# @exitcode 0 Si la generation reussit.
# @example FN_GENERER_TOPO
FN_GENERER_TOPO()
{
  TMP_FILE=$(mktemp)

  echo "---" > "$TMP_FILE"
  echo "type: generated-ssot" >> "$TMP_FILE"
  echo "id: topo-sites" >> "$TMP_FILE"
  echo "visibility: gemini-it" >> "$TMP_FILE"
  echo "---" >> "$TMP_FILE"
  echo "" >> "$TMP_FILE"
  echo "# Topologie globale par site (auto-genere)" >> "$TMP_FILE"
  echo "" >> "$TMP_FILE"
  echo "<!-- NE PAS EDITER : genere depuis 10_INFRA_DATA/inventory.csv -->" \
    >> "$TMP_FILE"

  LISTE_SITES=$(awk -F';' 'NR > 1 && $2 != "" { print $2 }' "$CSV_INVENTORY" \
    | sort -u)

  for SITE_ID in $LISTE_SITES
  do
    echo "" >> "$TMP_FILE"
    echo "## $SITE_ID" >> "$TMP_FILE"
    echo "" >> "$TMP_FILE"
    echo '```mermaid' >> "$TMP_FILE"
    echo "flowchart LR" >> "$TMP_FILE"
    echo "  classDef desactive fill:#eee,stroke:#888,stroke-dasharray: 5 5,color:#666" \
      >> "$TMP_FILE"
    echo "  classDef planifie fill:#eef6ff,stroke:#4a86e8,stroke-dasharray: 3 3" \
      >> "$TMP_FILE"

    awk -F';' -v SITE="$SITE_ID" '
      function FN_SAFE(S) {
        gsub(/[^a-zA-Z0-9_]/, "_", S)
        return S
      }
      NR > 1 && $2 == SITE {
        NAME = $1
        NID = FN_SAFE(NAME)
        TYPE = $3
        STAT = $11
        ROLE = $12
        gsub(/"/, "", ROLE)
        LBL = NAME "<br/>" ROLE

        if (TYPE == "firewall") {
          printf "  %s{{\"%s\"}}\n", NID, LBL
        } else if (TYPE == "pve") {
          printf "  %s[[\"%s\"]]\n", NID, LBL
        } else if (TYPE == "pbs") {
          printf "  %s[(\"%s\")]\n", NID, LBL
        } else if (TYPE == "sbc" || TYPE == "workstation") {
          printf "  %s([\"%s\"])\n", NID, LBL
        } else {
          printf "  %s[\"%s\"]\n", NID, LBL
        }

        if (STAT == "desactive") {
          printf "  class %s desactive\n", NID
        } else if (STAT == "planifie") {
          printf "  class %s planifie\n", NID
        }
      }
    ' "$CSV_INVENTORY" >> "$TMP_FILE"

    echo '```' >> "$TMP_FILE"
  done

  FN_APPLIQUER_FICHIER "$TMP_FILE" "$FICHIER_TOPO"
}

# @description Genere un schema Mermaid dedie par projet depuis network-flows.csv.
# @arg Aucun.
# @stdout Statut de generation de flux-par-projet.md.
# @exitcode 0 Si la generation reussit.
# @example FN_GENERER_FLUX
FN_GENERER_FLUX()
{
  TMP_FILE=$(mktemp)

  echo "---" > "$TMP_FILE"
  echo "type: generated-ssot" >> "$TMP_FILE"
  echo "id: flux-par-projet" >> "$TMP_FILE"
  echo "visibility: gemini-it" >> "$TMP_FILE"
  echo "---" >> "$TMP_FILE"
  echo "" >> "$TMP_FILE"
  echo "# Diagrammes de flux par projet (auto-genere)" >> "$TMP_FILE"
  echo "" >> "$TMP_FILE"
  echo "<!-- NE PAS EDITER : genere depuis 10_INFRA_DATA/network-flows.csv -->" \
    >> "$TMP_FILE"

  LISTE_PROJETS=$(awk -F';' 'NR > 1 && $2 != "" { print $2 }' "$CSV_FLOWS" \
    | sort -u)

  for PROJ_ID in $LISTE_PROJETS
  do
    echo "" >> "$TMP_FILE"
    echo "## $PROJ_ID" >> "$TMP_FILE"
    echo "" >> "$TMP_FILE"
    echo '```mermaid' >> "$TMP_FILE"
    echo "flowchart LR" >> "$TMP_FILE"

    awk -F';' -v PROJ="$PROJ_ID" '
      function FN_SAFE(S) {
        gsub(/[^a-zA-Z0-9_]/, "_", S)
        return S
      }
      NR > 1 && $2 == PROJ {
        FID = $1
        SRCS = $4
        DIR = $9
        PROTO = $10
        DSTS = $11
        DPORT = $15
        NET = $16
        STAT = $19

        LBL = FID " | " PROTO "/" DPORT " [" NET "]"
        gsub(/"/, "", LBL)

        # Fleche pleine si actif, pointillee si planifie ou desactive
        if (STAT == "actif") {
          ARROW = (DIR == "<->" || DIR == "\xe2\x86\x94") ? "<-->" : "-->"
        } else {
          ARROW = (DIR == "<->" || DIR == "\xe2\x86\x94") ? "<-.->" : "-.->"
        }

        NS = split(SRCS, ASRC, ",")
        ND = split(DSTS, ADST, ",")
        for (I = 1; I <= NS; I++) {
          SNAME = ASRC[I]
          gsub(/^ +| +$/, "", SNAME)
          SID = FN_SAFE(SNAME)
          for (J = 1; J <= ND; J++) {
            DNAME = ADST[J]
            gsub(/^ +| +$/, "", DNAME)
            DID = FN_SAFE(DNAME)
            printf "  %s[\"%s\"] %s|\"%s\"| %s[\"%s\"]\n",
              SID, SNAME, ARROW, LBL, DID, DNAME
          }
        }
      }
    ' "$CSV_FLOWS" >> "$TMP_FILE"

    echo '```' >> "$TMP_FILE"
  done

  FN_APPLIQUER_FICHIER "$TMP_FILE" "$FICHIER_FLUX"
}

# @description Remplace un bloc AUTO delimite dans un fichier Markdown.
# @arg $1 string Chemin du fichier Markdown cible.
# @arg $2 string Nom du marqueur (DEPLOY_MAP ou FLOWS).
# @arg $3 string Fichier temporaire contenant le nouveau bloc.
# @stdout Statut si le fichier a ete modifie.
# @exitcode 0 Toujours.
# @example FN_INJECTER_BLOC "$FICHIER_MD" "DEPLOY_MAP" "$TMP_BLOCK"
FN_INJECTER_BLOC()
{
  if ! grep -q "<!-- AUTO:$2:START -->" "$1"
  then
    return $EX_OK
  fi
  if ! grep -q "<!-- AUTO:$2:END -->" "$1"
  then
    return $EX_OK
  fi

  TMP_OUT=$(mktemp)

  awk -v MARQ_DEBUT="<!-- AUTO:$2:START -->" \
      -v MARQ_FIN="<!-- AUTO:$2:END -->" \
      -v BFILE="$3" '
    $0 == MARQ_DEBUT {
      print
      while ((getline BLINE < BFILE) > 0) {
        print BLINE
      }
      close(BFILE)
      IN_BLOCK = 1
      next
    }
    $0 == MARQ_FIN {
      IN_BLOCK = 0
      print
      next
    }
    !IN_BLOCK {
      print
    }
  ' "$1" > "$TMP_OUT"

  FN_APPLIQUER_FICHIER "$TMP_OUT" "$1"
}

# @description Genere la table Markdown deploy-map filtree par colonne.
# @arg $1 int Index de colonne CSV (1=projet, 2=machine).
# @arg $2 string Valeur recherchee.
# @arg $3 string Chemin du fichier temporaire de sortie.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_TABLE_DEPLOY 2 "cloud-web-01" "$TMP_BLOCK"
FN_TABLE_DEPLOY()
{
  awk -F';' -v COL=$1 -v VAL="$2" '
    BEGIN {
      COUNT = 0
      print "| Projet | Machine | Type | Source Workspace | Cible | Droits |"
      print "| :--- | :--- | :---: | :--- | :--- | :---: |"
    }
    NR > 1 && $9 == "true" && $COL == VAL {
      printf "| `%s` | [[%s]] | `%s` | `%s` | `%s` | `%s` (`%s`) |\n",
        $1, $2, $3, $4, $5, $6, $7
      COUNT++
    }
    END {
      if (COUNT == 0) {
        print "| *(Aucun fichier actif dans deploy-map.csv)* | - | - | - | - | - |"
      }
    }
  ' "$CSV_DEPLOY" > "$3"
}

# @description Genere la table Markdown des flux reseau pour une machine.
# @arg $1 string short_name de la machine.
# @arg $2 string Chemin du fichier temporaire de sortie.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_TABLE_FLOWS "cloud-web-01" "$TMP_BLOCK"
FN_TABLE_FLOWS()
{
  awk -F';' -v HOST="$1" '
    function FN_CONTAINS(LIST, ITEM,    ARR, N, I) {
      N = split(LIST, ARR, ",")
      for (I = 1; I <= N; I++) {
        gsub(/^ +| +$/, "", ARR[I])
        if (ARR[I] == ITEM) {
          return 1
        }
      }
      return 0
    }
    BEGIN {
      COUNT = 0
      print "| ID | Projet | Source | Dir | Destination | Proto/Port | Transport | Statut |"
      print "| :--- | :--- | :--- | :---: | :--- | :--- | :--- | :---: |"
    }
    NR > 1 && (FN_CONTAINS($4, HOST) || FN_CONTAINS($11, HOST)) {
      printf "| `%s` | %s | `%s` | %s | `%s` | `%s/%s` | `%s` | `%s` |\n",
        $1, $2, $4, $9, $11, $10, $15, $16, $19
      COUNT++
    }
    END {
      if (COUNT == 0) {
        print "| *(Aucun flux dans network-flows.csv)* | - | - | - | - | - | - | - |"
      }
    }
  ' "$CSV_FLOWS" > "$2"
}

# @description Met a jour les blocs AUTO dans toutes les fiches machines.
# @arg Aucun.
# @stdout Statut des fiches mises a jour.
# @exitcode 0 Toujours.
# @example FN_MAJ_FICHES_MACHINES
FN_MAJ_FICHES_MACHINES()
{
  if [ ! -d "$DIR_MACHINES" ]
  then
    return $EX_OK
  fi

  for FICHIER_MD in "$DIR_MACHINES"/*.md
  do
    if [ ! -f "$FICHIER_MD" ]
    then
      continue
    fi
    ID_CIBLE=$(basename "$FICHIER_MD" .md)
    TMP_BLOCK=$(mktemp)
    FN_TABLE_DEPLOY 2 "$ID_CIBLE" "$TMP_BLOCK"
    FN_INJECTER_BLOC "$FICHIER_MD" "DEPLOY_MAP" "$TMP_BLOCK"
    rm -f "$TMP_BLOCK"

    TMP_BLOCK=$(mktemp)
    FN_TABLE_FLOWS "$ID_CIBLE" "$TMP_BLOCK"
    FN_INJECTER_BLOC "$FICHIER_MD" "FLOWS" "$TMP_BLOCK"
    rm -f "$TMP_BLOCK"
  done
}

# @description Met a jour le bloc DEPLOY_MAP dans les notes maitres projets IT.
# @arg Aucun.
# @stdout Statut des fiches mises a jour.
# @exitcode 0 Toujours.
# @example FN_MAJ_FICHES_PROJETS
FN_MAJ_FICHES_PROJETS()
{
  if [ ! -d "$DIR_PROJETS_IT" ]
  then
    return $EX_OK
  fi

  for DIR_PROJET in "$DIR_PROJETS_IT"/*
  do
    if [ ! -d "$DIR_PROJET" ]
    then
      continue
    fi
    NOM_PROJET=$(basename "$DIR_PROJET")
    FICHIER_MD="$DIR_PROJET/$NOM_PROJET.md"
    if [ ! -f "$FICHIER_MD" ]
    then
      continue
    fi
    TMP_BLOCK=$(mktemp)
    FN_TABLE_DEPLOY 1 "$NOM_PROJET" "$TMP_BLOCK"
    FN_INJECTER_BLOC "$FICHIER_MD" "DEPLOY_MAP" "$TMP_BLOCK"
    rm -f "$TMP_BLOCK"
  done
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

for ARG in "$@"
do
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
  FN_ANOMALIE $EX_USAGE "Argument invalide : $ARG"
done

FN_VERIFIER_DEPS "$LISTE_DEPS"

if [ ! -f "$FICHIER_CONF" ]
then
  FN_ANOMALIE $EX_CONFIG "Configuration introuvable : $FICHIER_CONF"
fi

for CSV_REQ in "$CSV_INVENTORY" "$CSV_FLOWS" "$CSV_DEPLOY"
do
  if [ ! -f "$CSV_REQ" ]
  then
    FN_ANOMALIE $EX_NOINPUT "CSV SSOT introuvable : $CSV_REQ"
  fi
done

if [ $MODE_DRY_RUN -eq 0 ] && [ ! -d "$DIR_GENERATED" ]
then
  mkdir -p "$DIR_GENERATED"
fi

FN_GENERER_TOPO
FN_GENERER_FLUX
FN_MAJ_FICHES_MACHINES
FN_MAJ_FICHES_PROJETS

echo "Generation SSOT terminee ($NB_MAJ fichier(s) modifie(s))."

exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
