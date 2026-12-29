---
type: system-norme
id: normes-code-doc
status: actif
visibility: gemini-it
updated: 2026-12-29
---

# Normes d'ecriture : Code, Configuration et Documentation

Reference unique pour tous les fichiers complets produits par l'humain et les
agents IA (locaux dans le Workspace ou distants via le miroir sanitise).

---

## 1. Perimetre et matrice des types de fichiers

Ces regles s'appliquent a **tout fichier complet** cree ou reecrit dans le
Workspace. Elles ne s'appliquent pas aux commandes ponctuelles de depannage ni
aux one-liners dans un terminal.

| Type de fichier | Extensions | Commentaire | Entete 80c | `DEBUT` 40c | `# Dependances #` | `FIN` 80c |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| Script Bash / Shell | `.bash`, `.sh` | `#` | Oui (+ Usage/Dep) | Oui | **Obligatoire** | Oui |
| Script Python / PowerShell | `.py`, `.ps1` | `#` | Oui (+ Usage/Dep) | Oui | **Obligatoire** | Oui |
| Script JavaScript | `.js` | `//` | Oui (+ Usage/Dep) | Oui | Si imports/deps | Oui |
| Configuration script | `.conf`, `.conf.example` | `#` | Oui (3 champs) | Oui | Non | Oui |
| Unite systemd | `.service`, `.timer` | `#` | Oui (3 champs) | Oui | Non (dans `[Unit]`) | Oui |
| Ansible | `.yml`, `.yaml` | `#` | Oui (3 champs) | Oui | Non | Oui |
| Config systeme (nft, nginx) | `.nft`, `.conf` | `#` | Oui (3 champs) | Oui | Non | Oui |

---

## 2. Entete et bannieres exactes (au caractere pres)

### Regles universelles
* **Largeurs exactes** : 80 caracteres pour l'entete, les sections et `FIN` ;
  40 caracteres pour le bloc `DEBUT`.
* **Caractere de commentaire** : `#` pour Bash, `.conf`, Python, PowerShell,
  Ansible/YAML, systemd, nftables/Nginx ; `//` pour JavaScript/C-like.
* **Alignement des `:`** : les deux-points de l'entete sont alignes sur la meme
  colonne (`Auteur       :`, `Fichier      :`, `Description  :`,
  `Usage        :`, `Dependances  :`).
* **Interdictions strictes** :
  * Jamais de chiffres dans les titres de bannieres (`1.`, `2.`, etc.).
  * Jamais de titres de sections tout en majuscules (hors `DEBUT` et `FIN`).
  * Jamais de banniere `CONFIGURATION` dans les `.conf` : les variables suivent
    directement le bloc `DEBUT`.
  * Jamais de fichier complet sans banniere `FIN` en derniere ligne.

### Ordre obligatoire des sections dans un script
1. Shebang (`#!/bin/bash` pour Bash, `#!/usr/bin/env python3` pour Python).
2. Entete de fichier (80 caracteres, termine par 80 `#`).
3. Banniere `DEBUT` (40 caracteres).
4. Section `# Dependances #` (chargement `.conf` + verification des outils).
5. Section `Initialisation` (banniere 80c) : toutes les variables + `sysexits`.
6. Section `Fonctions` (banniere 80c) : `FN_AIDE`, `FN_ANOMALIE`, fonctions metier.
7. Section `Traitement principal` (banniere 80c) : flux lineaire de haut en bas.
8. Banniere `FIN` (80 caracteres).

---

## 3. Regles strictes de code

* **Jeu de caracteres (Code uniquement)** : **100% ASCII** dans le code, les
  commentaires et les messages affiches (aucun accent, aucun caractere special).
* **Formatage (Style Allman)** :
  * Indentation : **2 espaces** (jamais de tabulation).
  * Longueur maximale de ligne : **80 caracteres**.
  * En Bash : `then`, `do` et l'accolade ouvrante `{` des fonctions **toujours
    seuls sur la ligne suivante** (jamais `; then` ni `; do`).
* **Lisibilite maximale (Anti-bruit)** :
  * Execution lineaire de haut en bas : **pas de fonction `main "$@"`**.
  * Interdiction de `readonly`, `local`, des accolades `${VAR}` ou des
    guillemets `""` inutiles lorsque `$VAR` suffit (conserver les guillemets
    uniquement quand une valeur peut contenir des espaces ou etre vide dans un
    test `[ "$VAR" = ... ]`).
  * Privilegier les boucles `for` aux boucles `while`.
  * Privilegier des `echo` clairs aux blocs `cat <<EOF`.
  * Garder le traitement principal plat avec `continue` pour eviter les `if`
    imbriques.
