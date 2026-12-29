# Controleur autonome Zero-Trust (`controller/`)

Ce dossier rassemble l'ensemble des composants necessaires pour transformer un hote basse consommation (mini-PC ou SBC Linux, ex. `ctrl-hq-01` dans `acme-lab`) en **controleur Ansible autonome 24/7** sans exposer de depot Git en ecriture ni de cle d'administration sur le reseau.

---

## 1. Principes d'architecture Zero-Trust

1. **Clone en lecture seule strict (`/opt/infra-ops/`) :** synchronise toutes les heures via une **Deploy Key SSH lecture seule** (impossible de faire `git push` depuis le controleur).
2. **Absence du vault documentaire (`core/smart-cmdb`) :** par moindre privilege, seul le depot d'exploitation `core/infra-ops` est clone sur le controleur.
3. **Isolation de la cle Vault (`/etc/ansible/.vault_pass`, `0400`) :** le controleur ne detient que la cle **`infra`**, jamais la cle **`admin`** (API Forge).
4. **Zero `NOPASSWD: ALL` :** chaque hote cible possede un mot de passe `become` unique (36 caracteres aleatoires) chiffre dans `inventory/host_vars/<hote>/vault.yml`, combine a `timestamp_timeout=0` et `log_input, log_output` (`sudo.ws` 1.9.x).
5. **Resilience a l'extinction nocturne :** `infra-ops-pull.bash` teste le port TCP de la forge avant `git pull --ff-only` et quitte avec le code `0` (`[SKIPPED]`) si l'hyperviseur hebergeant la forge est eteint.

---

## 2. Inventaire des fichiers (`controller/`)

| Fichier | Emplacement cible | Role |
| :--- | :--- | :--- |
| `infra-ops-pull.bash` + `infra-ops-pull.conf.example` | `/usr/local/sbin/infra-ops-pull.{bash,conf}` | Pull Git RO (`--ff-only`) avec pre-test TCP forge |
| `systemd/infra-ops-pull.{service,timer}` | `/etc/systemd/system/` | Execution horaire sandboxee (`ProtectSystem=strict`, `NoNewPrivileges=true`) |
| `drift-controller.bash` + `drift-controller.conf.example` | `/usr/local/sbin/drift-controller.{bash,conf}` | Audit autonome Couche 2 (`drift-probe.yml`) + Couche 3 (snapshots 30j) -> `/var/log/infra-ops/drift-report.md` |
| `systemd/drift-controller.{service,timer}` | `/etc/systemd/system/` | Execution hebdomadaire (`Sun 19:00`, `ProtectSystem=full`, ecriture `-/var/log/sudo-io`) |
| `sudo/ansible.sudoers.example` | `/etc/sudoers.d/ansible` | Regle sudo Zero-Trust standard (`sudo.ws` 1.9.x + `sudo-io` + `timestamp_timeout=0`) |
| `sudo/ansible-sudors.sudoers.example` | `/etc/sudoers.d/ansible` *(secours)* | Profil minimal si une cible tourne temporairement sous `sudo-rs` |

---

## 3. Deploiement pas a pas sur le controleur

### A. Compte `ansible`, cle Deploy Key RO et clone `/opt/infra-ops`

```bash
# En root sur le controleur
apt update && apt install -y ansible-core git rsync jq sudo

useradd -m -s /bin/bash -c "Ansible Controller" ansible
passwd ansible

# 1. Generer la cle SSH sortante (vers cibles) et la Deploy Key RO (vers Forge)
sudo -u ansible ssh-keygen -t ed25519 -f /home/ansible/.ssh/id_ed25519 -N ""
sudo -u ansible ssh-keygen -t ed25519 -f /home/ansible/.ssh/id_ed25519_infra_ro -N ""

# 2. Ajouter id_ed25519_infra_ro.pub comme Deploy Key LECTURE SEULE sur core/infra-ops
# puis cloner dans /opt/infra-ops
mkdir -p /opt/infra-ops /var/log/infra-ops /etc/ansible
chown ansible:ansible /opt/infra-ops /var/log/infra-ops
sudo -u ansible git clone git@forge-ro:core/infra-ops.git /opt/infra-ops
```

### B. Poser la cle Vault `infra` et les regles `sudoers`

```bash
# Copier la passphrase de la cle infra (jamais admin) dans /etc/ansible/.vault_pass
install -m 0400 -o ansible -g ansible /dev/null /etc/ansible/.vault_pass
# Editer /etc/ansible/.vault_pass avec la cle infra

# Deployer /etc/sudoers.d/ansible (modele Zero-Trust)
cp controller/sudo/ansible.sudoers.example /etc/sudoers.d/ansible
chmod 0440 /etc/sudoers.d/ansible
visudo -cf /etc/sudoers.d/ansible
```

### C. Installer les scripts et activer les timers `systemd`

```bash
cp controller/infra-ops-pull.bash /usr/local/sbin/
cp controller/infra-ops-pull.conf.example /usr/local/sbin/infra-ops-pull.conf
cp controller/drift-controller.bash /usr/local/sbin/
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

---

## 4. Verification et exploitation

```bash
# 1. Tester le pull RO et verifier le statut systemd
sudo systemctl start infra-ops-pull.service
journalctl -u infra-ops-pull.service -n 20 --no-pager

# 2. Tester l'audit de derive autonome (Couche 2 + Couche 3)
sudo systemctl start drift-controller.service
cat /var/log/infra-ops/drift-report.md

# 3. Verifier les prochaines echeances des timers
systemctl list-timers 'infra-ops-pull*' 'drift-controller*' --no-pager

# 4. Auditer les sessions sudo enregistrees (sudo-io)
sudo sudoreplay -l | tail -n 10
```
