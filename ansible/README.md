# Automatisation Niveau 2 (`ansible/`)

Socle Ansible Zero-Trust complet pour standardiser, durcir, sonder et maintenir un parc Linux multi-sites (Debian 12/13, Proxmox VE 8/9, Ubuntu Server 24.04/26.04) **sans `NOPASSWD: ALL`**, à partir d'un contrôleur autonome (voir `../controller/`).

---

## 1. Inventaire complet des playbooks et rôles

### Playbooks (`ansible/playbooks/`)

| Playbook | Cible par défaut | Tags disponibles | Rôle |
| :--- | :--- | :--- | :--- |
| **`bootstrap.yml`** | `ansible_actifs` *(utiliser `--limit <hote>`)* | `timezone`, `packages`, `sudo`, `baseline_shell`, `hardening_ssh` | Standardisation complète d'un nouvel hôte Linux (horloge `Europe/Paris`, 9 paquets de base, bascule `sudo-rs` → `sudo.ws`, `/etc/sudoers.d/ansible` + `sudo-io`, `baseline_shell` v2 et `hardening_ssh`). |
| **`baseline-shell.yml`** | `ansible_actifs` | — | Déploie le rôle `baseline_shell` v2 (`/etc/bashrc.d/`, `/etc/profile.d/`, `/etc/vim/vimrc.local`, `/usr/local/lib/sh/`). |
| **`hardening-ssh.yml`** | `ansible_actifs` | `ssh`, `check`, `cleanup`, `systemd` | Déploie le rôle `hardening_ssh` : OpenSSH Post-Quantique, gestion `ssh.socket`/`RequiredBy`, garde-fous `sshd -t` + `sshd -T -C` + `ss -tlnH` et **rollback transactionnel automatique**. |
| **`daily-maintenance.yml`** | `ansible_actifs` (`serial: 4`) | `prebackup`, `upgrade`, `postcheck`, `report` | Pré-sauvegardes (`yunohost-backup`, `pve-snapshot` ZFS purge > 7j), mises à jour APT `safe` non interactives (`force-confold`), garde-fous post-MAJ (`sudo.ws`, `ssh.socket`), détection reboot et rapport Markdown `/var/log/infra-ops/maintenance-report.md`. |
| **`drift-probe.yml`** | `ansible_actifs` | — | Sonde Couche 2 lecture seule appelée par `controller/drift-controller.bash` : collecte OS (`PRETTY_NAME`), ports non-loopback (`ss -tulnH`) et services `systemctl --failed` vers `DRIFT_OUT_DIR` (`/dev/shm`). |

### Modèles d'inventaire et configuration (`ansible/ansible.cfg.example` et `ansible/inventory/`)

* **`ansible.cfg.example`** : `vault_password_file = /etc/ansible/.vault_pass`, `host_key_checking = True`, `become = False` par défaut (moindre privilège sur les commandes ad-hoc), `pipelining = True`, `ControlMaster=auto`.
* **`inventory/hosts.yml.example`** : topologie multi-sites `acme-lab` (RFC 2544 `198.18.x.x`) avec groupe maître `ansible_actifs` et sous-groupes fonctionnels (`pve_nodes`, `soc_stack`, `cloud_wg`, `cloud_public`).
* **`inventory/group_vars/*.yml.example`** : surcharges par profil (`all/vars.yml`, `site_cloud.yml`, `cloud_wg.yml`, `soc_stack.yml`).
* **`inventory/host_vars/<hote>/vault.yml.example`** : coffre chiffré par hôte contenant un mot de passe `ansible_become_password` unique de 36 caractères (zéro `NOPASSWD: ALL`).

---

## 2. Rôle `hardening_ssh` : durcissement OpenSSH anti-lockout

