# Modèle de sécurité Zero-Trust

Ce document détaille les menaces couvertes par **Smart CMDB Kit**, l'architecture de gestion des secrets et les verrous techniques empêchant toute fuite de données sensibles.

---

## 1. Analyse des menaces et parades

| Menace | Surface exposée | Parade technique intégrée |
| :--- | :--- | :--- |
| **Fuite de secret ou d'IP privée en public** | Push vers GitLab / GitHub public | Séparation physique code générique / `infra-ops` + pré-contrôle local (`ws-push.bash`) + sas CI *Fail-Closed* (`gitleaks`, fichiers privés, regex RFC 1918, dictionnaire `FORBIDDEN_PATTERNS`). |
| **Compromission d'une machine cible** | Serveur exposé ou VM applicative | Zéro dépôt `.git` sur cible, zéro clé d'accès vers Forgejo, zéro passphrase Vault sur cible. Déploiement unidirectionnel en push uniquement. |
| **Compromission du contrôleur autonome (Pi)** | Exécuteur Ansible planifié | Accès **lecture seule** sur Forgejo et accès exclusif à la clé Vault `infra` (jamais à la clé `admin` détenant le jeton d'écriture API Forgejo). |
| **Exfiltration involontaire par un agent IA local** | Harnais IA opérant dans le Workspace | Aucun fichier `.vault_pass` dans le Workspace, secrets chiffrés au repos (`ansible-vault`), Zone 1 (Cryptomator / documents perso) hors périmètre. |
| **Exposition de notes personnelles vers une IA cloud** | Passerelle Google Drive / GitHub privé | Politique *Default-Deny* (Allowlist IT stricte), exclusion `visibility: private`, purge des blocs `<!-- PRIVATE -->`, sanitisation 2 couches + contrôle *Fail-Closed*. |
| **Fuite de secret sur disque partagé NTFS** | Partition partagée Windows / Linux | Aucun fichier déchiffré laissé au repos sur NTFS ; lecture des passphrases à la volée par tube mémoire (`stdout`) sans fichier `.pass` temporaire. |

---

## 2. Architecture `ansible-vault` à 2 clés (`infra` et `admin`)

L'ensemble des fichiers chiffrés repose sur le format standard **Ansible Vault (AES-256-CTR + HMAC-SHA256)** avec des passphrases aléatoires de 64 caractères (entropie > 256 bits) sauvegardées hors Git (gestionnaire de mots de passe + coffre Cryptomator).

Afin d'éviter à la fois la multiplication ingérable des mots de passe et le partage d'un secret unique trop puissant, **deux clés suffisent pour toute l'infrastructure** :

| Clé | Périmètre chiffré | Disponible sur Poste Admin | Disponible sur Contrôleur autonome |
| :--- | :--- | :---: | :---: |
| **`infra`** | Table des cibles SSH (`targets.vault.csv`), secrets applicatifs de prod (`secrets.vault.env`), snapshots GUI chiffrés (`snapshots/`) | Oui (via Cryptomator monté à la demande) | Oui (`/etc/ansible/.vault_pass`, `chmod 400`) |
| **`admin`** | Jeton API d'écriture Forgejo (`forgejo-api.vault.env` pour `ws-sync` et `proj-new`) | Oui (via Cryptomator monté à la demande) | **Non** (principe de moindre privilège) |

---

## 3. Résolution du verrou FUSE Cryptomator (`vault-pass-client.bash`)

Sur Linux, Ansible détermine si un fichier passé à `--vault-password-file` est un fichier texte ou un script en inspectant le bit exécutable (`+x`) retourné par `stat()`. Or un volume Cryptomator monté en FUSE sans permissions Unix expose tous ses fichiers en `0777` : Ansible tente alors d'exécuter le fichier texte brut et échoue (`Errno 8`).

La passerelle **`vault-pass-client.bash`** résout ce blocage proprement, **sans créer aucune copie de mot de passe dans `/dev/shm` ni sur NTFS** :
1. Sur le contrôleur autonome (ext4), elle renvoie directement le contenu de `/etc/ansible/.vault_pass` sur `stdout`.
2. Sur le poste d'administration, si le volume Cryptomator est monté, elle lit directement `infra.pass` ou `admin.pass` sur `stdout` (en supprimant d'éventuels `\r` Windows).
3. Si Cryptomator est verrouillé, elle bascule proprement sur une saisie silencieuse via `/dev/tty` sans rien écrire sur disque.
4. Elle filtre l'argument `--vault-id default` injecté automatiquement par Ansible lorsqu'un nom de script se termine par `-client`.

