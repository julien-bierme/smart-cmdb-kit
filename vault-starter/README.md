# Squelette de Vault Obsidian & Smart CMDB (`vault-starter/`)

Ce dossier contient tous les fichiers de gouvernance, normes, templates, guides,
procedures et tableaux de bord necessaires pour initialiser un depot
`core/smart-cmdb` operationnel en quelques minutes.

---

## 1. Contenu de `vault-starter/` et emplacements cibles

| Source dans `vault-starter/` | Destination dans `core/smart-cmdb/` | Visibilite | Role |
| :--- | :--- | :---: | :--- |
| `AGENTS.md` | `AGENTS.md` *(et copie a la racine `/workspace/` via `ws-sync`)* | `private` | Contrat d'execution des agents IA locaux dans le Workspace |
| `AGENTS_GEMINI.md` | `AGENTS_GEMINI.md` | `gemini-it` | Contrat des agents IA distants lisant le miroir sanitise (Zone 3) |
| `normes-code-doc.md` | `00_SYSTEM/normes-code-doc.md` | `gemini-it` | Normes completes de code (Bash/Python/JS/YAML/systemd) et Markdown/CSV |
| `guides/guide-exploitation-quotidienne.md` | `00_SYSTEM/guides/` | `gemini-it` | Rituels quotidiens/hebdomadaires et exploitation du cockpit `ops` |
| `guides/guide-cycle-projet.md` | `00_SYSTEM/guides/` | `gemini-it` | Cycle de vie d'un projet (`ops new` -> prod -> `/release-public`) |
| `guides/guide-reference-rapide-cmdb.md` | `00_SYSTEM/guides/` | `gemini-it` | Synthese rapide des conventions, SSOT et commandes cles |
| `guides/guide-templates-et-procedures.md` | `00_SYSTEM/guides/` | `private` | Catalogue complet des 10 templates, 9 procedures et 2 tableaux de taches |
| `templates/it/*.md` *(6 fichiers)* | `00_SYSTEM/templates/it/` | `gemini-it` | Modeles Machine, Service, Conf specifique, Site, Projet IT, Snippet |
| `templates/vie/*.md` *(4 fichiers)* | `00_SYSTEM/templates/vie/` | `private` | Modeles Projet Vie, Casquette, Note de veille, Journal mensuel |
| `skills-process/proc-*.md` *(6 IT + 3 locales)* | `00_SYSTEM/skills-process/` | mixte | 6 procedures IT (`/done`, `/retrodoc`, `/new-machine`, `/decommission`, `/release-public`, `/postmortem`) + 3 locales (`/triage-inbox`, `/weekly-review`, `/veille`) |
| `dashboards/tableau-taches.md` | `30_PROJETS/tableau-taches.md` | `private` | Tableau centralise IT + Vie (Dataview + liens manuels) |
| `dashboards/_tableau-taches-it.md` | `30_PROJETS/it/_tableau-taches-it.md` | `gemini-it` | Backlog IT priorise P1/P2/P3 synchronise vers Zone 3 |

---

## 2. Initialisation rapide d'un vault `core/smart-cmdb`

```bash
VAULT_DIR="/workspace/core/smart-cmdb"

mkdir -p "$VAULT_DIR"/00_SYSTEM/{guides,scripts,skills-process,templates/it,templates/vie} \
         "$VAULT_DIR"/01_INBOX \
         "$VAULT_DIR"/10_INFRA_DATA/generated \
         "$VAULT_DIR"/20_INFRA_DOCS/{machines,services,sites,snippets-commandes} \
         "$VAULT_DIR"/30_PROJETS/{it,vie} \
         "$VAULT_DIR"/40_CASQUETTES/journal \
         "$VAULT_DIR"/50_GARDEN/{reflexions,idees,veille-visionnages} \
         "$VAULT_DIR"/60_RESSOURCES \
         "$VAULT_DIR"/90_ARCHIVE/{it,vie}

cp vault-starter/AGENTS.md vault-starter/AGENTS_GEMINI.md "$VAULT_DIR/"
cp vault-starter/normes-code-doc.md "$VAULT_DIR/00_SYSTEM/"
cp vault-starter/guides/*.md "$VAULT_DIR/00_SYSTEM/guides/"
cp vault-starter/templates/it/*.md "$VAULT_DIR/00_SYSTEM/templates/it/"
cp vault-starter/templates/vie/*.md "$VAULT_DIR/00_SYSTEM/templates/vie/"
cp vault-starter/skills-process/*.md "$VAULT_DIR/00_SYSTEM/skills-process/"
cp vault-starter/dashboards/tableau-taches.md "$VAULT_DIR/30_PROJETS/"
cp vault-starter/dashboards/_tableau-taches-it.md "$VAULT_DIR/30_PROJETS/it/"

# Copier les moteurs locaux ssot-gen et sanitize-mirror depuis bin/
cp bin/ssot-gen.bash bin/sanitize-mirror.bash "$VAULT_DIR/00_SYSTEM/scripts/"
cp bin/ssot-gen.conf.example "$VAULT_DIR/00_SYSTEM/scripts/ssot-gen.conf"
cp bin/sanitize-mirror.conf.example "$VAULT_DIR/00_SYSTEM/scripts/sanitize-mirror.conf"

# Initialiser les CSV SSOT depuis examples/acme-lab/
cp examples/acme-lab/inventory.csv examples/acme-lab/network-flows.csv \
   "$VAULT_DIR/10_INFRA_DATA/"
```

---

## 3. Reglages Obsidian recommandes

* **Plugins communautaires utiles (optionnels) :**
  * **Templater** : dossier modeles `00_SYSTEM/templates` (remplit automatiquement `tp.file.title` et `tp.date.now`).
  * **Dataview** : active les vues dynamiques dans `30_PROJETS/tableau-taches.md`.
* **Hygiene Git :** ne jamais suivre `.obsidian/workspace*.json` ni `*.bak` dans `.gitignore` ; forcer les fins de ligne `LF` via `.gitattributes` pour les workspaces hybrides Linux/Windows.
