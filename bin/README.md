# Boite a outils CLI (`bin/`)

Ensemble des **10 scripts Bash autonomes** composant le moteur d'exploitation poste admin et CI de **Smart CMDB Kit** (completes par les 2 scripts du controleur autonome dans `../controller/`, soit **12 outils** au total).

Chaque script charge sa configuration depuis un fichier `.conf` homonyme place dans le meme repertoire (a initialiser depuis `*.conf.example`, jamais suivi dans un depot public) et respecte les codes retour `sysexits.h`.

---

## 1. Inventaire complet des outils (`bin/`)

| Script | Version | Config modele | Cle Vault | Emplacement cible | Role |
| :--- | :---: | :--- | :---: | :--- | :--- |
| **`ops.bash`** | `2.0.0` | `ops.conf.example` | `infra` / `admin` | `core/infra-ops/tools/` | Cockpit interactif (`fzf` + previsualisation + fallback Bash) et CLI unifiee multi-arguments |
| **`vault-pass-client.bash`** | `1.0.0` | `vault-pass-client.conf.example` | `infra` / `admin` | `core/infra-ops/tools/` | Passerelle native Ansible (`Cryptomator` / `/etc/ansible/.vault_pass` / TTY, **zero copie RAM**) |
| **`ws-sync.bash`** | `1.0.0` | `ws-sync.conf.example` | `admin` | `core/infra-ops/tools/` | Synchronisation API Forge -> Workspace local (compatible NTFS, `core.filemode false`) |
| **`ws-push.bash`** | `1.0.0` | `ws-push.conf.example` | Aucune | `core/infra-ops/tools/` | Revue `git diff`, pre-controle anti-fuite, proposition `ssot-gen` et push groupes |
| **`proj-new.bash`** | `1.0.0` | `proj-new.conf.example` | `admin` | `core/infra-ops/tools/` | Creation d'un projet en cascade (depot Forge, squelette, `deploy-map.csv`, fiche projet) |
| **`sync-target.bash`** | `1.1.0` | `sync-target.conf.example` | `infra` | `core/infra-ops/tools/` | Moteur Niveau 1 (`push` / `pull` / `diff`, `--only-missing`) over SSH `ControlMaster` |
| **`drift-check.bash`** | `1.0.0` | `drift-check.conf.example` | `infra` | `core/infra-ops/tools/` | Audit de derive 3 couches (fichiers L1, OS/ports/`systemd`, snapshots 30j) |
| **`sync-drive.bash`** | `1.1.0` | `sync-drive.conf.example` | Aucune (CI) | `/usr/local/bin/` (Runner) | Synchronisation incrementale SHA-256 `rclone` (`drive.file`) vers Google Docs natifs (`--force-full`) |
| **`ssot-gen.bash`** | `1.0.0` | `ssot-gen.conf.example` | Aucune | `core/smart-cmdb/00_SYSTEM/scripts/` | Generation idempotente des diagrammes Mermaid et blocs `AUTO` (`DEPLOY_MAP`, `FLOWS`) |
| **`sanitize-mirror.bash`** | `1.0.0` | `sanitize-mirror.conf.example` | Aucune (CI) | `core/smart-cmdb/00_SYSTEM/scripts/` | Allowlist IT, filtrage `<!-- PRIVATE -->`, sanitisation 2 couches, `00-INDEX-CMDB` et sas *Fail-Closed* |

---

## 2. Cockpit `ops.bash` v2.0.0 — Commandes et nouveautes

### Utilisation CLI directe ou interactive

