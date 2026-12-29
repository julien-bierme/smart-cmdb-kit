# Architecture de référence — Smart CMDB Kit (`v2.0.0`)

Ce document détaille l'architecture **Docs-as-Code**, **Single Source of Truth (SSOT)** et **Zero-Trust** de Smart CMDB Kit sur la topologie de référence `acme-lab` (plage de documentation RFC 2544 `198.18.0.0/15`).

---

## 1. Cloisonnement en quatre zones étanches

L'ensemble du patrimoine technique et documentaire est découpé en quatre zones aux niveaux de confidentialité et aux canaux de transport strictement séparés :

```mermaid
flowchart LR
  subgraph Z1["Zone 1 — Coffre hors Git"]
    CR["Cryptomator (clés infra/admin)"]
    PM["Gestionnaire MDP (Bitwarden)"]
    BIN["Binaires lourds / archives"]
  end

  subgraph Z2["Zone 2 — Workspace & Forge privée"]
    WS["Poste admin ws-admin-01\n/workspace/ (Git + Obsidian + IA locales)"]
    FG["Forgejo privé forge-hq\ncore/ + linux/ + web/ + ..."]
    CT["Contrôleur ctrl-hq-01\n/opt/infra-ops (clone RO + clé infra)"]
    TG["Machines cibles\n(0 dépôt .git)"]
  end

  subgraph Z3["Zone 3 — Passerelle IA sanitisée"]
    GD["Google Drive CMDB/\n(Google Docs, scope drive.file + 00-INDEX-CMDB)"]
    GHM["Option : GitHub privé sanitisé"]
  end

  subgraph Z4["Zone 4 — Vitrine Open-Source"]
    GL["GitLab.com (miroir principal)"]
    GHP["GitHub public (miroir secondaire)"]
    GDP["Google Drive GITHUB_PUBLIC/"]
  end

  CR -. "Lecture à la volée (0 RAM)" .-> WS
  WS <-->|"SSH Push/Pull"| FG
  FG -->|"Deploy Key RO (1h)"| CT
  WS -->|"Niveau 1 : sync-target SSH"| TG
  CT -->|"Niveau 2 : Ansible SSH"| TG
  FG -->|"Pipeline B Fail-Closed"| GD
  FG -. "Option" .-> GHM
  FG -->|"Pipeline A Fail-Closed"| GL
  FG -->|"Pipeline A Fail-Closed"| GHP
  FG -->|"Pipeline A Fail-Closed"| GDP
```

| Zone | Transport / Stockage | Périmètre | Exposition IA / Externe |
| :--- | :--- | :--- | :--- |
| **Zone 1** | Cryptomator + gestionnaire de mots de passe + synchro fichiers hors Git | Passphrases maîtres (`infra`, `admin`), clés privées SSH/VPN, documents personnels et binaires lourds | **Aucune.** Jamais versionnée dans Git ni accessible aux agents IA. |
| **Zone 2** | Git privé (Forgejo) + Workspace local `/workspace/` (strictement exclu de Syncthing) | `core/smart-cmdb/` (vault Obsidian complet), `core/infra-ops/` (vraies `.conf`, inventaires, `deploy-map.csv`, coffres Vault, snapshots) et dépôts projets | **Agents IA locaux uniquement** (avec exclusion des fichiers chiffrés). |
| **Zone 3** | Google Drive `CMDB/` (`rclone` scope `drive.file`, sync incrémentale SHA-256) + option GitHub privé | Sous-ensemble IT sélectionné par **allowlist stricte**, dépourvu de blocs `<!-- PRIVATE -->`, anonymisé sur 2 couches et indexé via `00-INDEX-CMDB` | **IA distantes en lecture seule** (chargement sélectif en 2 temps). |
| **Zone 4** | GitLab.com + GitHub public + Google Drive `GITHUB_PUBLIC/` (via Pipeline A) | Dépôts de code génériques, `.conf.example` et documentation publique autonome | **Publique.** Zéro IP réelle, zéro secret, zéro `.conf` privée. |

---

## 2. Organisation du Workspace unifié (mapping 1:1 Forgejo)

L'arborescence locale reproduit exactement les organisations de la forge privée :

```text
/workspace/                          # Exclu de Syncthing ; compatible NTFS multi-OS
├── AGENTS.md                        # Copie synchronisée depuis core/smart-cmdb/AGENTS.md
├── core/                            # Organisation privée (jamais répliquée en Zone 4)
│   ├── smart-cmdb/                  # Vault Obsidian, SSOT (10_INFRA_DATA/), docs, templates, procédures
│   └── infra-ops/                   # Exploitation : services/, configs/, snapshots/, deployments/, inventory/, ansible/, tools/
├── linux/                           # Projets Linux génériques (ex: smart-cmdb-kit)
├── windows/                         # Scripts et outils Windows génériques
├── network-sec/                     # Outils réseau et sécurité génériques
└── web/                             # Applications Web statiques génériques
```

