# Installation du contrôleur autonome et enrôlement Ansible (`v2.0.0`)

Ce guide couvre de bout en bout la mise en service du **contrôleur autonome Niveau 2** (`ctrl-hq-01`, `198.18.10.5` dans `acme-lab`), l'enrôlement Zero-Trust de chaque machine cible Linux et l'exploitation des 5 playbooks du socle.

---

## 1. Architecture du contrôleur autonome (`ctrl-hq-01`)

* **Hôte recommandé :** SBC ou mini-PC Linux basse consommation (Debian 12/13) allumé 24/7 sur un VLAN d'administration dédié.
* **Clone Git en lecture seule strict :** `/opt/infra-ops/` appartient à `ansible:ansible`, mis à jour chaque heure par `infra-ops-pull.timer` via une **Deploy Key RO** (aucune capacité de `git push`).
* **Moindre privilège :** `core/smart-cmdb` n'est pas cloné sur le contrôleur et la clé Vault **`admin`** n'y est jamais déposée. Seule la clé **`infra`** réside dans `/etc/ansible/.vault_pass` (`chmod 400`).
* **Équipements strictement exclus :** les pare-feux GUI (`fw-hq-01`) ne sont jamais ajoutés dans `inventory/hosts.yml` (Niveau 3 uniquement).

---

## 2. Mise en service du contrôleur (4 étapes)

### Étape 1 — Paquets, compte `ansible` et clés SSH
```bash
# En root sur ctrl-hq-01
apt update && apt install -y ansible-core git rsync jq sudo

useradd -m -s /bin/bash -c "Ansible Controller" ansible
passwd ansible   # Mot de passe aleatoire unique (36 car.)

# Generer la cle sortante vers cibles et la Deploy Key RO vers Forgejo
sudo -u ansible ssh-keygen -t ed25519 -f /home/ansible/.ssh/id_ed25519 -N ""
sudo -u ansible ssh-keygen -t ed25519 -f /home/ansible/.ssh/id_ed25519_infra_ro -N ""
```

Configurez `/home/ansible/.ssh/config` (`chmod 600`) pour pointer `forge-ro` vers `198.18.20.10` avec `IdentityFile ~/.ssh/id_ed25519_infra_ro`, ajoutez `id_ed25519_infra_ro.pub` comme **Deploy Key en lecture seule** sur `core/infra-ops` dans Forgejo, puis clonez :

```bash
mkdir -p /opt/infra-ops /var/log/infra-ops /etc/ansible
chown ansible:ansible /opt/infra-ops /var/log/infra-ops
sudo -u ansible git clone git@forge-ro:core/infra-ops.git /opt/infra-ops
```

### Étape 2 — Clé Vault `infra` et règle `sudoers` Zero-Trust
```bash
# Poser uniquement la passphrase 'infra' dans /etc/ansible/.vault_pass
install -m 0400 -o ansible -g ansible /dev/null /etc/ansible/.vault_pass
# Editer /etc/ansible/.vault_pass (une seule ligne, sans espace superflu)

# Regle sudo Zero NOPASSWD + sudo-io + timestamp_timeout=0
cp controller/sudo/ansible.sudoers.example /etc/sudoers.d/ansible
chmod 0440 /etc/sudoers.d/ansible
visudo -cf /etc/sudoers.d/ansible
mkdir -p /var/log/sudo-io && chmod 0750 /var/log/sudo-io
```

### Étape 3 — Déployer `infra-ops-pull` et `drift-controller` + timers `systemd`
```bash
cp controller/infra-ops-pull.bash controller/drift-controller.bash /usr/local/sbin/
cp controller/infra-ops-pull.conf.example /usr/local/sbin/infra-ops-pull.conf
cp controller/drift-controller.conf.example /usr/local/sbin/drift-controller.conf

chmod 0750 /usr/local/sbin/infra-ops-pull.bash /usr/local/sbin/drift-controller.bash
chmod 0640 /usr/local/sbin/infra-ops-pull.conf /usr/local/sbin/drift-controller.conf
chown root:ansible /usr/local/sbin/infra-ops-pull.* /usr/local/sbin/drift-controller.*

# Adapter FORGE_HOST dans /usr/local/sbin/infra-ops-pull.conf puis activer systemd
cp controller/systemd/infra-ops-pull.* controller/systemd/drift-controller.* /etc/systemd/system/
chmod 0644 /etc/systemd/system/infra-ops-pull.* /etc/systemd/system/drift-controller.*
systemctl daemon-reload
systemctl enable --now infra-ops-pull.timer drift-controller.timer
```

### Étape 4 — Vérifier les deux timers
```bash
sudo systemctl start infra-ops-pull.service
journalctl -u infra-ops-pull.service -n 15 --no-pager

sudo systemctl start drift-controller.service
cat /var/log/infra-ops/drift-report.md
```

---

## 3. Enrôlement Zero-Trust d'une nouvelle machine cible Linux

### A. Sur le poste admin (`ws-admin-01`) : générer le coffre `vault.yml`
```bash
# Generer un mot de passe unique de 36 caracteres (a archiver dans le gestionnaire MDP)
openssl rand -base64 48 | tr -dc 'A-Za-z0-9@#%+=_' | head -c 36 ; echo

# Creer inventory/host_vars/<short_name>/vault.yml via 'ops vault' -> NEW_VAULT -> infra
# Contenu exact :
# ---
# ansible_become_password: '<CHANGE_ME>'
```

