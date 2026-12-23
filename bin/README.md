# Boîte à outils CLI (`bin/`)

Ensemble des 10 scripts Bash autonomes composant le moteur d'exploitation **Smart CMDB Kit**. Chaque script charge sa configuration depuis un fichier `.conf` homonyme placé dans le même répertoire (à initialiser depuis `*.conf.example`).

## Inventaire des outils

| Script | Configuration modèle | Clé Vault | Emplacement cible habituel | Rôle |
| :--- | :--- | :---: | :--- | :--- |
| `ops.bash` | `ops.conf.example` | `infra` / `admin` | `core/infra-ops/tools/` | Cockpit interactif (`fzf` + prévisualisation + fallback Bash) et CLI courte |
| `vault-pass-client.bash` | `vault-pass-client.conf.example` | `infra` / `admin` | `core/infra-ops/tools/` | Passerelle native Ansible (Cryptomator / `/etc/ansible/.vault_pass` / TTY, zéro copie RAM) |
| `ws-sync.bash` | `ws-sync.conf.example` | `admin` | `core/infra-ops/tools/` | Synchronisation API Forgejo -> Workspace local (compatible NTFS) |
| `ws-push.bash` | `ws-push.conf.example` | Aucune | `core/infra-ops/tools/` | Revue `git diff`, pré-contrôle anti-fuite, `ssot-gen` et push groupés |
| `proj-new.bash` | `proj-new.conf.example` | `admin` | `core/infra-ops/tools/` | Création d'un projet en cascade (Forgejo, squelette, `deploy-map.csv`, fiche projet) |
| `sync-target.bash` | `sync-target.conf.example` | `infra` | `core/infra-ops/tools/` | Moteur Niveau 1 (`push` / `pull` / `diff`) over SSH `ControlMaster` |
| `drift-check.bash` | `drift-check.conf.example` | `infra` | `core/infra-ops/tools/` | Audit de dérive 3 couches (fichiers, OS/ports/`systemd`, snapshots 30j) |
| `sync-drive.bash` | `sync-drive.conf.example` | Aucune (CI) | `/usr/local/bin/` (Runner) | Synchronisation `rclone` (`drive.file`) vers Google Docs natifs sans doublons |
| `ssot-gen.bash` | `ssot-gen.conf.example` | Aucune | `core/smart-cmdb/00_SYSTEM/scripts/` | Génération idempotente des diagrammes Mermaid et blocs `AUTO` |
| `sanitize-mirror.bash` | `sanitize-mirror.conf.example` | Aucune (CI) | `core/smart-cmdb/00_SYSTEM/scripts/` | Allowlist IT, filtrage privé, sanitisation 2 couches, `00-INDEX-CMDB` et sas *Fail-Closed* |

## Déploiement sur le poste d'administration

1. Copier les 8 outils d'exploitation dans `/workspace/core/infra-ops/tools/` et `ssot-gen.bash` + `sanitize-mirror.bash` dans `/workspace/core/smart-cmdb/00_SYSTEM/scripts/`.
2. Dupliquer chaque `*.conf.example` en `*.conf` (jamais suivi en public) et adapter vos chemins locaux.
3. Ajouter l'alias dans `~/.bashrc` :
   ```bash
   alias ops='bash /workspace/core/infra-ops/tools/ops.bash'
   ```
