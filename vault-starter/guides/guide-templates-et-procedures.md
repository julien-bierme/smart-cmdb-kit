---
type: guide
id: guide-templates-et-procedures
status: actif
visibility: private
updated: 2026-12-29
tags:
  - system/guide
  - templates
  - procedures
---

# Guide de reference : Templates Obsidian et Procedures (`/commandes`)

Ce guide recense l'integralite des modeles Markdown (`00_SYSTEM/templates/`),
des tableaux de suivi et des procedures standardisees (`00_SYSTEM/skills-process/`)
fournis par le kit Smart CMDB.

## 1. Templates IT (`00_SYSTEM/templates/it/` — `visibility: gemini-it`)

Ces 6 modeles sont synchronises vers le miroir sanitise afin que les agents IA
(locaux ou distants) produisent des fiches strictement conformes. Toute fiche IT
utilise un nom de fichier en **`kebab-case` ASCII**.

| Template | Dossier cible | Convention de nommage | Blocs `AUTO` (`ssot-gen`) | Quand l'utiliser |
| :--- | :--- | :--- | :---: | :--- |
| **`tpl-machine.md`** | `20_INFRA_DOCS/machines/` | `<short-name>.md` *(identique a `inventory.csv`)* | `AUTO:DEPLOY_MAP`, `AUTO:FLOWS` | A chaque nouvel hote physique, VM, LXC, SBC, pare-feu ou poste admin. Ne jamais dupliquer l'IP ou les ports (source : `inventory.csv`). |
| **`tpl-service.md`** | `20_INFRA_DOCS/services/` | `service-<nom>.md` | Aucun | Pour un service transverse ou une brique d'infrastructure (`ssh`, `sudo`, `nginx`, `nftables`, `ansible`, `wireguard`, etc.). |
| **`tpl-conf-specifique.md`** | `20_INFRA_DOCS/services/` | `conf-<service>-<machine>.md` | Aucun | Uniquement lorsqu'une machine presente une surcharge complexe par rapport a la baseline du service (ex. `conf-nginx-cloud-web-01.md`). |
| **`tpl-site-admin.md`** | `20_INFRA_DOCS/sites/` | `site-<nom>.md` | Aucun | Pour un site physique/cloud (`site-hq`, `site-dr`, `site-cloud`) ou un fournisseur SaaS critique (`site-gitlab`, `site-github`). Contient un bloc `<!-- PRIVATE -->` purge avant Drive. |
| **`tpl-projet-it.md`** | `30_PROJETS/it/<projet>/` | `<projet>.md` *(note maitre en 6 sections fixes)* | `AUTO:DEPLOY_MAP` | Pour tout projet applicatif, script metier ou architecture complete. |
| **`tpl-snippet.md`** | `20_INFRA_DOCS/snippets-commandes/` | `cmd-<theme-action>.md` | Aucun | Pour un recueil de commandes atomiques de diagnostic, audit ou initialisation lie a un ou plusieurs `[[service-*]]`. |

### Regles transverses des templates IT
* **Variables Templater (`<% tp.file.title %>`, `<% tp.date.now("YYYY-MM-DD") %>`) :** remplies automatiquement a la creation depuis Obsidian (ou remplacees par `proj-new.bash`).
* **Blocs `<!-- AUTO:...:START -->` / `<!-- AUTO:...:END -->` :** ne jamais les editer a la main ; modifier `inventory.csv`, `network-flows.csv` ou `deploy-map.csv` puis lancer `ops ssot`.
* **Blocs `<!-- PRIVATE -->` / `<!-- /PRIVATE -->` :** autorises dans toute fiche `gemini-it` pour conserver des notes sensibles uniquement dans le Workspace local (purges automatiquement par `sanitize-mirror.bash`).

---

## 2. Templates Vie (`00_SYSTEM/templates/vie/` — `visibility: private`)

Ces 4 modeles sont **strictement locaux** (jamais synchronises vers Zone 3). Les fichiers binaires associes (PDF, factures, photos) restent hors Git et sont references par le champ YAML `source_archive:`.

