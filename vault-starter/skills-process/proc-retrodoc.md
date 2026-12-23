---
type: skill-process
id: proc-retrodoc
commande: /retrodoc
scope: it
visibility: gemini-it
updated: 2026-12-22
---
# Procedure : Retro-documentation d'un projet existant (`/retrodoc`)

## Objectif
Transformer un projet existant (dossier non trie dans `Documents/Projets
informatique/`, ancien depot GitLab ou fichiers uniquement sur une machine) en
projet conforme a l'architecture Zero-Trust, SSOT et Docs-as-Code.

## Regles impermeables
* Se baser uniquement sur l'etat reel en production / valide.
* Ne jamais inventer une IP, un port, un chemin, un utilisateur ou un droit :
  marquer `[A_COMPLETER]` et lister les commandes SSH en lecture seule pour
  verifier sur la cible.
* Zero fuite : aucune IP reelle, aucun domaine personnel, aucun chemin
  `/mnt/FIC`, aucun secret dans le depot projet generique.

## Sequence d'execution (6 etapes)

### 1. Audit de l'existant
* Identifier l'organisation Forgejo cible (`linux`, `windows`, `network-sec`,
  `web`, `core`), le nom `kebab-case`, `public_mirror` (`true|false`),
  `deploy_level` (`1|2|3`) et les machines cibles (`short_name`).
* Lister tous les fichiers reels en jeu (scripts, `.conf`, `.service`, `.timer`,
  cron, secrets).

### 2. Separation stricte Code generique vs Production privee
* **Depot projet `<org>/<projet>/`** :
  * Refactorer si besoin le code selon `00_SYSTEM/normes-code-doc.md`.
  * Produire un `.conf.example` commente sans aucune donnee personnelle.
  * Rediger le `README.md` public autonome (presentation, prerequis,
    installation, configuration, utilisation, depannage).
* **Depot prive `core/infra-ops/`** :
  * Placer les vraies `.conf` non sensibles dans `configs/<machine>/<projet>/`.
  * Isoler toutes les variables sensibles dans `*.vault.*` ou `vault.yml`
    (jamais en clair).
  * Ajouter les lignes correspondantes dans `deployments/deploy-map.csv`
    (9 colonnes).

### 3. Mise a jour des referentiels SSOT (`10_INFRA_DATA/`)
* Verifier/completer les machines concernees dans `inventory.csv` (12 colonnes).
* Declarer tous les flux (entrants, sortants, API, SSH, cron, backup) dans
  `network-flows.csv` (20 colonnes, avec `id_flux` incrementaux).

### 4. Redaction documentaire (`core/smart-cmdb/`)
* Creer `30_PROJETS/it/<projet>/<projet>.md` depuis `tpl-projet-it.md`
  (6 sections obligatoires, balises `<!-- AUTO:DEPLOY_MAP -->` laissees vides).
* Mettre a jour chirurgicalement uniquement les fiches machines/services/cmd
  reellement impliquees dans `20_INFRA_DOCS/`.

### 5. Generation et verification
* Lancer `ssot-gen.bash` pour generer les schemas Mermaid et injecter les
  blocs `<!-- AUTO:... -->`.
* Si Niveau 1 : executer `sync-target diff <projet>` pour confirmer l'alignement
  entre le Workspace et la machine cible.

### 6. Cloture et purge des doublons
* Passer le statut du projet a `Migre et purge` dans
  `30_PROJETS/it/_suivi-retrodoc.md`.
* Rappeler a l'utilisateur de retirer l'ancien dossier dans
  `Documents/Projets informatique/` (ou de le deplacer dans `_A_SUPPRIMER` pour
  purge a J+15) afin d'eliminer toute double source de verite.
## Mode Gemini (Handoff)
Découper la restitution exactement en 3 blocs prêts à intégrer : (1) dépôt générique, (2) `core/infra-ops/`, (3) `core/smart-cmdb/`.