---

## 4. Sas *Fail-Closed* et sanitisation en 4 couches (Forgejo CI)

### A. Durcissement du Runner CI
* **Clonage loopback local :** les workflows récupèrent les dépôts privés directement sur la boucle locale de Forgejo (`http://127.0.0.1:<port>`) avec le jeton éphémère de job, contournant les portails SSO sans affaiblir l'authentification externe.
* **Transport HTTPS uniquement (`TCP/443`) :** aucune clé SSH sortante vers Internet n'est stockée sur le Runner. Les jetons PAT sont injectés uniquement en mémoire via `git -c http.extraheader=...` (jamais écrits dans `.git/config` ni dans les logs).
* **Moindre privilège Google Drive :** `rclone` utilise exclusivement le scope OAuth2 **`drive.file`**, qui empêche techniquement le Runner de lire, lister ou modifier tout autre fichier du compte Drive personnel en dehors des dossiers qu'il crée (`CMDB/` et `GITHUB_PUBLIC/`).

### B. Pipeline A (Projets publics — blocage avant création API)
La création automatique des dépôts distants et le push HTTPS ne s'exécutent **qu'après validation complète** de quatre contrôles bloquants :
1. Analyse `gitleaks` sur tout l'historique Git.
2. Rejet de tout fichier sensible suivi par Git (`.conf`, `*.vault.*`, `secrets.env`, clés SSH).
3. Rejet de toute IP privée RFC 1918, en-tête de clé privée PEM ou bloc chiffré Ansible Vault.
4. Rejet insensible à la casse de toute chaîne du secret d'organisation `FORBIDDEN_PATTERNS` (IP publiques réelles, domaines privés, chemins locaux).

### C. Pipeline B (Miroir IA — sanitisation déterministe réversible)
1. **Allowlist stricte (*Default-Deny*) :** seuls les chemins IT déclarés dans `sanitize-mirror.conf` entrent dans le répertoire de staging.
2. **Filtrage fin :** suppression des fichiers portant `visibility: private` dans leur frontmatter YAML et purge des blocs `<!-- PRIVATE --> ... <!-- /PRIVATE -->`.
3. **Substitutions en 2 couches (contenu + noms de fichiers) :**
   * *Couche 1 permanente :* IP publiques, identifiants cloud, noms de domaines privés, noms propres et noms d'hôtes sensibles remplacés par jetons/alias neutres (`site-a`, `oci-websrv`, `<IP_PUB_SITE_A>`).
   * *Couche 2 débrayable (`ANONYMIZE_INTERNAL_TOPOLOGY=true|false`) :* traduction déterministe des préfixes privés RFC 1918 vers la plage neutre de benchmark RFC 2544 (`198.18.0.0/15`), conservant les numéros de VLAN et d'hôtes pour le dépannage.
4. **Garde-fou final *Fail-Closed* :** exécution de `gitleaks` et vérification qu'aucune clé source du dictionnaire permanent (ni aucune IP RFC 1918 si la Couche 2 est active) ne subsiste dans le staging ni dans `00-INDEX-CMDB.md`.

---

## 5. Posture SSH (mode strict)

* Les outils Niveau 1 (`sync-target.bash`, `drift-check.bash`) n'injectent aucun `ssh-agent` persistant et ne stockent aucune passphrase SSH.
* Pour éviter la ressaisie répétée fichier par fichier lors d'un déploiement multi-fichiers sur une même cible, `sync-target.bash` ouvre un socket SSH `ControlMaster` éphémère en RAM (`ControlPersist=60s`) fermé automatiquement par `trap` en fin d'exécution.