### Règles techniques multi-OS (NTFS / dual-boot)
* **Exclusion absolue de Syncthing :** aucun dossier `.git` ne doit être synchronisé par un outil fichier-à-fichier afin d'éviter toute corruption d'index ou conflit `.sync-conflict`.
* **Configuration Git NTFS :** `ws-sync.bash` applique automatiquement `git config core.filemode false` et chaque dépôt impose les fins de ligne Unix (`LF`) via `.gitattributes`.
* **Séparation texte / binaire :** les notes Markdown résident dans `core/smart-cmdb/60_RESSOURCES/` (Git) ; les PDF, manuels atelier et archives restent hors Git et sont référencés par le champ YAML `source_archive:`.

---

## 3. Modèle hybride de déploiement à 3 niveaux

Aucune machine de production ne contient de dépôt `.git` ni d'identifiant en écriture vers la forge. Le déploiement s'adapte à la nature de chaque équipement :

| Niveau | Périmètre | Moteur | Fonctionnement |
| :---: | :--- | :--- | :--- |
| **Niveau 1** *(Quotidien)* | Scripts applicatifs, `.conf` réelles, unités `systemd`, services transverses (`svc-*`) | `bin/sync-target.bash` v1.1.0 + `deploy-map.csv` | Déploiement atomique (`push`), comparaison empreintes/droits (`diff`) et rapatriement (`pull` / `--only-missing`) over SSH `ControlMaster`. Déchiffrement `vault` uniquement dans `/dev/shm`. |
| **Niveau 2** *(Transverse autonome)* | Parc Linux homogène (`ansible_actifs`) : shell/Vim, OpenSSH, bootstrap, MAJ APT, sonde de dérive | Contrôleur `ctrl-hq-01` + `ansible/` (`bootstrap.yml`, `baseline-shell.yml`, `hardening-ssh.yml`, `daily-maintenance.yml`, `drift-probe.yml`) | Exécution depuis `/opt/infra-ops` (clone RO) avec clé Vault `infra` seule, zéro `NOPASSWD: ALL` et audit `sudo-io`. |
| **Niveau 3** *(GUI & isolés)* | Pare-feux (`fw-hq-01`), hyperviseurs GUI, sondes isolées (`cloud-mon-01`, `siem-dr-01`) | Exports natifs chiffrés dans `core/infra-ops/snapshots/<cible>/` + documentation CMDB | Aucun push automatique ; fraîcheur des exports contrôlée automatiquement (seuil 30 jours) par `drift-check.bash` et `drift-controller.bash`. |

---

## 4. Architecture Single Source of Truth (SSOT)

Trois fichiers CSV (séparateur `;`, encodage UTF-8, fins de ligne `LF`) font autorité sur l'état de l'infrastructure :

| Fichier CSV | Emplacement | Colonnes | Artefacts générés par `ssot-gen.bash` |
| :--- | :--- | :---: | :--- |
| **`inventory.csv`** | `core/smart-cmdb/10_INFRA_DATA/` | **12** | Diagramme Mermaid par site (`generated/topo-sites.md`), contrôle des cibles `proj-new.bash` et tolérance `night_shutdown` |
| **`network-flows.csv`** | `core/smart-cmdb/10_INFRA_DATA/` | **20** | Diagrammes Mermaid par projet (`generated/flux-par-projet.md`), blocs `<!-- AUTO:FLOWS -->` dans les fiches machines et inventaire de purge `point_filtrage` |
| **`deploy-map.csv`** | `core/infra-ops/deployments/` | **9** | Pilote `sync-target.bash` et alimente les blocs `<!-- AUTO:DEPLOY_MAP -->` dans les fiches machines et projets |

### Ontologie documentaire (`core/smart-cmdb/`)
* **Nommage typé `kebab-case` ASCII :** `site-*.md`, `<short-name>.md`, `service-*.md`, `conf-<service>-<machine>.md`, `cmd-*.md`, `30_PROJETS/it/<projet>/<projet>.md`.
* **Non-duplication :** une règle générique vit dans `service-*.md`, les commandes dans `cmd-*.md`, les paramètres par machine dans `<short-name>.md` (ou `conf-*-*.md`), et les inventaires uniquement dans les CSV.
* **Blocs délimités :** tout contenu entre `<!-- AUTO:...:START -->` et `<!-- AUTO:...:END -->` est régénéré de façon idempotente par `ops ssot` ; la prose rédactionnelle autour n'est jamais modifiée.

---

## 5. Résilience à l'extinction nocturne

Dans un homelab à gestion énergétique (extinction nocturne de l'hyperviseur hébergeant la forge), l'architecture reste 100 % opérationnelle :
* **Poste admin (`ws-admin-01`) :** édition, commits locaux, `ops ssot` et travail avec agents locaux fonctionnent hors ligne ; le `push` s'effectue au réveil de la forge.
* **Contrôleur autonome (`ctrl-hq-01`) :** `infra-ops-pull.bash` exécute un pré-test TCP sur `FORGE_HOST:FORGE_PORT` et termine proprement en code `0` (`[SKIPPED]`) si la forge est éteinte.
* **Sondes et maintenance :** `drift-probe.yml` et `daily-maintenance.yml` activent `ignore_unreachable: true` ; les machines éteintes (ou marquées `night_shutdown=true`) apparaissent en `SKIPPED` sans générer de fausse alerte.
* **Supervision et notifications 24/7 :** hébergées sur un nœud cloud permanent (`cloud-mon-01`), totalement indépendant du site local.
