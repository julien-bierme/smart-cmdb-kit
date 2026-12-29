# Modeles de Pipelines CI Forgejo Actions (`ci-templates/`)

Ces deux workflows *Fail-Closed* tournent sur un **Forgejo Runner auto-heberge** (`runs-on: self-hosted`) et orchestrent la sortie controlee des donnees de la Zone 2 vers la Zone 3 (Passerelle IA sanitisee) et la Zone 4 (Vitrine Open-Source).

---

## 1. Vue d'ensemble des deux pipelines

| Modele | Depot cible (`.forgejo/workflows/`) | Declencheurs | Role |
| :--- | :--- | :--- | :--- |
| **`publish-public.yml.example`** *(Pipeline A)* | Tout depot public (`linux/*`, `web/*`, etc.) | Push `main`, `test-*`, tags `v*`, `workflow_dispatch` | Sas Zero-Trust (`gitleaks` sur tout l'historique, interdiction `.conf`/`.vault.*`, regex RFC 1918 / cles privees / Vault, `FORBIDDEN_PATTERNS`), controle qualite (`README.md`, `bash -n`, `shellcheck`, `.conf.example`), puis replication HTTPS GitLab/GitHub + Google Drive `GITHUB_PUBLIC/` |
| **`sync-smart-cmdb.yml.example`** *(Pipeline B)* | `core/smart-cmdb` | Push `main`, `workflow_dispatch` | Allowlist IT stricte + filtrage `<!-- PRIVATE -->` + sanitisation 2 couches + generation `00-INDEX-CMDB` via `sanitize-mirror.bash`, puis synchronisation Google Drive `CMDB/` (+ option miroir GitHub prive) |

---

## 2. Prerequis sur le Forgejo Runner (`self-hosted`)

* Binaires dans le `PATH` : `git`, `bash`, `curl`, `jq`, `rsync`, `gitleaks`, `shellcheck`, `rclone`.
* Script installe en `/usr/local/bin/sync-drive.bash` (**`v1.1.0`** minimum, copie depuis `../bin/sync-drive.bash`) avec `/usr/local/bin/sync-drive.conf`.
* **Synchronisation incrementale SHA-256 :** `sync-drive.bash` v1.1.0 conserve un cache persistant (`~/.cache/sync-drive/`) et n'envoie sur Google Drive que le delta reel (ajouts, modifications, suppressions). En cas de desynchronisation manuelle dans Drive, relancer le workflow via `workflow_dispatch` en cochant **`force_full: true`** (`--force-full`).
* **Portee Google Drive minimale :** configurer le remote `rclone` avec le scope OAuth **`drive.file`** uniquement (le runner ne peut lire ou modifier que les fichiers qu'il a lui-meme crees).

---

## 3. Matrice complete des Secrets et Variables Forgejo

A declarer au niveau de l'organisation Forgejo (ou du depot pour les surcharges) :

### Secrets (`Settings -> Actions -> Secrets`)

| Secret | Pipeline | Description |
| :--- | :---: | :--- |
| `FORBIDDEN_PATTERNS` | A | Liste (1 ligne = 1 chaine) de motifs prives strictement interdits en public (IP publiques, domaines internes, noms d'hotes reels) |
| `GITLAB_PAT` | A | Jeton personnel GitLab (`api`, `write_repository`) |
| `GITHB_PUBLIC_PAT` | A | Fine-grained PAT GitHub pour la creation/replication des depots publics |
| `RCLONE_CONF_GDRIVE` | A + B | Contenu complet de `rclone.conf` (scope `drive.file`) injecte en `umask 077` dans un fichier temporaire |
| `SANITIZE_MAP_PERMANENT` | B | Table de remplacement permanente `ancien=nouveau` (IP publiques, domaines, alias) |
| `SANITIZE_MAP_RFC1918` | B | Table optionnelle d'anonymisation des reseaux RFC 1918 (appliquee si `ANONYMIZE_INTERNAL_TOPOLOGY=true`) |
| `GITHB_PRIVATE_PAT` | B *(opt.)* | PAT GitHub limite au depot prive `smart-cmdb-mirror` |

### Variables (`Settings -> Actions -> Variables`)

| Variable | Pipeline | Defaut | Role |
| :--- | :---: | :---: | :--- |
| `GITLAB_USER` / `GITHUB_USER` | A (+ B) | `your-*-user` | Identifiants de compte cible |
| `SYNC_GITLAB_PUBLIC` | A | `true` | Active/desactive la replication vers GitLab.com |
| `SYNC_GITHB_PUBLIC` | A | `true` | Active/desactive la replication vers GitHub public |
| `SYNC_DRIVE_PUBLIC` | A | `true` | Active/desactive l'export Google Docs `GITHUB_PUBLIC/` |
| `ANONYMIZE_INTERNAL_TOPOLOGY` | B | `true` | Active la couche 2 (`SANITIZE_MAP_RFC1918`) |
| `SYNC_DRIVE_CMDB` | B | `true` | Active/desactive l'export Google Docs `CMDB/` |
| `SYNC_GITHB_PRIVATE` | B | `false` | Active/desactive le miroir GitHub prive |
| `MIRROR_REPO` | B | `smart-cmdb-mirror` | Nom du depot miroir prive GitHub |

---

## 4. Depannage rapide des blocages *Fail-Closed*

* **`[BLOQUE] Secret detecte par gitleaks` :** `gitleaks` analyse **tout l'historique Git**. Si un placeholder a trop d'entropie (ex. chaine aleatoire > 3.5) ou qu'un vrai secret a ete committe par erreur, corriger le fichier (ex. `'<CHANGE_ME>'`), reecrire l'historique local (`git reset --soft` ou `git rebase -i`) et pousser avec `git push --force-with-lease`. Si le secret etait reel et deja sorti, le revoquer immediatement.
* **`[BLOQUE] Fichier prive suivi par Git` :** renommer le fichier en `*.conf.example` ou `*.conf.j2` et verifier `.gitignore`.
* **`[BLOQUE] Reference .conf sans .conf.example` :** tout script `.sh`/`.bash` referencant un `.conf` doit etre accompagne d'au moins un `.conf.example` dans le depot.
* **Desynchronisation visuelle dans Google Drive :** declencher le workflow manuellement (`workflow_dispatch`) avec **`force_full = true`** pour reconstruire le cache SHA-256.
