# Guide d'exploitation quotidienne et gouvernance IA (`v2.0.0`)

Ce guide décrit les workflows quotidiens sur le poste d'administration (`ws-admin-01`), l'usage du cockpit **`ops` v2.0.0**, les chaînes opérationnelles et les rituels documentaires partagés entre humain et agents IA.

---

## 1. Cockpit `ops` (`v2.0.0`) : commande unique d'exploitation

Une fois l'alias `alias ops='bash /workspace/core/infra-ops/tools/ops.bash'` ajouté dans `~/.bashrc` et le coffre Cryptomator monté :

| Commande | Action exécutée | Clé Vault | Garde-fou intégré |
| :--- | :--- | :---: | :--- |
| `ops` | Ouvre le menu interactif `fzf` avec panneau de prévisualisation (ou `--no-fzf` pour menu Bash) | Auto | Affiche l'état en direct des clés `infra` et `admin` |
| `ops sync [org]` | Synchronise Forge → `/workspace/` (`ws-sync.bash`) | `admin` | Lance d'abord `--dry-run` et demande confirmation `[o/N]` |
| `ops ssot` | Régénère `topo-sites.md`, `flux-par-projet.md` et blocs `AUTO` (`ssot-gen.bash`) | Aucune | 100 % local et idempotent |
| `ops diff [cible]` | Compare empreintes SHA-256 et droits Niveau 1 (`sync-target diff`) | `infra` | Lecture seule, signale `[OK]`, `[DERIVE]` ou `[ABSENT LOCAL]` |
| `ops deploy <cible>` | Déploie code + `.conf` + `vault` en Niveau 1 (`sync-target push`) | `infra` | Exécute `ops diff` puis demande confirmation `[o/N]` avant push |
| `ops pull <cible> [--only-missing] [--dry-run]` | Rapatrie des fichiers depuis une cible Niveau 1 (`sync-target pull`) | `infra` | `--only-missing` chiffre les `vault` directement en RAM |
| `ops drift [cible\|--only-snapshots]` | Lance l'audit 3 couches (`drift-check.bash`) → `drift-report.md` | `infra` | Tolère les hôtes éteints (`night_shutdown=true` → `SKIPPED`) |
| `ops new` | Assistant 5 étapes créant un projet en cascade (`proj-new.bash`) | `admin` | Vérifie `inventory.csv`, simule en `--dry-run` puis confirme |
| `ops vault` | Crée (`NEW_VAULT` `infra`/`admin`), consulte, édite ou rekey un coffre | Auto | Sélectionne automatiquement la clé selon le fichier |
| `ops push [org/depot]` | Contrôle anti-fuite, propose `ssot-gen`, affiche `git diff`, commit et push (`ws-push.bash`) | Aucune | Bloque tout fichier sensible non ignoré avant commit |
| `ops doc` | Affiche l'aide-mémoire rapide ou ouvre un guide de `00_SYSTEM/guides/` | Aucune | Consultation rapide dans le terminal |

---

## 2. Les trois chaînes opérationnelles

### Chaîne A — Modifier un projet ou service existant
1. **Début de session :** `ops sync` (vérifie la prévisualisation puis synchronise le Workspace).
2. **Édition unifiée dans `/workspace/` :**
   * Code générique, `.conf.example` et `README.md` dans `<org>/<projet>/`.
   * Vraie `.conf`, secret `*.vault.*` ou entrée `deploy-map.csv` dans `core/infra-ops/`.
   * Mise à jour des CSV (`inventory.csv`, `network-flows.csv`) et fiches Markdown dans `core/smart-cmdb/`.
3. **Régénération SSOT et revue :** `ops ssot`, puis relecture du `git diff`.
4. **Déploiement sur cible :**
   * *Niveau 1 :* `ops deploy <projet>` (revue `ops diff` + confirmation + `post_cmd`).
   * *Niveau 2 :* `ops push core/infra-ops`, puis sur le contrôleur `sudo systemctl start infra-ops-pull.service` et `ansible-playbook ... --check --diff` avant application.
   * *Niveau 3 :* modification dans la GUI + nouvel export chiffré dans `core/infra-ops/snapshots/<cible>/`.
5. **Diffusion :** `ops push` → Forgejo CI exécute les Pipelines A et B (*Fail-Closed*) et met à jour les miroirs externes et `CMDB/`.