```bash
ops                                              # Ouvre le cockpit fzf (ou menu Bash avec --no-fzf)
ops sync [org]                                   # Previsualise (--dry-run), demande confirmation puis synchro
ops push [org/depot]                             # Controle anti-fuite, diff, commit et push Forge
ops diff [projet|machine]                        # Compare sha256 + droits Niveau 1 (lecture seule)
ops deploy <projet|machine>                      # Lance ops diff puis demande confirmation avant push
ops pull <cible> --only-missing --dry-run        # Simule l'absorption initiale des fichiers absents localement
ops pull <cible> --only-missing                  # Rapatrie les manquants (chiffre les 'vault' en RAM)
ops drift [machine|--only-snapshots]             # Audit 3 couches et generation drift-report.md
ops ssot                                         # Regenere Mermaid + blocs AUTO (100% local)
ops new                                          # Assistant guide 5 etapes (proj-new.bash)
ops vault                                        # NEW_VAULT (create infra/admin), view, edit ou rekey
ops doc                                          # Aide-memoire ou guides de 00_SYSTEM/guides/
```

### Securite integree dans `ops.bash`
* **`ops sync`** : lance toujours `ws-sync.bash --dry-run` avant d'ecrire quoi que ce soit et demande confirmation `[o/N]`.
* **`ops deploy`** : execute `sync-target diff` avant confirmation `[o/N]` pour visualiser les ecarts reels (contenu ou droits) avant d'envoyer.
* **`ops vault`** : propose `NEW_VAULT` en tete de liste pour creer un nouveau coffre chiffre (`infra` ou `admin`) dans `core/infra-ops/` sans jamais ecrire le clair sur disque, et selectionne automatiquement la bonne cle sur les coffres existants.
* **Transfert multi-arguments** : toutes les options apres la sous-commande (`--only-missing`, `--dry-run`, `--only-snapshots`) sont transmises nativement au script sous-jacent.

---

## 3. Moteur Niveau 1 `sync-target.bash` v1.1.0 — Regles critiques `type_source`

`sync-target.bash` lit `core/infra-ops/deployments/deploy-map.csv` (9 colonnes separees par `;`) et resout les cibles SSH via le coffre `targets.vault.csv` (dechiffre uniquement dans `/dev/shm`, `umask 077`).

| `type_source` | Chemin source lu | Comportement `push` | Comportement `pull --only-missing` |
| :---: | :--- | :--- | :--- |
| **`repo`** | `$WORKSPACE_ROOT/<chemin>` | Pousse le code generique tel quel | Rapatrie le fichier s'il est absent localement |
| **`infra`** | `$INFRA_OPS_DIR/<chemin>` | Pousse la config privee **telle quelle** *(a utiliser aussi pour les fichiers Ansible Vault devant rester chiffres sur la cible !)* | Rapatrie le fichier tel quel s'il est absent localement |
| **`vault`** | `$INFRA_OPS_DIR/<chemin>` | **Dechiffre en RAM** (`/dev/shm`), transfere en `umask 077` vers `/dev/shm/.st_$$` et pose atomiquement (`chown`/`chmod`/`mv`) | Lit la cible en RAM et **chiffre directement** en `ansible-vault` (cle `infra`) sans jamais toucher le disque en clair |

> **Point de vigilance cryptographique :** un coffre destine a etre lu par Ansible sur le controleur (ex. `inventory/host_vars/<hote>/vault.yml`) doit **imperativement** etre declare en `type_source = infra` (jamais `vault`), sinon `sync-target` le dechiffrerait en clair sur la cible.

---

## 4. Deploiement sur le poste d'administration

1. Copier les 8 outils d'exploitation (`ops`, `vault-pass-client`, `ws-sync`, `ws-push`, `proj-new`, `sync-target`, `drift-check`) dans `/workspace/core/infra-ops/tools/` et `ssot-gen.bash` + `sanitize-mirror.bash` dans `/workspace/core/smart-cmdb/00_SYSTEM/scripts/` (`sync-drive.bash` va dans `/usr/local/bin/` sur le Runner CI).
2. Dupliquer chaque `*.conf.example` en `*.conf` (jamais suivi en public) et adapter vos chemins locaux (`WORKSPACE_ROOT`, `CRYPTOMATOR_MNT`, etc.).
3. Ajouter l'alias dans `~/.bashrc` :

```bash
alias ops='bash /workspace/core/infra-ops/tools/ops.bash'
```
