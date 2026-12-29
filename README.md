# Smart CMDB Kit (`v2.1.0`)

Architecture **Docs-as-Code**, **Single Source of Truth (SSOT)** et **Zero-Trust** clé en main pour documenter, exploiter, durcir et auditer une infrastructure Linux multi-sites (homelab, PME ou hybride On-Premise / Cloud) en combinant Git, Obsidian, Ansible, `ansible-vault`, Forgejo CI et des agents IA sans jamais exposer de secret.

---

## 1. Principes directeurs

* **4 zones étanches :**
  * **Zone 1 (Hors Git) :** coffre chiffré (Cryptomator), gestionnaire de mots de passe et binaires personnels. Jamais versionnée ni exposée aux IA.
  * **Zone 2 (Workspace & Forge privée) :** dépôt documentaire Obsidian (`core/smart-cmdb`), dépôt privé d'exploitation (`core/infra-ops` : configurations réelles, inventaires, `deploy-map.csv`, secrets `ansible-vault`, snapshots) et dépôts de code génériques.
  * **Zone 3 (Passerelle IA sanitisée) :** export Google Drive (`CMDB/` en Google Docs natifs, scope minimal `drive.file`, synchronisation incrémentale SHA-256) + index léger `00-INDEX-CMDB` (+ option miroir GitHub privé), filtré par **allowlist IT stricte** et sanitisation 2 couches *Fail-Closed*.
  * **Zone 4 (Vitrine Open-Source) :** réplication HTTPS automatisée vers GitLab.com, GitHub public et Google Drive (`GITHUB_PUBLIC/`) après passage par un sas bloquant (`gitleaks`, regex RFC 1918, contrôle `.conf.example`, `bash -n`, `shellcheck`).
* **Modèle hybride à 3 niveaux (zéro dépôt `.git` sur les machines cibles) :**
  * **Niveau 1 (Quotidien) :** moteur SSH `sync-target.bash` v1.1.0 (`push` / `pull` / `diff` / `--only-missing`) piloté par `deploy-map.csv` avec déchiffrement `vault` exclusivement en RAM (`/dev/shm`).
  * **Niveau 2 (Transverse autonome) :** contrôleur dédié (clone lecture seule `/opt/infra-ops/`, clé `infra` seule, zéro `NOPASSWD: ALL`, `sudo.ws` 1.9.x + `sudo-io`) exécutant les rôles `baseline_shell` v2 et `hardening_ssh` anti-lockout ainsi que `bootstrap.yml`, `daily-maintenance.yml` et `drift-probe.yml`.
  * **Niveau 3 (GUI & isolés) :** pare-feux, hyperviseurs GUI et sondes externes sauvegardés par exports chiffrés dans `snapshots/` et surveillés en fraîcheur (seuil 30 jours).
* **Modèle 2 clés `ansible-vault` sans copie RAM :** séparation stricte entre la clé **`infra`** (exploitation, `host_vars`, snapshots) et la clé **`admin`** (API Forge uniquement, jamais présente sur le contrôleur), lues à la volée depuis Cryptomator par `vault-pass-client.bash`.

---

## 2. Arborescence du kit

```text
smart-cmdb-kit/
├── README.md                     # Présentation générale et démarrage rapide
├── SECURITY.md                   # Modèle de sécurité et signalement de vulnérabilités
├── CONTRIBUTING.md               # Normes de code, règles RFC 2544 et conventions PR
├── CHANGELOG.md                  # Historique des versions (v1.0.0 -> v2.1.0)
├── LICENSE                       # Licence MIT
│
├── ansible/                      # Automatisation Niveau 2 (Ansible Core)
│   ├── ansible.cfg.example       # Config contrôleur Zero-Trust (become=False par défaut)
│   ├── inventory/                # Inventaire multi-sites acme-lab (RFC 2544) + group/host_vars
│   ├── playbooks/                # bootstrap, baseline-shell, hardening-ssh, daily-maintenance, drift-probe
│   └── roles/
│       ├── baseline_shell/       # Socle terminal v2 (PS1, ahelp, Vim OSC 52, common.sh/bash)
│       └── hardening_ssh/        # OpenSSH Post-Quantique anti-lockout (sshd -t/-T + rollback + ssh.socket)
│
├── controller/                   # Contrôleur autonome 24/7 (clone RO + timers systemd)
│   ├── infra-ops-pull.bash       # Pull Git --ff-only avec pré-test TCP (résilient extinction nocturne)
│   ├── drift-controller.bash     # Audit autonome Couche 2 (Ansible) + Couche 3 (snapshots 30j)
│   ├── systemd/                  # Unités .service / .timer durcies
│   └── sudo/                     # Modèles sudoers Zero NOPASSWD: ALL + sudo-io
│
├── bin/                          # 10 outils CLI Bash autonomes (+ *.conf.example)
│   ├── ops.bash                  # Cockpit interactif fzf / Bash v2.1.0 (sync, push, diff, deploy, pull, drift, ssot, new, vault, doc)
│   ├── sync-target.bash          # Moteur Niveau 1 SSH ControlMaster v1.1.0 (--only-missing)
│   ├── drift-check.bash          # Audit de dérive 3 couches depuis le poste admin
│   ├── ssot-gen.bash             # Générateur idempotent Mermaid + blocs AUTO (DEPLOY_MAP / FLOWS)
│   ├── sanitize-mirror.bash      # Allowlist IT, sanitisation 2 couches, 00-INDEX-CMDB et sas Fail-Closed
│   ├── sync-drive.bash           # Sync incrémentale SHA-256 rclone (drive.file) vers Google Docs
│   ├── vault-pass-client.bash    # Passerelle native 2 clés (Cryptomator / contrôleur / TTY)
│   └── ws-sync / ws-push / proj-new
│
├── vault-starter/                # Squelette complet pour core/smart-cmdb (Obsidian)
│   ├── AGENTS.md / AGENTS_GEMINI.md
│   ├── normes-code-doc.md        # Normes strictes code (Bash/Python/JS/YAML/systemd) & doc
│   ├── templates/{it,vie}/       # 6 templates IT + 4 templates Vie (Templater)
│   ├── skills-process/           # 9 procédures (/done, /retrodoc, /new-machine, /decommission, /release-public, /postmortem, /triage-inbox, /weekly-review, /veille)
│   ├── guides/                   # 4 guides opérationnels et de référence
│   └── dashboards/               # Tableaux centralisés de tâches (global + IT)
│
├── ci-templates/                 # Pipelines Forgejo Actions Fail-Closed (Pipeline A & Pipeline B)
├── examples/acme-lab/            # Exemple complet anonymisé (RFC 2544 : 198.18.x.x)
└── docs/                         # Documentation d'architecture approfondie
    ├── architecture.md           # 4 zones, Workspace NTFS, modèle hybride 3 niveaux, SSOT
    ├── security-model.md         # Zero-Trust, 2 clés Vault, OpenSSH PQ, sudo-io, anti-exfiltration IA
    ├── workflow-guide.md         # Exploitation quotidienne, cockpit ops, procédures et rituels
    ├── controller-setup.md       # Déploiement complet du contrôleur autonome et enrôlement d'hôtes
    └── ci-pipelines.md           # Runner Forgejo, Pipelines A & B, secrets/variables et dépannage
```

