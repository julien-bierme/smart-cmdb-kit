# Modèle de sécurité Zero-Trust (`v2.0.0`)

Ce document formalise les mécanismes cryptographiques, le cloisonnement des privilèges, le durcissement système (OpenSSH et `sudo`) ainsi que les garde-fous IA et CI/CD mis en œuvre par Smart CMDB Kit.

---

## 1. Modèle de menace et principes directeurs

| Menace adressée | Parade architecturale |
| :--- | :--- |
| **Fuite de secret vers un dépôt public ou une IA** | Séparation en 4 zones, allowlist IT stricte, sanitisation 2 couches, sas bloquant *Fail-Closed* (`gitleaks` + regex + `FORBIDDEN_PATTERNS`). |
| **Compromission d'une machine cible** | Zéro dépôt `.git` sur cible, zéro clé d'accès vers la forge ou le poste admin, aucun secret Vault de la flotte sur cible (seul le fichier final `0600` est posé). |
| **Compromission du contrôleur autonome** | Clone Git **lecture seule** (`/opt/infra-ops/`), absence du vault documentaire, absence de la clé `admin` (API Forge), confinement SSH `from=<IP>` sur cibles. |
| **Élévation abusive ou perte de traçabilité `sudo`** | **Zéro `NOPASSWD: ALL`**, mot de passe `become` unique (36 car.) par hôte chiffré dans `host_vars/<hote>/vault.yml`, `timestamp_timeout=0`, audit `sudo-io` (`sudoreplay`). |
| **Verrouillage SSH lors d'une mise à jour de config** | Rôle `hardening_ssh` transactionnel : sauvegarde préalable, validation `sshd -t`, simulation `sshd -T -C`, gestion `ssh.socket`/`RequiredBy`, contrôle port 22 et rollback `rescue:`. |
| **Exfiltration involontaire par un agent IA local** | Aucun `.vault_pass` dans le Workspace, Cryptomator hors périmètre agent, zéro secret déchiffré au repos sur NTFS, validation humaine obligatoire du `git diff`. |

---

## 2. Modèle à 2 clés `ansible-vault` et zéro copie RAM

