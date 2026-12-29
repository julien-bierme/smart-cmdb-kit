---
type: doc
id: tableau-taches-global
status: actif
visibility: private
updated: 2026-12-29
tags:
  - system/dashboard
  - taches
---

# Tableau centralise de suivi des taches (IT + Vie)

Vue consolidee utilisee lors de la revue hebdomadaire (`/weekly-review`). Les taches restent stockees dans leurs fiches sources (Projets, Machines, Casquettes) afin de conserver une source de verite unique.

## 1. Taches IT ouvertes (`20_INFRA_DOCS/` et `30_PROJETS/it/`)

```dataview
TASK
FROM "20_INFRA_DOCS" OR "30_PROJETS/it"
WHERE !completed
GROUP BY file.link
SORT file.name ASC
```

## 2. Taches Vie & Casquettes ouvertes (`30_PROJETS/vie/` et `40_CASQUETTES/`)

```dataview
TASK
FROM "30_PROJETS/vie" OR "40_CASQUETTES"
WHERE !completed
GROUP BY file.link
SORT file.name ASC
```

## 3. Points d'entree manuels (hors plugin Dataview)
* **Backlog IT synthetise :** [[_tableau-taches-it]]
* **Boite de capture :** `01_INBOX/` (procedure `/triage-inbox`)