* **Nommage universel** :
  * Toutes les variables en `MAJUSCULES_SNAKE_CASE`.
  * Toutes les fonctions prefixees en `FN_MAJUSCULES` (sauf contrainte stricte
    d'un format declaratif comme systemd ou cles YAML Ansible).
* **Configuration externalisee & Zero-Trust** :
  * Toute variable modifiable ou specifique a un environnement est externalisee
    dans un fichier `.conf` charge en debut de script.
  * Aucun secret, aucune IP privee/publique reelle et aucun chemin personnel
    dans un script generique : fournir un `.conf.example` commente dans le depot
    projet et placer la vraie `.conf` dans `core/infra-ops/configs/`.
* **CLI et codes retour (`sysexits`)** :
  * Declarer toutes les variables globales en haut dans `Initialisation`.
  * Utiliser les codes `sysexits.h` (`EX_OK=0`, `EX_USAGE=64`, `EX_DATAERR=65`,
    `EX_NOINPUT=66`, `EX_UNAVAILABLE=69`, `EX_SOFTWARE=70`, `EX_OSERR=71`,
    `EX_CANTCREAT=73`, `EX_IOERR=74`, `EX_NOPERM=77`, `EX_CONFIG=78`).
  * Inclure obligatoirement `FN_AIDE` (`-h` / `--help`), `-v` / `--version`, et
    `FN_ANOMALIE`.
  * Inclure `--dry-run` sur tous les scripts qui modifient des fichiers, des
    depots Git ou des machines cibles.
* **Documentation de fonctions (`shdoc` / Doxygen)** :
  * Au-dessus de chaque fonction, inserer uniquement un bloc de commentaires
    contenant `@description`, `@arg`, `@stdout` (ou `@return`), `@exitcode` et
    `@example`.
  * Dans le reste du code, commenter uniquement le **pourquoi** en une ligne.
* **Bibliotheque Shell commune (`baseline_shell`)** :
  * Les scripts internes (`/bin/sh` ou `/bin/bash`) executes sur le parc gere
    par `baseline_shell` peuvent sourcer `/usr/local/lib/sh/common.sh` (ou
    `"${SH_LIB:-/usr/local/lib/sh/common.sh}"`) dans le bloc `# Dependances #`
    pour reutiliser le socle POSIX (`sysexits`, `FN_LOG_*`, `FN_CHECK_*`,
    `FN_CONFIRMATION`, `FN_LOCK_*`, `FN_RETRY`) et, automatiquement sous
    `/bin/bash`, les extensions de `common-bash.bash` (`FN_STRICT_MODE`,
    `FN_ON_ERR`, `FN_CHECK_TCP`, etc.).
  * **Isolation Zone 4 (depots publics)** : les scripts destines a etre publies
    en Open-Source doivent rester **100% autonomes** et ne jamais imposer
    `/usr/local/lib/sh/common.sh` comme dependance obligatoire.

---

## 4. Controle obligatoire des dependances (Checklist anti-oubli)

Avant de livrer tout script complet (`.bash`, `.py`, `.ps1`), verifier
systematiquement ces 3 points :
1. **Entete `Dependances :`** : lister **tous** les binaires externes, paquets
   ou modules utilises par le script (ex. `bash, git, rsync, ssh, jq, curl,
   ansible-vault`). Ne jamais laisser ce champ vide ou vague.
2. **Bloc `# Dependances #`** : placer immediatement apres la banniere `DEBUT`
   le chargement de `/usr/local/lib/sh/common.sh` (si script interne), du
   fichier `.conf` (s'il existe) et la verification de presence des binaires
   requis (`command -v` ou `FN_CHECK_DEPS`) avec sortie propre via
   `EX_UNAVAILABLE=69` si un outil manque.
3. **Unites systemd (`.service` / `.timer`)** : verifier que `[Unit]` declare
   explicitement les dependances systeme (`After=`, `Wants=` ou `Requires=`,
   ex. `network-online.target`) et que les chemins `ExecStart=` correspondent
   a `core/infra-ops/deployments/deploy-map.csv`.

---

## 5. Gabarits de reference exacts

### 5.1 Script Bash (`.bash`)

```bash
#!/bin/bash
#
# Auteur       : Admin User
# Fichier      : exemple.bash
# Description  : Description courte du script.
# Usage        : exemple.bash [-h] [-v] [--dry-run] [arg]
# Dependances  : bash, readlink, dirname, jq
#
################################################################################

# ------------------------------------ #
#    DEBUT      exemple                #
# ------------------------------------ #

# Dependances #

SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/exemple.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="exemple"
VERSION_SCRIPT="1.0.0"
MODE_DRY_RUN=0
LISTE_DEPS="readlink dirname jq"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_UNAVAILABLE=69
EX_CONFIG=78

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
}

# @description Affiche une erreur sur stderr et quitte le script.
# @arg $1 int Code de sortie sysexits.
# @arg $2 string Message d'erreur.
# @stdout Aucun.
# @exitcode $1 Code transmis.
# @example FN_ANOMALIE $EX_USAGE "Argument invalide"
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
done

FN_VERIFIER_DEPS "$LISTE_DEPS"

exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
```

### 5.2 Fichier de configuration (`.conf` / `.conf.example`)

```bash
#
# Auteur       : Admin User
# Fichier      : exemple.conf
# Description  : Variables de configuration pour le script exemple.bash.
#
################################################################################

# ------------------------------------ #
#    DEBUT      exemple.conf           #
# ------------------------------------ #

VAR_EXEMPLE="valeur"
AUTRE_VAR="valeur"

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
```

### 5.3 Service et Timer systemd (`.service` / `.timer`)

```ini
#
# Auteur       : Admin User
# Fichier      : mon-service.service
# Description  : Service systemd pour executer mon-script.bash.
#
################################################################################

# ------------------------------------ #
#    DEBUT      mon-service.service    #
# ------------------------------------ #

[Unit]
Description=Mon service exemple
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
User=ansible
ExecStart=/usr/local/sbin/mon-script.bash
Restart=on-failure

[Install]
WantedBy=multi-user.target

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
```

### 5.4 Playbook / Role Ansible (`.yml`)

```yaml
#
# Auteur       : Admin User
# Fichier      : deploy.yml
# Description  : Playbook Ansible de deploiement exemple.
#
################################################################################

# ------------------------------------ #
#    DEBUT      deploy.yml             #
# ------------------------------------ #

---
- name: Deploiement exemple
  hosts: all
  become: true

  tasks:
    - name: Verifier connectivite
      ansible.builtin.ping:

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
```

### 5.5 JavaScript (`.js`)

```javascript
//
// Auteur       : Admin User
// Fichier      : app.js
// Description  : Logique applicative front-end.
// Usage        : Charge par index.html.
// Dependances  : Aucune.
//
////////////////////////////////////////////////////////////////////////////////

// ---------------------------------- //
//    DEBUT      app.js               //
// ---------------------------------- //

// -------------------------------------------------------------------------- //
// Initialisation                                                             //
// -------------------------------------------------------------------------- //

let APP_VERSION = "1.0.0";

// -------------------------------------------------------------------------- //
// Fonctions                                                                  //
// -------------------------------------------------------------------------- //

// @description Affiche la version dans la console.
// @arg Aucun.
// @return Aucun.
// @example FN_AFFICHER_VERSION()
function FN_AFFICHER_VERSION()
{
  console.log(APP_VERSION);
}

// -------------------------------------------------------------------------- //
// Traitement principal                                                       //
// -------------------------------------------------------------------------- //

FN_AFFICHER_VERSION();

// -------------------------------------------------------------------------- //
//                                   FIN                                      //
// -------------------------------------------------------------------------- //
```

### 5.6 Python (`.py`) et PowerShell (`.ps1`)

Memes entetes et bannieres `#` que Bash (`#!/usr/bin/env python3` pour Python,
pas de shebang obligatoire pour PowerShell sous Windows), meme ordre de
sections (`DEBUT`, `# Dependances #`, `Initialisation`, `Fonctions`,
`Traitement principal`, `FIN`), variables en `MAJUSCULES_SNAKE_CASE`, fonctions
en `FN_MAJUSCULES` et commentaires 100% ASCII.

---

## 6. Normes documentaires (Obsidian, Markdown et SSOT)

* **Langue** : francais standard (avec accents autorises dans la prose Markdown
  et les `README.md`, contrairement au code qui reste 100% ASCII).
* **Nommage des fichiers IT** : strictement en `kebab-case` ASCII sans accents
  ni espaces :
  * Site d'administration : `site-<fournisseur-ou-lieu>.md`
  * Machine : `<short-name>.md` (identique a `10_INFRA_DATA/inventory.csv`)
  * Service generique : `service-<nom>.md`
  * Surcharge specifique : `conf-<service>-<machine>.md`
  * Commande / Snippet : `cmd-<theme-action>.md`
  * Projet IT : `30_PROJETS/it/<nom-projet>/<nom-projet>.md`
* **Frontmatter YAML** : obligatoire en tete de chaque note (`type`, `id`,
  `status`, `visibility`, `updated`). Utiliser `visibility: private` pour
  exclure une fiche entiere du miroir, ou encadrer un passage sensible entre
  `<!-- PRIVATE -->` et `<!-- /PRIVATE -->` pour masquer uniquement un bloc.
* **Non-duplication et blocs auto-generes** : ne jamais recopier manuellement
  les tables issues de `deploy-map.csv` ou `network-flows.csv` ; conserver les
  balises `<!-- AUTO:DEPLOY_MAP:START --> ... <!-- AUTO:DEPLOY_MAP:END -->` et
  `<!-- AUTO:FLOWS:START --> ... <!-- AUTO:FLOWS:END -->`.
* **Fichiers CSV SSOT** : separateur `;` (point-virgule), fins de ligne `LF`,
  respect strict du nombre de colonnes (`inventory.csv` = 12,
  `network-flows.csv` = 20, `deploy-map.csv` = 9).