| Template | Dossier cible | Convention de nommage | Quand l'utiliser |
| :--- | :--- | :--- | :--- |
| **`tpl-projet-vie.md`** | `30_PROJETS/vie/<projet>/` | `<projet>.md` | Projet personnel borne dans le temps (objectif, echeance, budget, To-Do). |
| **`tpl-casquette.md`** | `40_CASQUETTES/<casquette>/` | `<casquette>.md` | Aire de responsabilite permanente sans date de fin regroupant ses projets et indicateurs recurrents. |
| **`tpl-note-veille.md`** | `50_GARDEN/veille-visionnages/` *(ou `60_RESSOURCES/<theme>/`)* | `<sujet-kebab>.md` | Synthese actionnable (3 a 5 idees cles max) d'un article, d'une video, d'un podcast, d'un livre ou d'un PDF technique via `/veille`. |
| **`tpl-daily.md`** | `40_CASQUETTES/journal/` | `YYYY-MM.md` | Journal mensuel courant : traces courtes datees (`[IT / <projet>]` ou `[Vie]`) alimentees en cloture de session (`/done`) et lors de `/weekly-review`. |

---

## 3. Catalogue des 9 procedures (`00_SYSTEM/skills-process/`)

### A. Procedures IT (6 fichiers — `visibility: gemini-it`)

| Commande | Fichier | Declenchement et resultat attendu |
| :--- | :--- | :--- |
| **`/done`** | `proc-done.md` | Cloture de session : met a jour la note maitre (decisions structurelles), les CSV SSOT, les To-Do et ajoute 3 a 5 puces dans `40_CASQUETTES/journal/YYYY-MM.md` (`tpl-daily.md`). |
| **`/retrodoc`** | `proc-retrodoc.md` | Absorption d'un script ou projet existant vers un depot generique + `core/infra-ops/` + note maitre + `deploy-map.csv` (`0 ecart(s)` avant purge de l'ancien dossier). |
| **`/new-machine`** | `proc-new-machine.md` | Enrolement complet d'une nouvelle machine : `inventory.csv` (12 col.), fiche `machines/`, `network-flows.csv` (20 col.), `hosts.yml` + `host_vars/<hote>/vault.yml` (Niveau 2) + `bootstrap.yml`, puis `ops ssot`. |
| **`/decommission`** | `proc-decommission.md` | Retrait Zero-Trust sans reliquat : inventaire des dependances, purge pare-feu par `point_filtrage`, revocation cles/jetons/moniteurs, snapshot final, passage a `desactive` et archivage `90_ARCHIVE/it/`. |
| **`/release-public`** | `proc-release-public.md` | Audit bloquant avant publication Open-Source (Pipeline A) : zero `.conf`/secret/IP reelle, `README.md` complet, `.conf.example`, `bash -n` + `shellcheck`, pose du tag `vX.Y.Z`. |
| **`/postmortem`** | `proc-postmortem.md` | Capitalisation apres incident critique en 4 blocs (Symptome, Cause racine verifiee, Correctif applique, Mesures preventives) dans `30_PROJETS/it/<projet>/postmortem-YYYY-MM-DD-<sujet>.md`. |

### B. Procedures locales personnelles (3 fichiers — `visibility: private`)

| Commande | Fichier | Declenchement et resultat attendu |
| :--- | :--- | :--- |
| **`/triage-inbox`** | `proc-triage-inbox.md` | Vide `01_INBOX/` selon l'arbre de decision (Projets -> Casquettes -> Garden -> Ressources ; expiration > 30j) avec tableau de validation humaine obligatoire. |
| **`/weekly-review`** | `proc-weekly-review.md` | Rituel hebdomadaire (10-15 min) : `/triage-inbox`, revue `drift-report.md` + `maintenance-report.md`, suivi projets actifs + tableaux de taches, bilan dans `journal/YYYY-MM.md` + `ops ssot && ops push`. |
| **`/veille`** | `proc-ingest-veille.md` | Transforme une source longue en fiche `tpl-note-veille.md` courte (3 a 5 points actionnables), reliee par Wikilinks `[[...]]` aux projets concernes, sans aucun binaire dans Git. |

---

## 4. Tableaux centralises de taches (`dashboards/`)

* **`30_PROJETS/tableau-taches.md`** (`visibility: private`) : tableau global IT + Vie base sur le plugin Obsidian Dataview (avec liens de repli sans plugin).
* **`30_PROJETS/it/_tableau-taches-it.md`** (`visibility: gemini-it`) : backlog IT priorise (`P1` / `P2` / `P3`) en Markdown pur, synchronise dans le miroir sanitise.
