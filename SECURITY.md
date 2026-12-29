# Politique de sécurité (`smart-cmdb-kit`)

Ce dépôt fournit l'architecture de référence, les scripts génériques, les rôles Ansible et les modèles documentaires de **Smart CMDB Kit**. Il est conçu selon une approche **Zero-Trust** et **Fail-Closed**.

---

## 1. Garanties de sécurité intégrées

* **Cloisonnement en 4 zones étanches :** aucune donnée personnelle (Zone 1) et aucune configuration privée d'exploitation (`core/infra-ops`, Zone 2) ne sont jamais exportées vers la passerelle IA (Zone 3) ou les dépôts publics (Zone 4).
* **Zéro secret en clair sur disque :**
  * Modèle à **2 clés `ansible-vault`** (`infra` et `admin`, AES-256-CTR + HMAC-SHA256, passphrases aléatoires haute entropie).
  * `vault-pass-client.bash` lit les passphrases à la volée depuis Cryptomator sans jamais copier la clé en RAM (`/dev/shm`) ni sur la partition Workspace.
  * `sync-target.bash` déchiffre les fichiers de type `vault` exclusivement dans `/dev/shm` (`umask 077`, nettoyage garanti par `trap EXIT INT TERM`) et les transfère sur la cible avec permissions strictes avant pose atomique.
* **Moindre privilège sur le contrôleur autonome :**
  * Clone Git strictement en **lecture seule** (`/opt/infra-ops/`, Deploy Key RO, absence du vault documentaire `core/smart-cmdb`).
  * Clé `admin` (API Forge) absente du contrôleur.
  * **Zéro `NOPASSWD: ALL`** : chaque hôte possède un mot de passe `become` unique de 36 caractères chiffré dans `inventory/host_vars/<hote>/vault.yml`, combiné à `timestamp_timeout=0` et à l'enregistrement des sessions `sudo-io` (`sudo.ws` 1.9.x).
* **Durcissement OpenSSH Post-Quantique anti-lockout (`hardening_ssh`) :**
  * Clé publique Ed25519/FIDO2 uniquement, `mlkem768x25519-sha256` + `sntrup761x25519-sha512`, `PerSourcePenalties`, désactivation complète des rebonds.
  * Validation transactionnelle (`sshd -t`, `sshd -T -C`, vérification d'écoute port 22) avec restauration automatique (`rescue:`) en cas d'anomalie.
* **Sas CI/CD *Fail-Closed* (Pipelines A & B) :**
  * Scan `gitleaks` sur tout l'historique Git, blocage des fichiers `.conf`/`.vault.*`/clés, blocage des plages RFC 1918, des blocs chiffrés Vault et du dictionnaire secret `FORBIDDEN_PATTERNS`.
  * Scope Google Drive restreint à `drive.file` uniquement.

---

## 2. Responsabilités de l'utilisateur lors du déploiement

* Ne jamais suivre un fichier `.conf` réel, une clé privée SSH ou un fichier `.vault_pass` dans un dépôt public.
* Ne jamais déclarer un fichier chiffré destiné à rester chiffré sur la cible (ex. `vault.yml` Ansible) en `type_source = vault` dans `deploy-map.csv` (utiliser `type_source = infra`).
* Conserver les passphrases maîtres (`infra` et `admin`) hors Git (gestionnaire de mots de passe + coffre chiffré Zone 1) et planifier la rotation des jetons PAT de la CI.

---

## 3. Signaler une vulnérabilité

Si vous découvrez une faille de sécurité, une contournabilité du sas *Fail-Closed* ou un risque de fuite dans l'un des scripts (`bin/`, `controller/`, `ansible/`, `ci-templates/`) :

1. **Ne créez pas d'issue publique** détaillant l'exploitation.
2. Signalez le problème de manière privée au mainteneur du dépôt en précisant :
   * le fichier et la version concernés (`ops.bash -v`, tag Git) ;
   * le scénario de reproduction minimal ;
   * l'impact estimé et, si possible, un correctif proposé.