### Ordre lexical et cryptographie Post-Quantique
OpenSSH évalue `/etc/ssh/sshd_config.d/*.conf` par ordre alphabétique (*first match wins* sur les directives scalaires ; un bloc `Match` reste actif jusqu'au prochain `Match`) :
1. **`00-local-option-openssh10.conf`** *(déployé automatiquement si OpenSSH ≥ 9.9)* : place `mlkem768x25519-sha256` en tête de `KexAlgorithms` et active `PerSourcePenalties` avec `PerSourcePenaltyExemptList`.
2. **`01-zero-trust.conf`** *(tous les hôtes OpenSSH 9.2+)* : clé publique seule (`ssh-ed25519` / FIDO2), `sntrup761x25519-sha512`, `chacha20-poly1305` + `aes256-gcm`, `hmac-sha2-512-etm`, zéro forwarding, `AddressFamily inet`, `AllowUsers` / `DenyUsers` / `ListenAddress` paramétrables.
3. **`90-local-match-ansible.conf`** *(si `HARDENING_SSH_ENABLE_LAN_ANSIBLE_MATCH: true`)* : autorise `ansible` depuis `HARDENING_SSH_ANSIBLE_IP` avec `MaxSessions 10` (multiplexage `ControlMaster`).
4. **`HARDENING_SSH_EXTRA_FILES`** : liste optionnelle `{src, dest}` pour ajouter des surcharges propres à un rôle (ex. cluster Proxmox VE `Match User root` inter-nœuds, comptes confinés `ForceCommand`).

### Mécanisme transactionnel anti-lockout (`block / rescue / always`)
Avant toute écriture, le rôle sauvegarde `/etc/ssh/sshd_config.d/` dans `/tmp/.ansible_sshd_backup` (`0700`) et mémorise l'état initial de `ssh.socket`. Dans le bloc `block:` :
1. Garantit `/run/sshd` (`0755`) avant toute validation.
2. Déploie les drop-ins et purge `HARDENING_SSH_OBSOLETE_FILES`.
3. Exécute `/usr/sbin/sshd -t` sur la configuration **globale assemblée**.
4. Simule une connexion du contrôleur via `/usr/sbin/sshd -T -C user=ansible,addr=<IP>,host=controller` pour vérifier que `pubkeyauthentication yes` est actif et que `ansible` n'est ni bloqué par `DenyUsers` ni exclu d'`AllowUsers`.
5. Libère proprement `ssh.socket` sur Ubuntu (voir section 4 ci-dessous), recharge/redémarre `ssh.service`, puis vérifie `ss -tlnH '( sport = :22 )'`.
6. En cas d'échec à n'importe quelle étape, `rescue:` restaure les anciens `.conf`, recrée `/run/sshd`, redémarre `ssh.service` (ou réactive `ssh.socket` en repli si actif à l'origine) et bloque la poursuite sans jamais couper l'accès SSH.

### Variables clés (`roles/hardening_ssh/defaults/main.yml`)

| Variable | Défaut | Usage |
| :--- | :--- | :--- |
| `HARDENING_SSH_ADMIN_ALLOW` | `[]` | Liste `AllowUsers` globale (ex. `["admin@198.18.30.0/24"]`). |
| `HARDENING_SSH_DENY_USERS` | `[]` | Comptes explicitement bloqués (ex. `["cloud-default"]`). |
| `HARDENING_SSH_LISTEN_ADDRESS` | `""` | IP d'écoute exclusive (ex. IP VPN WireGuard). |
| `HARDENING_SSH_SYSTEMD_AFTER_UNIT` | `""` | Crée `/etc/systemd/system/ssh.service.d/after-vpn.conf` (`After=`/`Wants=`). |
| `HARDENING_SSH_DISABLE_SOCKET` | `true` | Désactive, purge `.requires/ssh.socket` et masque `ssh.socket` sur Ubuntu. |
| `HARDENING_SSH_EXTRA_FILES` | `[]` | Drop-ins additionnels `{src, dest}` spécifiques à un groupe/hôte. |
| `HARDENING_SSH_OBSOLETE_FILES` | `[]` | Anciens fichiers `.conf` à supprimer proprement. |
| `HARDENING_SSH_SELF_CHECK_ADDR` | `HARDENING_SSH_ANSIBLE_IP` | IP source simulée par `sshd -T -C` (`""` sur le contrôleur local). |

---

## 3. Rôle `baseline_shell` v2 : terminal, Vim et bibliothèque POSIX/Bash

Tous les fichiers sont déployés au niveau système (`root` inclus) avec validation syntaxique (`bash -n` / `sh -n`) avant écriture et injection `blockinfile` (`# BEGIN INFRA SHELL`) dans `/etc/skel/.bashrc` et tous les `~/.bashrc` existants.

| Chemin cible | Droits | Géré par Ansible | Rôle |
| :--- | :---: | :---: | :--- |
| `/etc/bashrc.d/00-common.bashrc` | `0644` | Oui (`template`) | `PS1` dynamique (`[ERR:X]`, `[BG:N]`, `[PROMPT_ENV]`, branche Git), historique (`HISTSIZE=0` pour `BASELINE_SHELL_NOHIST_USERS`), Readline, alerte `systemctl --failed` à la connexion SSH |
| `/etc/bashrc.d/10-aliases.bashrc` | `0644` | Oui | Alias, fonctions interactives et aide dynamique `ahelp` (`ahelp [filtre]`, `ahelp -v`, `ahelp -l`) |
| `/etc/bashrc.d/90-local.bashrc` | `0644` | Init (`force: false`) | Surcharges de session propres à la machine |
| `/etc/bashrc.d/99-local-aliases.bashrc` | `0644` | Init (`force: false`) | Alias et fonctions locales (auto-indexés par `ahelp`) |
| `/etc/profile.d/99-infra-shell.sh` | `0644` | Oui | Exporte `SH_LIB` et filet de sécurité pour les comptes sans `~/.bashrc` |
| `/etc/vim/vimrc.local` | `0644` | Oui | Vim unifié (2 espaces, `noautoindent`, repère 80 col., yank presse-papiers OSC 52) |
| `/usr/local/lib/sh/common.sh` | `0755` | Oui | Bibliothèque 100 % POSIX `/bin/sh` (`sysexits`, logs, contrôles, verrous) |
| `/usr/local/lib/sh/common-bash.bash` | `0755` | Oui | Extensions `/bin/bash` chargées automatiquement (`FN_STRICT_MODE`, `flock`, tableaux, `/dev/tcp`) |
| `/usr/local/lib/sh/common-local.sh` / `-bash.bash` | `0755` | Init (`force: false`) | Extensions locales préservées lors des mises à jour |

---

## 4. Retours d'expérience critiques Ubuntu 24.04+ / 26.04 (intégrés dans les playbooks)

1. **`sudo-rs` vs `sudo.ws` (Ubuntu 25.10+ / 26.04) :** `sudo-rs` (priorité `50` par défaut) rejette `log_input, log_output` et réécrit le prompt `-p` (`[sudo: <PROMPT>] Password:`), provoquant un `Timeout (12s) waiting for privilege escalation prompt` dans Ansible. `bootstrap.yml` et `daily-maintenance.yml` détectent automatiquement `sudo-rs` et basculent sur `/usr/bin/sudo.ws` (`update-alternatives --set sudo /usr/bin/sudo.ws`).
2. **`ssh.socket` et `RequiredBy=ssh.service` (Ubuntu 24.04+ / 26.04) :** `ssh.socket` force l'écoute sur `0.0.0.0:22` / `[::]:22`, provoque l'échec de `systemctl reload ssh.service` (supprimant `/run/sshd`) et laisse un lien orphelin `/etc/systemd/system/ssh.service.requires/ssh.socket` si `masked: true` est appliqué avant `enabled: false`. Le rôle `hardening_ssh` séquence donc strictement : `disabled` + `stopped` → suppression du lien `.requires/ssh.socket` → `masked: true` + `daemon_reload` → `ssh.service` `enabled` + `started`.

---

## 5. Exécution et commandes de validation

```bash
# 1. Valider la syntaxe de tous les playbooks
for PB in baseline-shell.yml hardening-ssh.yml bootstrap.yml daily-maintenance.yml drift-probe.yml
do
  ansible-playbook -i inventory/hosts.yml "ansible/playbooks/$PB" --syntax-check
done

# 2. Initialiser un nouvel hote de bout en bout (simulation puis application)
ansible-playbook -i inventory/hosts.yml ansible/playbooks/bootstrap.yml --limit cloud-web-01 --check --diff
ansible-playbook -i inventory/hosts.yml ansible/playbooks/bootstrap.yml --limit cloud-web-01

# 3. Durcir OpenSSH sur tout le parc puis verifier l'idempotence (changed=0)
ansible-playbook -i inventory/hosts.yml ansible/playbooks/hardening-ssh.yml --check --diff
ansible-playbook -i inventory/hosts.yml ansible/playbooks/hardening-ssh.yml
ansible-playbook -i inventory/hosts.yml ansible/playbooks/hardening-ssh.yml

# 4. Audit des mises a jour APT sans rien modifier, puis cycle complet
ansible-playbook -i inventory/hosts.yml ansible/playbooks/daily-maintenance.yml \
  -e "MAINT_PRE_BACKUP=false MAINT_APPLY_UPGRADES=false"
ansible-playbook -i inventory/hosts.yml ansible/playbooks/daily-maintenance.yml
cat /var/log/infra-ops/maintenance-report.md
```