---

## 3. Démarrage rapide

### A. Prérequis
* **Poste d'administration (Linux / WSL) :** `bash`, `git`, `ssh`, `rsync`, `jq`, `curl`, `ansible-core` (`ansible-vault`), `fzf` *(optionnel, menu Bash natif en repli)*, Obsidian *(recommandé)*.
* **Contrôleur autonome (Debian 12/13 ou Ubuntu 24.04+) :** `ansible-core`, `git`, `jq`, `sudo` (`sudo.ws` 1.9.x).
* **Forge & Runner CI :** Forgejo + `forgejo-runner` avec `gitleaks`, `shellcheck`, `rclone`, `jq`, `curl`, `rsync`.

### B. Tester le moteur SSOT immédiatement sur l'exemple `acme-lab`

```bash
git clone [https://gitlab.com/](https://gitlab.com/)<user>/smart-cmdb-kit.git
cd smart-cmdb-kit

# Valider la syntaxe de tous les scripts du kit
for S in bin/*.bash controller/*.bash
do
  bash -n "$S"
done

# Explorer l'exemple complet acme-lab (RFC 2544 : 198.18.x.x)
ls -la examples/acme-lab/
```

### C. Déployer votre propre instance (4 étapes)
1. **Initialiser le vault `core/smart-cmdb`** en suivant [`vault-starter/README.md`](vault-starter/README.md) et vos CSV SSOT (`inventory.csv`, `network-flows.csv`).
2. **Initialiser le dépôt privé `core/infra-ops`** avec les 10 outils [`bin/`](bin/README.md) (copier `*.conf.example` en `*.conf`, jamais suivis en public) et vos 2 clés Vault (`infra` et `admin`).
3. **Monter le contrôleur autonome Niveau 2** en suivant [`docs/controller-setup.md`](docs/controller-setup.md) (`controller/` + `ansible/`).
4. **Activer les Pipelines Forgejo CI (A & B)** en suivant [`docs/ci-pipelines.md`](docs/ci-pipelines.md) (`ci-templates/`).

---

## 4. Exploitation quotidienne via `ops` (`v2.1.0`)

```bash
ops                                       # Ouvre le cockpit interactif (fzf + preview ou --no-fzf)
ops sync                                  # Prévisualise (--dry-run), confirme puis synchronise Forge -> Workspace
ops ssot                                  # Régénère Mermaid (topo-sites, flux-par-projet) et blocs AUTO
ops diff [projet|machine]                 # Compare empreintes SHA-256 et droits Niveau 1 (lecture seule)
ops deploy <projet|machine>               # Affiche ops diff, confirme puis déploie (code + conf + vault RAM)
ops pull <cible> --only-missing           # Rapatrie les fichiers absents (chiffre les 'vault' en RAM)
ops drift                                 # Audit de dérive 3 couches -> drift-report.md
ops vault                                 # Crée (NEW_VAULT infra/admin), consulte, édite ou rekey un coffre
ops push                                  # Pré-contrôle anti-fuite, revue git diff, commit et push Forge
```

---

## 5. Documentation détaillée

* **Architecture & SSOT :** [`docs/architecture.md`](docs/architecture.md)
* **Modèle de sécurité Zero-Trust :** [`docs/security-model.md`](docs/security-model.md)
* **Guide d'exploitation & procédures :** [`docs/workflow-guide.md`](docs/workflow-guide.md)
* **Contrôleur autonome & enrôlement Ansible :** [`docs/controller-setup.md`](docs/controller-setup.md)
* **Pipelines Forgejo CI (A & B) & dépannage :** [`docs/ci-pipelines.md`](docs/ci-pipelines.md)
* **Guides par composant :** [`ansible/README.md`](ansible/README.md) | [`controller/README.md`](controller/README.md) | [`bin/README.md`](bin/README.md) | [`vault-starter/README.md`](vault-starter/README.md) | [`ci-templates/README.md`](ci-templates/README.md)

---

## 6. Licence

Distribué sous licence **MIT** — voir [`LICENSE`](LICENSE).
