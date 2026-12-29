# Pipelines Forgejo CI, passerelle Drive et dépannage (`v2.0.0`)

Les deux workflows de `ci-templates/` tournent sur un **Forgejo Runner auto-hébergé** (`runs-on: self-hosted`) hébergé auprès de la forge privée (`forge-hq`). Tous les flux sortants vers Internet transitent exclusivement en **HTTPS (`TCP/443`)** (zéro SSH sortant vers GitLab ou GitHub).

---

## 1. Pipeline A : Publication Open-Source *Fail-Closed* (`publish-public.yml`)

Déclenché à chaque push sur `main`, branche `test-*`, tag `v*` ou exécution manuelle (`workflow_dispatch`, option `force_full`) sur tout dépôt public (`linux/*`, `web/*`, etc.) :

1. **Checkout loopback :** récupération rapide du commit depuis `http://127.0.0.1:6000` avec `GITHUB_TOKEN` éphémère.
2. **Sas de sécurité bloquant (*Fail-Closed*) :**
   * `gitleaks detect --source . --redact --verbose` sur **l'intégralité de l'historique Git**.
   * Interdiction de tout fichier privé suivi par Git (`.conf`, `.vault.*`, `secrets.env`, `.vault_pass`, clés SSH).
   * Filtre regex bloquant toute adresse RFC 1918, tout en-tête de clé privée PEM et tout en-tête chiffré Ansible Vault.
   * Filtre dictionnaire secret `FORBIDDEN_PATTERNS` (IP publiques, domaines privés, noms d'hôtes réels, chemins locaux).
3. **Contrôle qualité minimal :** présence de `README.md` non vide, `bash -n` et `shellcheck --severity=error` sur chaque `.sh`/`.bash`, présence obligatoire d'un `.conf.example` si un script référence un `.conf`.
4. **Création API + double réplication HTTPS** *(sur `main` et tags `v*` uniquement, désactivables par variables)* :
   * Vérifie l'existence du dépôt sur **GitLab.com** (`SYNC_GITLAB_PUBLIC`) et **GitHub public** (`SYNC_GITHB_PUBLIC`), crée le dépôt en visibilité `public` si `HTTP 404`, puis pousse la branche `main` et les tags via `Authorization: Basic` éphémère.
5. **Export Google Drive `GITHUB_PUBLIC/<projet>/`** *(si `SYNC_DRIVE_PUBLIC=true`)* :
   * Appelle `/usr/local/bin/sync-drive.bash --mode public` (`v1.1.0`, incrémental SHA-256) pour convertir les fichiers en Google Docs natifs préfixés `<projet>--<fichier>` et générer `00-INDEX-<projet>`.

---

## 2. Pipeline B : Miroir Smart CMDB sanitisé (`sync-smart-cmdb.yml`)

Déclenché sur `main` (ou `workflow_dispatch` avec `force_full`) du dépôt `core/smart-cmdb` :

1. **Allowlist IT stricte (`bin/sanitize-mirror.bash`) :**
   * Inclus : `AGENTS_GEMINI.md`, `00_SYSTEM/normes-code-doc.md`, `00_SYSTEM/templates/it/`, les 6 procédures IT de `00_SYSTEM/skills-process/`, `10_INFRA_DATA/`, `20_INFRA_DOCS/` et `30_PROJETS/it/`.
   * Exclus par défaut : `01_INBOX/`, `30_PROJETS/vie/`, `40_CASQUETTES/`, `50_GARDEN/`, `60_RESSOURCES/`, `90_ARCHIVE/`, les templates `vie/`, les 3 procédures locales et tout `core/infra-ops/`.
2. **Filtrage fin :** suppression de toute note portant `visibility: private` dans son YAML et suppression de tous les blocs `<!-- PRIVATE --> ... <!-- /PRIVATE -->`.
3. **Sanitisation 2 couches :**
   * *Couche 1 (permanente) :* `SANITIZE_MAP_PERMANENT` (IP publiques, identifiants cloud, domaines, emails).
   * *Couche 2 (débrayable via `ANONYMIZE_INTERNAL_TOPOLOGY=true|false`) :* `SANITIZE_MAP_RFC1918` (anonymisation déterministe des sous-réseaux internes et noms de sites).
4. **Génération `00-INDEX-CMDB` + contrôle *Fail-Closed* :** construit l'index léger (titre Drive, chemin CMDB, type, résumé 1 ligne) puis exécute le contrôle bloquant sur l'ensemble du staging avant toute sortie.
5. **Diffusion Zone 3 :**
   * **Google Drive `CMDB/` (`SYNC_DRIVE_CMDB=true`) :** appel de `/usr/local/bin/sync-drive.bash --mode cmdb` (`v1.1.0`, incrémental SHA-256, scope OAuth `drive.file`, conversion `.md`/`.csv` en Google Docs natifs sans doublon).
   * **Option GitHub privé (`SYNC_GITHB_PRIVATE=false` par défaut) :** synchronisation `rsync --delete` vers `smart-cmdb-mirror` via `GITHB_PRIVATE_PAT` dédié.

---

## 3. Installation du Runner et de `sync-drive.bash` v1.1.0

```bash
# Sur le serveur hebergeant le Forgejo Runner (en root)
apt update && apt install -y git curl jq rsync shellcheck rclone
# Installer egalement le binaire gitleaks dans /usr/local/bin/

cp bin/sync-drive.bash /usr/local/bin/sync-drive.bash
cp bin/sync-drive.conf.example /usr/local/bin/sync-drive.conf
chmod 0755 /usr/local/bin/sync-drive.bash
chmod 0644 /usr/local/bin/sync-drive.conf
```

### Configuration OAuth `rclone` (scope minimal `drive.file`)
Lors de `rclone config` (sur un poste avec navigateur) :
* Type : `drive` (Google Drive).
* Scope : choisir impérativement **`3` (`drive.file`)** — le Runner ne pourra jamais voir ni altérer vos autres dossiers Google Drive.
* Copier le bloc résultant dans le secret d'organisation Forgejo **`RCLONE_CONF_GDRIVE`** (injecté à la volée en `umask 077` dans un fichier temporaire supprimé en fin de job).

---

## 4. Matrice des Secrets et Variables Forgejo

| Nom | Type | Pipeline | Description |
| :--- | :---: | :---: | :--- |
| `FORBIDDEN_PATTERNS` | Secret | A | Liste (1 ligne = 1 chaîne) de motifs privés interdits en public |
| `GITLAB_PAT` | Secret | A | PAT GitLab (`api`, `write_repository`) |
| `GITHB_PUBLIC_PAT` | Secret | A | PAT GitHub pour la réplication des dépôts publics |
| `RCLONE_CONF_GDRIVE` | Secret | A + B | Configuration `rclone.conf` complète (scope `drive.file`) |
| `SANITIZE_MAP_PERMANENT` | Secret | B | Substitutions permanentes `ancien=nouveau` |
| `SANITIZE_MAP_RFC1918` | Secret | B | Substitutions internes optionnelles `ancien=nouveau` |
| `GITHB_PRIVATE_PAT` | Secret | B *(opt.)* | PAT GitHub limité au seul dépôt `smart-cmdb-mirror` |
| `GITLAB_USER` / `GITHUB_USER` | Variable | A (+ B) | Identifiants de compte cible |
| `SYNC_GITLAB_PUBLIC` / `SYNC_GITHB_PUBLIC` / `SYNC_DRIVE_PUBLIC` | Variable | A | Commutateurs `true` / `false` (défaut `true`) |
| `ANONYMIZE_INTERNAL_TOPOLOGY` | Variable | B | Active la couche 2 d'anonymisation interne (`true` / `false`) |
| `SYNC_DRIVE_CMDB` / `SYNC_GITHB_PRIVATE` | Variable | B | Commutateurs de sortie Zone 3 (`true` / `false`) |

*(Bonne pratique : conserver une copie chiffrée de référence de vos dictionnaires `FORBIDDEN_PATTERNS` et `SANITIZE_MAP_*` dans `core/infra-ops/deployments/forgejo-ci-secrets.vault.yml` avec la clé `infra`.)*

---

## 5. Runbook de diagnostic et rectification des erreurs CI

| Symptôme dans Forgejo Actions | Cause exacte | Action corrective |
| :--- | :--- | :--- |
| **`[BLOQUE] Secret detecte par gitleaks`** sur un commit passé | `gitleaks` scanne **tout l'historique Git** (y compris un placeholder à entropie > 3.5). | Remplacer la valeur par `'<CHANGE_ME>'`, réécrire l'historique local (`git reset --soft` ou `git rebase -i`) et pousser avec `git push --force-with-lease`. Si le secret était réel et déjà publié, le révoquer immédiatement. |
| **`[BLOQUE] Fichier prive suivi par Git`** | Un `.conf`, `.vault.*` ou fichier clé a été ajouté par erreur. | `git rm --cached <fichier>`, renommer en `.conf.example` ou `.conf.j2`, ajouter au `.gitignore` et repousser. |
| **`[BLOQUE] Motif interdit detecte`** | Adresse RFC 1918 ou motif bloqué présent dans un fichier public. | Remplacer par la plage RFC 2544 (`198.18.x.x`) et les hôtes `acme-lab`. |
| **`[BLOQUE] Reference .conf sans .conf.example`** | Un script `.sh`/`.bash` charge un `.conf` sans exemple fourni dans le dépôt. | Ajouter un fichier `<script>.conf.example` commenté. |
| **Fichiers manquants ou désynchronisés dans Google Drive** | Suppression manuelle dans Drive désynchronisée avec le cache SHA-256 de `sync-drive.bash` v1.1.0. | Relancer le workflow via `Actions -> Run workflow` avec **`force_full = true`** (`--force-full`). |
| **`HTTP 401` / `403` sur GitLab ou GitHub** | Jeton PAT expiré ou scope insuffisant. | Renouveler le PAT, mettre à jour le secret dans Forgejo et consigner la nouvelle date d'expiration dans `site-gitlab.md` / `site-github.md`. |