### Cryptographie et robustesse
* **Algorithmes :** `AES-256-CTR` + `HMAC-SHA256` (*Encrypt-then-MAC*), dérivation `PBKDF2-HMAC-SHA256`.
* **Entropie :** deux passphrases indépendantes générées aléatoirement sur **64 caractères** (> 256 bits d'entropie), saturant la clé AES-256 et conservant ~128 bits de résistance face à l'algorithme de Grover.

### Séparation stricte des responsabilités

| Clé Vault | Stockage poste admin (Zone 1) | Stockage contrôleur (`ctrl-hq-01`) | Fichiers chiffrés couverts (`core/infra-ops/`) |
| :--- | :--- | :--- | :--- |
| **`infra`** | Cryptomator `infra.pass` (+ gestionnaire MDP) | `/etc/ansible/.vault_pass` (`ansible:ansible`, `chmod 400`) | `deployments/targets.vault.csv`, `deployments/forgejo-ci-secrets.vault.yml`, `configs/*/*/secrets.vault.env`, `configs/*/sudo/*.vault.conf`, `snapshots/*/*.vault.*`, `inventory/host_vars/*/vault.yml` |
| **`admin`** | Cryptomator `admin.pass` (+ gestionnaire MDP) | **Strictement absente** | `deployments/forgejo-api.vault.env` (jeton API d'administration Forge) |

### Lecture à la volée sans copie RAM (`bin/vault-pass-client.bash`)
`vault-pass-client.bash` est passé à `--vault-password-file` par tous les outils (`ops`, `sync-target`, `drift-check`, `ws-sync`, `proj-new`). Selon la variable `OPS_VAULT_KEY` (`infra` ou `admin`) :
1. Sur le contrôleur (et uniquement pour `infra`) : lit `/etc/ansible/.vault_pass`.
2. Sur le poste admin : lit directement le fichier dans le point de montage Cryptomator déverrouillé (`cat`), sans copier la passphrase dans `/dev/shm`.
3. En repli (Cryptomator verrouillé) : demande la passphrase en lecture masquée directement sur `/dev/tty`.

### Règle critique `sync-target.bash` (`type_source`)
* **`type_source = vault` :** déchiffre le secret **uniquement dans `/dev/shm`** (`umask 077`, purgé par `trap EXIT INT TERM`), transfère sur la cible en `umask 077` puis pose atomiquement (`chown`/`chmod`/`mv`). En mode `pull --only-missing`, lit la cible en RAM et chiffre immédiatement en `ansible-vault` sans jamais écrire le clair sur disque.
* **`type_source = infra` :** transfère le fichier tel quel. **Obligatoire** pour tout fichier chiffré qui doit rester chiffré sur la destination.

---

## 3. Durcissement OpenSSH Post-Quantique (`ansible/roles/hardening_ssh/`)

### Baseline cryptographique
* **Authentification :** `AuthenticationMethods publickey`, `PermitRootLogin no`, `PasswordAuthentication no`, `KbdInteractiveAuthentication no`, `StrictModes yes`.
* **Clés :** `ssh-ed25519` et FIDO2 `sk-ssh-ed25519@openssh.com` (`RequiredRSASize 3072` si RSA maintenu pour un cluster hyperviseur).
* **KEX Post-Quantique Hybride :**
  * OpenSSH 9.2+ (`01-zero-trust.conf`) : `sntrup761x25519-sha512@openssh.com,curve25519-sha256`.
  * OpenSSH 9.9+ (`00-local-option-openssh10.conf`, auto-détecté) : `mlkem768x25519-sha256` en priorité + `PerSourcePenalties` avec exemptions (`PerSourcePenaltyExemptList`).
* **Chiffrement & MAC :** `chacha20-poly1305@openssh.com`, `aes256-gcm@openssh.com`, `hmac-sha2-512-etm@openssh.com`, `RekeyLimit 512M 1h`.
* **Surface minimale :** `AddressFamily inet`, `AllowUsers` couplé à IP/CIDR, désactivation complète de tous les forwardings (`X11`, `TCP`, `Agent`, `StreamLocal`, `Tunnel`, `GatewayPorts`), `ChannelTimeout session=10m`, `LogLevel VERBOSE`.

### Anti-lockout transactionnel et piège `ssh.socket` Ubuntu
* **Ordre lexical :** `00-*` (surcharges globales prioritaires) → `01-zero-trust.conf` → `90-local-match-*.conf` (blocs `Match` toujours en fin de chargement).
* **Validation globale :** `sshd -t` sur l'ensemble assemblé, suivi de `sshd -T -C "user=ansible,addr=<IP>,host=controller"` vérifiant que `pubkeyauthentication yes` reste actif et que `ansible` n'est pas exclu.
* **Piège Ubuntu 24.04+/26.04 (`RequiredBy=ssh.service`) :** masquer `ssh.socket` avant de le désactiver laisse un lien orphelin `/etc/systemd/system/ssh.service.requires/ssh.socket` qui empêche `ssh.service` de démarrer. Le rôle exécute donc strictement : `disabled` + `stopped` → suppression de `.requires/ssh.socket` → `masked: true` + `daemon_reload` → `ssh.service` `enabled` + `started` → vérification `ss -tlnH '( sport = :22 )'`. En cas d'échec, `rescue:` restaure les anciens `.conf` et rétablit l'écoute port 22.

---

## 4. Durcissement `sudo` et traçabilité (`controller/sudo/`)

* **Zéro `NOPASSWD: ALL` :** chaque hôte possède un mot de passe unique de 36 caractères chiffré dans `inventory/host_vars/<hote>/vault.yml`.
* **`timestamp_timeout=0` :** aucune mise en cache du ticket `sudo` entre deux commandes.
* **Audit complet `sudo-io` :** `Defaults:ansible log_input, log_output` + `syslog=authpriv` (sessions rejouables avec `sudoreplay -l`).
* **Standardisation `sudo.ws` sur Ubuntu 25.10+/26.04 :** `sudo-rs` (installé par défaut) rejette `log_input`/`log_output` et altère l'invite `-p`, provoquant un timeout Ansible `become`. `bootstrap.yml` et `daily-maintenance.yml` basculent automatiquement vers `/usr/bin/sudo.ws` (`update-alternatives --set sudo /usr/bin/sudo.ws`).
* **Confinement `authorized_keys` :** la clé Ed25519 du compte `ansible` est restreinte sur chaque cible par `restrict,pty,from="<IP_CONTROLEUR>/32",no-agent-forwarding,no-port-forwarding,no-X11-forwarding`.

---

## 5. Sécurité de la passerelle IA et des pipelines CI

* **Pipeline A (Zone 4 publique) :** scan `gitleaks` sur tout l'historique Git, blocage des fichiers privés (`.conf`, `.vault.*`, clés), blocage des plages RFC 1918, des en-têtes de clés privées PEM, des en-têtes chiffrés Ansible Vault et du dictionnaire secret `FORBIDDEN_PATTERNS`. Tout échec interrompt le job avant toute création ou réplication distante.
* **Pipeline B (Zone 3 IA) :** allowlist IT stricte (tout le périmètre Vie/Inbox/Garden/Ressources/Archives et `core/infra-ops/` est exclu par défaut), exclusion des notes `visibility: private`, suppression des blocs `<!-- PRIVATE -->`, anonymisation 2 couches (`SANITIZE_MAP_PERMANENT` + `SANITIZE_MAP_RFC1918` pilotable par `ANONYMIZE_INTERNAL_TOPOLOGY`), puis garde-fou *Fail-Closed* avant upload Google Drive en scope minimal **`drive.file`**.
* **Reprise sur sinistre :** `ansible-vault` ne dépend d'aucun HSM ou serveur de secrets. Une sauvegarde des dépôts + les 2 passphrases (Zone 1) suffisent pour restaurer 100 % de l'infrastructure sur n'importe quel Linux.
