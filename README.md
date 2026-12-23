# Smart CMDB Kit

![Architecture](https://img.shields.io/badge/Architecture-Docs--as--Code%20%7C%20SSOT-0f62fe)
![Securite](https://img.shields.io/badge/Securite-Zero--Trust%20%7C%20Fail--Closed-198038)
![Stack](https://img.shields.io/badge/Stack-Bash%20%7C%20Ansible%20%7C%20Forgejo%20CI-393939)
![Licence](https://img.shields.io/badge/Licence-MIT-blue)

**Kit complet et modulaire d'exploitation d'infrastructure Docs-as-Code, Single Source of Truth (SSOT) et Zero-Trust.**

`smart-cmdb-kit` regroupe l'architecture, les outils CLI Bash, le cockpit interactif `ops`, les pipelines Forgejo Actions et le kit de démarrage Obsidian conçus pour administrer une infrastructure multi-sites (homelab, serveurs Linux, pare-feux, cloud) sans dérive entre la documentation, les configurations de production et les agents IA.

---

## Pourquoi ce projet ?

Administrer un parc hétérogène (hyperviseurs, VM cloud, conteneurs, pare-feux GUI, SBC) se heurte systématiquement à quatre écueils :

1. **Dérive documentation / production :** les schémas réseau, inventaires et ports ouverts deviennent obsolètes dès la première intervention urgente en SSH.
2. **Mélange code générique et données sensibles :** publier un script en Open-Source oblige à le nettoyer manuellement au risque de laisser fuiter une IP interne, un domaine privé ou un jeton API.
3. **Rigidité du « tout Ansible » :** certains équipements isolés (pare-feux WebGUI, sondes externes) ne se prêtent pas à une orchestration continue, tandis qu'un simple script n'a pas besoin d'un playbook complet.
4. **Friction avec les IA :** fournir un contexte fiable à des agents IA locaux ou cloud sans exposer ses secrets ni saturer la fenêtre de contexte.

`smart-cmdb-kit` répond à ces quatre problèmes avec des briques standards, auditables et sans verrouillage propriétaire (`git`, `bash`, `awk`, `rsync`, `ssh`, `ansible-vault`, `fzf`, `gitleaks`, `rclone`).

---

## Architecture globale : 4 zones étanches

Tout le patrimoine numérique est cloisonné en quatre zones aux flux unidirectionnels strictement contrôlés :

```mermaid
flowchart LR
  subgraph Z1["Zone 1 - Coffre hors Git"]
    CR["Cryptomator / Gestionnaire MDP<br/>Cles SSH, passphrases Vault, archives"]
  end

  subgraph Z2["Zone 2 - Workspace & Forge privee"]
    WS["Poste Admin (Workspace multi-OS)<br/>core/smart-cmdb + core/infra-ops + projets"]
    FJ["Forgejo Prive + Runner CI"]
    PI["Controleur autonome (Ansible / Cron)<br/>Clone RO + cle infra chmod 400"]
    TGT["Machines cibles (Prod)<br/>Zero depot .git"]
    WS <-->|"SSH Push / Pull"| FJ
    FJ -->|"Pull RO"| PI
    WS -->|"Niveau 1 : sync-target (SSH)"| TGT
    PI -->|"Niveau 2 : Ansible (SSH)"| TGT
  end

  subgraph Z3["Zone 3 - Passerelle IA sanitisee"]
    GD["Google Drive CMDB/<br/>Docs natifs + 00-INDEX-CMDB"]
    GHPR["Miroir GitHub prive<br/>(option activable)"]
    IA["IA Cloud (Skill selectif 2 temps)"]
    GD --> IA
  end

  subgraph Z4["Zone 4 - Vitrine Open-Source"]
    GL["GitLab.com (Public)"]
    GHP["GitHub Public"]
    GDP["Drive GITHUB_PUBLIC/"]
  end

  CR -.->|"Lecture a la volee<br/>vault-pass-client.bash"| WS
  FJ -->|"Pipeline B : Allowlist + Sanitisation 2 couches + Fail-Closed"| GD
  FJ -->|"Pipeline B (option)"| GHPR
  FJ -->|"Pipeline A : gitleaks + regex + qualite"| GL
  FJ -->|"Pipeline A"| GHP
  FJ -->|"Pipeline A"| GDP
```

| Zone | Hébergement / Transport | Contenu | Exposition |
| :--- | :--- | :--- | :--- |
| **Zone 1** | Coffre chiffré (Cryptomator, Bitwarden) | Clés SSH, passphrases Vault, documents personnels | Aucune (hors Git, hors IA) |
| **Zone 2** | Forgejo privé + Workspace local | Vault Obsidian (`core/smart-cmdb`), prod/secrets chiffrés (`core/infra-ops`), dépôts projets | Agents IA locaux uniquement |
| **Zone 3** | Google Drive `CMDB/` (`rclone` `drive.file`) + miroir GitHub privé optionnel | Périmètre IT uniquement (Allowlist), sanitisé en 2 couches et indexé | IA Cloud en lecture sélective |
| **Zone 4** | GitLab.com + GitHub public + Drive `GITHUB_PUBLIC/` | Code générique, `.conf.example`, `README.md` autonomes | Publique (validée *Fail-Closed*) |

---

## Modèle hybride de déploiement (3 niveaux)

Aucune machine de production n'héberge de dépôt `.git` ni d'accès vers la forge centrale :

| Niveau | Périmètre | Mécanisme | Contrôle de dérive |
| :--- | :--- | :--- | :--- |
| **Niveau 1 (Quotidien)** | Scripts, `.conf`, unités `systemd`, secrets `.vault.*` | `deploy-map.csv` + `sync-target.bash` (`push` / `pull` / `diff` over SSH) | Empreintes `sha256sum` + droits `chown`/`chmod` |
| **Niveau 2 (Transverse)** | Socle Linux (`baseline_shell`), mises à jour, pré-backups | Ansible exécuté depuis le contrôleur autonome (clé `infra` seule) | Mode `--check --diff` + sonde système |
| **Niveau 3 (GUI / Isolés)** | Pare-feux WebGUI, hyperviseurs, sondes cloisonnées | Exports chiffrés dans `snapshots/` (zéro push automatique) | Fraîcheur des snapshots contrôlée à 30 jours |

---

## Cockpit interactif `ops` et boîte à outils CLI

Tous les outils partagent les mêmes conventions (configuration `.conf` externalisée, mode `--dry-run`, codes retour `sysexits`, 100 % ASCII, zéro dépendance exotique) et se pilotent depuis un point d'entrée unique **`ops.bash`** :

```text
+--------------------------------------+--------------------------------------------------+
| Cockpit Smart CMDB (ops) >           | Cles Vault : infra=[Cryptomator OK] | admin=[OK] |
| > sync   | Forgejo -> Workspace      | ------------------------------------------------ |
|   push   | Controle + Commit/Push    | OUTIL : ws-push.bash (pre-controle anti-fuite)   |
|   diff   | Compare fichiers Niveau 1 | Depots actuellement modifies :                   |
|   deploy | Deploie Niveau 1 (SSH)    |   * core/smart-cmdb                              |
|   pull   | Rapatrie modif SSH        |   * linux/smart-cmdb-kit                         |
|   drift  | Audit derive 3 couches    |                                                  |
|   ssot   | Genere Mermaid + AUTO     | Raccourcis directs :                             |
|   new    | Cree un projet en cascade |   ops sync | ops push | ops diff | ops drift     |
|   vault  | View / Edit / Rekey       | Fallback menu Bash natif si fzf absent.          |
+--------------------------------------+--------------------------------------------------+
```

| Outil | Rôle principal |
| :--- | :--- |
| **`ops.bash`** | Cockpit interactif (`fzf` + panneau de prévisualisation + listes dynamiques + fallback Bash) et CLI courte. |
| **`vault-pass-client.bash`** | Passerelle native Ansible lisant les clés `infra` et `admin` sur Cryptomator (sans copie `/dev/shm`, contournant les limites FUSE) ou `/etc/ansible/.vault_pass` sur contrôleur Linux. |
| **`ssot-gen.bash`** | Lit `inventory.csv`, `network-flows.csv` et `deploy-map.csv` pour régénérer de façon idempotente les schémas Mermaid (`topo-sites.md`, `flux-par-projet.md`) et les blocs `AUTO` dans les fiches Markdown. |
| **`sync-target.bash`** | Déploie (`push`), rapatrie (`pull`) ou audite (`diff`) les fichiers `repo`, `infra` et `vault` en Niveau 1 via socket SSH `ControlMaster` éphémère. |
| **`drift-check.bash`** | Contrôle de dérive 3 couches (fichiers Niveau 1, sonde lecture seule OS/ports `ss`/services `systemd`, fraîcheur snapshots 30j) produisant `drift-report.md`. |
| **`ws-sync.bash`** / **`ws-push.bash`** | Synchronisation complète des organisations Forgejo vers le Workspace local (compatible NTFS) et revue/contrôle anti-fuite/push groupés. |
| **`proj-new.bash`** | Amorçage d'un nouveau projet en cascade : création Forgejo API, squelette générique, dossier `infra-ops`, `deploy-map.csv`, note maître Obsidian et lien fiche machine. |
| **`sanitize-mirror.bash`** | Construction Allowlist IT, filtrage `visibility: private` / `<!-- PRIVATE -->`, sanitisation 2 couches, génération de `00-INDEX-CMDB` et sas bloquant *Fail-Closed*. |
| **`sync-drive.bash`** | Synchronisation `rclone` (scope `drive.file`) vers Google Drive avec conversion transparente en Google Docs natifs sans doublons. |

---

## Arborescence du kit

```text
smart-cmdb-kit/
├── README.md                    # Presentation et demarrage rapide
├── LICENSE                      # Licence MIT
├── docs/
│   ├── architecture.md          # Architecture detaillee, SSOT et arbitrages techniques
│   ├── security-model.md        # Modele de menaces, 2 cles Vault, sas Fail-Closed
│   └── workflow-guide.md        # Chaines operationnelles A/B et rituels (/done, /retrodoc...)
├── bin/                         # Scripts CLI generiques + modeles .conf.example
├── ansible/                     # Role baseline_shell v1 + playbook pret a l'emploi
├── ci-templates/                # Modeles Forgejo Actions (Pipeline A et Pipeline B)
├── vault-starter/               # Kit d'amorcage Obsidian (templates IT, procedures, AGENTS)
└── examples/                    # Jeu de donnees fictif "acme-lab" + Mermaid pre-generes
```

---

## Démarrage rapide (Quickstart)

### 1. Prérequis sur le poste d'administration Linux
```bash
sudo apt update && sudo apt install -y \
  git rsync openssh-client jq curl ansible-core fzf
```

### 2. Cloner le kit et tester le moteur SSOT sur l'exemple fictif
```bash
git clone [https://gitlab.com/julienbm/smart-cmdb-kit.git](https://gitlab.com/julienbm/smart-cmdb-kit.git)
cd smart-cmdb-kit

# Apercu des donnees fictives et des schemas Mermaid generes
cat examples/inventory.csv
cat examples/generated/topo-sites.md
```

### 3. Adapter à votre propre infrastructure
1. Créer vos deux dépôts privés `core/smart-cmdb` et `core/infra-ops` sur votre instance Forgejo.
2. Copier le contenu de `vault-starter/` dans `core/smart-cmdb/` et les scripts de `bin/` dans `core/infra-ops/tools/`.
3. Dupliquer chaque `*.conf.example` en `*.conf` dans `core/infra-ops/tools/` et renseigner vos chemins locaux.
4. Déclarer vos hôtes dans `10_INFRA_DATA/inventory.csv` et vos flux dans `10_INFRA_DATA/network-flows.csv`, puis lancer `ops ssot`.
5. Copier les modèles de `ci-templates/` dans `.forgejo/workflows/` et configurer vos secrets d'organisation Forgejo.

---

## Documentation détaillée

* **[Architecture & contrats SSOT](docs/architecture.md)** : arbitrages NTFS/Syncthing, schémas exacts des 3 CSV (12, 20 et 9 colonnes), ontologie Obsidian et passerelle IA en 2 temps.
* **[Modèle de sécurité Zero-Trust](docs/security-model.md)** : séparation des 2 clés `ansible-vault`, contournement FUSE Cryptomator, sanitisation réversible en 2 couches et garde-fou *Fail-Closed*.
* **[Guide opérationnel & rituels](docs/workflow-guide.md)** : cycle de vie d'un projet, intervention d'urgence SSH, rétro-documentation et clôture de session `/done`.

---

## Licence

Distribué sous licence **MIT**. Voir le fichier [LICENSE](LICENSE) pour plus de détails.