### Chaîne B — Créer un nouveau projet de bout en bout
1. Lancer `ops new` (choisir l'organisation, le nom `kebab-case`, la machine déclarée dans `inventory.csv`, la visibilité `--private` ou `--public` et la description).
2. Compléter le code dans `<org>/<projet>/`, la configuration réelle dans `core/infra-ops/configs/<machine>/<projet>/` et les lignes `deploy-map.csv`.
3. Tester avec `ops diff <projet>`, déployer avec `ops deploy <projet>`, régénérer avec `ops ssot` et pousser avec `ops push`.

### Chaîne C — Intervention d'urgence directement en SSH sur une cible
Si un correctif critique a dû être édité en urgence sur une machine gérée en Niveau 1 :
```bash
ops diff <projet-ou-machine>           # Confirme l'ecart de contenu
ops pull <projet-ou-machine>           # Rapatrie la modification dans /workspace/
git -C /workspace/core/infra-ops diff  # Revoit exactement ce qui a change
ops ssot && ops push                   # Realinie Forge et CMDB
```

---

## 3. Rituels et catalogue des 9 procédures (`00_SYSTEM/skills-process/`)

### Règle de session IA : « 1 objectif = 1 conversation »
Pour éviter les fils fleuves sujets à la perte de contexte :
* Concevoir ou implémenter un objectif borné en s'appuyant sur la note maître (`30_PROJETS/it/<projet>/<projet>.md`) et les CSV SSOT.
* Clôturer systématiquement par **`/done`** pour figer les décisions dans la note maître, mettre à jour les CSV/To-Do et consigner 3 à 5 puces dans `40_CASQUETTES/journal/YYYY-MM.md`, puis fermer la session.

### Les 9 procédures standardisées

| Commande | Portée | Fichier | Usage principal |
| :--- | :---: | :--- | :--- |
| **`/done`** | IT (`gemini-it`) | `proc-done.md` | Clôture de session : décisions structurelles, CSV, To-Do, journal mensuel (`tpl-daily.md`) |
| **`/retrodoc`** | IT (`gemini-it`) | `proc-retrodoc.md` | Absorbe un script existant en prod → dépôt générique + `infra-ops` + `deploy-map.csv` (`0` écart) |
| **`/new-machine`** | IT (`gemini-it`) | `proc-new-machine.md` | Enrôlement complet d'un nouvel hôte (`inventory.csv`, fiche, flux, `hosts.yml`/`vault.yml`, `bootstrap.yml`) |
| **`/decommission`** | IT (`gemini-it`) | `proc-decommission.md` | Retrait Zero-Trust sans reliquat (purge pare-feu par `point_filtrage`, révocation clés, archivage) |
| **`/release-public`** | IT (`gemini-it`) | `proc-release-public.md` | Audit qualité/sécurité avant tag `vX.Y.Z` et publication Pipeline A |
| **`/postmortem`** | IT (`gemini-it`) | `proc-postmortem.md` | Capitalisation d'incident (Symptôme → Cause racine → Correctif → Prévention) |
| **`/triage-inbox`** | Local (`private`) | `proc-triage-inbox.md` | Vide `01_INBOX/` selon l'arbre de décision (expiration > 30j) après tableau de validation humaine |
| **`/weekly-review`** | Local (`private`) | `proc-weekly-review.md` | Revue hebdo (10-15 min) : `/triage-inbox`, `drift-report.md` + `maintenance-report.md`, projets actifs, journal |
| **`/veille`** | Local (`private`) | `proc-ingest-veille.md` | Digère une source longue en fiche `tpl-note-veille.md` courte (3 à 5 points actionnables, zéro binaire) |

---

## 4. Gouvernance IA (`AGENTS.md` vs `AGENTS_GEMINI.md`) et tableaux de tâches

* **Agents locaux (`/workspace/AGENTS.md`) :** lisent et éditent simultanément le code générique, `core/infra-ops/` (hors secrets chiffrés) et `core/smart-cmdb/`. Tout `git push` ou `ops deploy` reste sous validation humaine.
* **Agents distants (`AGENTS_GEMINI.md` sur Zone 3) :** opèrent en lecture seule sur le miroir sanitisé `CMDB/` en chargement 2 temps (`00-INDEX-CMDB` → 2 à 4 fiches cibles) et livrent leurs propositions en **Mode Handoff** (blocs séparés dépôt générique / `infra-ops` / `smart-cmdb`).
* **Tableaux centralisés (`vault-starter/dashboards/`) :**
  * `30_PROJETS/tableau-taches.md` (`private`) : agrège automatiquement toutes les cases `- [ ]` IT et Vie dans Obsidian (Dataview).
  * `30_PROJETS/it/_tableau-taches-it.md` (`gemini-it`) : backlog IT priorisé (`P1`/`P2`/`P3`) lisible dans Obsidian et sur le miroir Drive `CMDB/`.