### B. Sur la machine cible (en `root`) : `sudo.ws`, compte `ansible` et clé confinée
```bash
apt update && apt install -y sudo python3

# Indispensable sur Ubuntu 25.10+ / 26.04 : basculer sudo-rs -> sudo.ws 1.9.x
if [ -x /usr/bin/sudo.ws ] && sudo --version | head -n 1 | grep -qi 'sudo-rs'
then
  update-alternatives --set sudo /usr/bin/sudo.ws
fi
sudo --version | head -n 1

# Creer le compte ansible avec son mot de passe unique (ne jamais faire passwd -l)
useradd -m -s /bin/bash -c "Ansible Service Account" ansible
passwd ansible
passwd -S ansible   # Attendu : P

# Poser la cle publique de ctrl-hq-01 avec confinement par IP source
mkdir -p /home/ansible/.ssh
cat << 'EOF_KEY' > /home/ansible/.ssh/authorized_keys
restrict,pty,from="198.18.10.5/32",no-agent-forwarding,no-port-forwarding,no-X11-forwarding <CLE_PUBLIQUE_ED25519_CONTROLEUR>
EOF_KEY
chown -R ansible:ansible /home/ansible/.ssh
chmod 750 /home/ansible && chmod 700 /home/ansible/.ssh && chmod 600 /home/ansible/.ssh/authorized_keys

# Regle sudoers Zero NOPASSWD + sudo-io
cat << 'EOF_SUDO' > /etc/sudoers.d/ansible
Defaults:ansible log_input, log_output
Defaults:ansible syslog=authpriv
Defaults:ansible timestamp_timeout=0
ansible ALL=(ALL:ALL) ALL
EOF_SUDO
chmod 0440 /etc/sudoers.d/ansible
visudo -cf /etc/sudoers.d/ansible
```

### C. Déclarer l'hôte dans `core/infra-ops/` et pousser
Ajoutez `<short_name>` dans `inventory/hosts.yml` (son site, son groupe fonctionnel et `ansible_actifs`), créez si nécessaire `inventory/host_vars/<short_name>/vars.yml`, puis exécutez `ops push core/infra-ops`.

### D. Sur le contrôleur (`ctrl-hq-01`, en `ansible`) : empreinte, tests `become` et `bootstrap.yml`
```bash
sudo -iu ansible
sudo systemctl start infra-ops-pull.service
cd /opt/infra-ops

# 1. Enregistrer l'empreinte Ed25519 (host_key_checking = True)
ssh-keyscan -t ed25519 <IP_CIBLE> >> /home/ansible/.ssh/known_hosts

# 2. Tests de non-regression Zero NOPASSWD
ansible <short_name> -m ping
ansible <short_name> -e ansible_become=false -m command -a "sudo -n true"              # Doit echouer (rc=1)
ansible <short_name> -b -e ansible_become_password=FAUX_MDP -m command -a "whoami"    # Doit echouer
ansible <short_name> -b -m command -a "whoami"                                        # Doit retourner root

# 3. Standardiser completement la cible (timezone, paquets, sudo.ws, baseline_shell, hardening_ssh)
ansible-playbook ansible/playbooks/bootstrap.yml --limit <short_name> --check --diff
ansible-playbook ansible/playbooks/bootstrap.yml --limit <short_name>
ansible-playbook ansible/playbooks/bootstrap.yml --limit <short_name>                 # Idempotence : changed=0
```

---

## 4. Exploitation courante des playbooks Niveau 2

```bash
cd /opt/infra-ops

# 1. Mise a jour du socle shell/Vim sur tout le parc
ansible-playbook ansible/playbooks/baseline-shell.yml --check --diff
ansible-playbook ansible/playbooks/baseline-shell.yml

# 2. Durcissement OpenSSH anti-lockout (toujours tester --check --diff puis 1 pilote)
ansible-playbook ansible/playbooks/hardening-ssh.yml --check --diff
ansible-playbook ansible/playbooks/hardening-ssh.yml

# 3. Maintenance APT multi-OS : audit seul, puis execution reelle
ansible-playbook ansible/playbooks/daily-maintenance.yml \
  -e "MAINT_PRE_BACKUP=false MAINT_APPLY_UPGRADES=false"
ansible-playbook ansible/playbooks/daily-maintenance.yml
cat /var/log/infra-ops/maintenance-report.md

# 4. Inclure ponctuellement un hote inactif (MAINT_ENABLED: false)
ansible-playbook ansible/playbooks/daily-maintenance.yml \
  --limit <hote_inactif> -e "MAINT_INCLUDE_INACTIVE=true"
```

---

## 5. Pièges connus et diagnostics rapides

* **Timeout `become` sur Ubuntu 25.10+/26.04 :** vérifiez `sudo --version` ; si `sudo-rs` apparaît, exécutez `update-alternatives --set sudo /usr/bin/sudo.ws` (corrigé automatiquement par `bootstrap.yml` et `daily-maintenance.yml`).
* **`Failed to start ssh.service: Unit ssh.socket is masked` :** sur Ubuntu 24.04+/26.04, `ssh.socket` pose `RequiredBy=ssh.service`. Le rôle `hardening_ssh` désactive/arrête `ssh.socket` et supprime `/etc/systemd/system/ssh.service.requires/ssh.socket` *avant* le masquage.
* **Poste admin sur partition NTFS (*world-writable*) :** Ansible ignore volontairement `ansible.cfg` dans un dossier `0777`. Sur le poste admin, passez explicitement `-i inventory/hosts.yml --vault-password-file tools/vault-pass-client.bash` avec `OPS_VAULT_KEY=infra` (sur le contrôleur en `ext4`, `ansible.cfg` est lu automatiquement).
