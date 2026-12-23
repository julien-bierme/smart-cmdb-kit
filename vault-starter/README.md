# Kit d'amorçage Vault Obsidian (`vault-starter`)

Ce dossier contient la base vierge pour initialiser votre dépôt privé `core/smart-cmdb/`.

## Initialisation en 5 étapes
1. Copier `AGENTS.md.example` -> `AGENTS.md` et `AGENTS_GEMINI.md.example` -> `AGENTS_GEMINI.md` à la racine de `core/smart-cmdb/`.
2. Copier `templates/it/` et `skills-process/` dans `core/smart-cmdb/00_SYSTEM/`.
3. Créer l'arborescence standard :
   ```bash
   mkdir -p 00_SYSTEM/{guides,scripts,skills-process,templates/it,templates/vie} \
            01_INBOX 10_INFRA_DATA/generated \
            20_INFRA_DOCS/{sites,machines,services,snippets-commandes,baseline-shell} \
            30_PROJETS/{it,vie} 40_CASQUETTES/journal 50_GARDEN 60_RESSOURCES 90_ARCHIVE/{it,vie}
    ```
4. Ouvrir core/smart-cmdb/ dans Obsidian et activer les 3 plugins communautaires recommandés : Obsidian Git, Templater (dossier 00_SYSTEM/templates) et Dataview.
5. Initialiser 10_INFRA_DATA/inventory.csv et network-flows.csv en prenant modèle sur examples/, puis lancer ssot-gen.bash.


