# Architecture détaillée et contrats SSOT

Ce document présente les principes fondateurs, les arbitrages techniques et les schémas de données faisant autorité dans **Smart CMDB Kit**.

---

## 1. Les trois principes fondateurs

1. **Docs-as-Code :** l'ensemble de la documentation, des inventaires, des matrices de flux et des configurations est versionné en texte brut (Markdown, CSV, YAML, Bash) dans Git. Chaque évolution est traçable via `git diff`, auditable et indépendante de tout outil propriétaire.
2. **Single Source of Truth (SSOT) :** chaque attribut structuré (IP d'administration, port SSH, flux réseau, chemin déployé sur cible) n'est écrit qu'à un seul endroit. Les diagrammes Mermaid et les tableaux dans les fiches machines ou projets sont régénérés automatiquement.
3. **Cloisonnement Zero-Trust :** séparation physique entre code générique publiable, configurations réelles de production, coffre de secrets et données personnelles.

---

## 2. Arbitrages techniques structurants

### A. Exclusion absolue de Git hors Syncthing
La synchronisation fichier par fichier de Syncthing entre en conflit avec l'index interne de Git (`.git/index`, corruption de références, fichiers `.sync-conflict`). Les dépôts Git résident donc dans un Workspace dédié (`/workspace/`) exclu de Syncthing ; la synchronisation multi-postes passe exclusivement par Git et Forgejo. Les binaires lourds (PDF, archives, manuels) restent dans Syncthing et sont référencés par simple chemin texte dans les fiches Markdown.

### B. Compatibilité d'un Workspace NTFS partagé multi-OS
Lorsque le Workspace est monté sur une partition NTFS partagée entre Windows et Linux, deux réglages Git sont appliqués systématiquement sur chaque dépôt (automatisés par `ws-sync.bash` et `proj-new.bash`) :
* `git config core.filemode false` (évite les faux positifs liés à l'absence de permissions POSIX sur NTFS).
* `.gitattributes` contenant `* text=auto eol=lf` (empêche les erreurs de shebang `CRLF` lors des déploiements Linux et exécutions CI).

### C. Résilience à l'extinction d'un hyperviseur domestique
Si la forge privée (Forgejo) est hébergée sur un cluster domestique soumis à une extinction automatique nocturne :
* Le travail local sur le poste d'administration reste 100 % fonctionnel hors ligne (nature distribuée de Git).
* La synchronisation vers Forgejo s'effectue au réveil du cluster (`ops sync` / `ops push`).
* Les machines déclarées `night_shutdown=true` dans `inventory.csv` sont classées `SKIPPED` par `drift-check.bash` lorsqu'elles sont éteintes (zéro fausse alerte).
* Les services d'alerte 24/7 (supervision, notifications) doivent être portés par une sonde externe toujours allumée, jamais par l'hyperviseur domestique.

### D. Absence totale de `.git` sur les machines cibles
Les serveurs de production ne possèdent ni dépôt `.git` ni clé d'accès vers Forgejo. Ils reçoivent uniquement leurs fichiers finaux par poussée contrôlée (Niveau 1 `sync-target` ou Niveau 2 Ansible), et toute modification d'urgence faite en SSH est rapatriée sur le poste maître via `sync-target pull` pour inspection du `git diff`.

---

## 3. Contrats de données SSOT (séparateur `;`, fins de ligne `LF`)

Le point-virgule `;` évite tout conflit avec les listes de machines ou de ports séparées par des virgules `,`.

### A. `10_INFRA_DATA/inventory.csv` (12 colonnes)
```csv
short_name;site;type_hote;admin_ip;ssh_port;os;criticality;deploy_level;pre_backup_mode;night_shutdown;status;role_summary
```
* `short_name` : clé primaire `kebab-case` ASCII unique, identique au nom de la fiche machine (`20_INFRA_DOCS/machines/<short_name>.md`) et au dossier de configuration (`core/infra-ops/configs/<short_name>/`).
* `type_hote` : `pve | pbs | vm | lxc | firewall | sbc | workstation`.
* `criticality` : `critique | haute | moyenne | basse`.
* `deploy_level` : `1` (`sync-target`), `2` (Ansible), `3` (GUI / Snapshot).
* `status` : `actif | planifie | desactive`.

### B. `10_INFRA_DATA/network-flows.csv` (20 colonnes)
```csv
id_flux;projet;objectif;machine_source;service_source;utilisateur_source;ip_source;port_source;direction;protocole;machine_destination;service_destination;utilisateur_destination;ip_destination;port_destination;reseau_transport;chiffrement_auth;point_filtrage;statut;frequence
```
* `id_flux` (`FLX-XXX`) : identifiant immuable reporté dans les commentaires de règles pare-feu.
* `direction` : `->` (initiation unidirectionnelle, cas par défaut) ou `<->` (initiation bidirectionnelle réelle uniquement).
* `point_filtrage` : liste des pare-feux autorisant le flux (utilisée lors d'un `/decommission` pour purger les règles orphelines).
* `frequence` : qualifie la périodicité attendue du flux (`continu`, `cron-1h`, `cron-nuit`, `a-la-demande`) pour faciliter l'analyse comportementale SIEM/SOAR.

### C. `core/infra-ops/deployments/deploy-map.csv` (9 colonnes)
```csv
projet;machine;type_source;chemin_source;chemin_cible;proprietaire;droits;post_cmd;actif
```
* `type_source` : `repo` (code générique du Workspace), `infra` (configuration réelle non sensible dans `core/infra-ops/`), ou `vault` (fichier chiffré `ansible-vault` transféré vers la cible avec droits restreints).
* `post_cmd` : commande exécutée après pose (ex. `systemctl restart mon-service`) ou `none`.

---

## 4. Ontologie documentaire et blocs auto-générés

### Hiérarchie de liens unidirectionnelle (zéro duplication)
```mermaid
flowchart TD
  S["Site d'administration (site-*.md)"]
  M["Fiche Machine (short-name.md)"]
  P["Note maitre Projet IT (30_PROJETS/it/projet/projet.md)"]
  SRV["Service generique (service-*.md)"]
  CONF["Surcharge locale (conf-service-machine.md)"]
  CMD["Snippet atomique (cmd-*.md)"]

  M -->|"heberge sur"| S
  M -->|"projets rattaches"| P
  M -->|"utilise"| SRV
  M -.->|"si config complexe"| CONF
  SRV -->|"commandes associees"| CMD
```

* Chaque fiche IT possède un frontmatter YAML normalisé (`type`, `id`, `status`, `visibility`, `updated`) compatible avec Obsidian **Dataview** et **Templater**.
* Les tableaux de déploiement et de flux ne sont **jamais édités à la main** : `ssot-gen.bash` met à jour exclusivement le contenu situé entre les balises HTML `<!-- AUTO:DEPLOY_MAP:START --> ... <!-- AUTO:DEPLOY_MAP:END -->` et `<!-- AUTO:FLOWS:START --> ... <!-- AUTO:FLOWS:END -->`, tout en régénérant `10_INFRA_DATA/generated/topo-sites.md` et `flux-par-projet.md`.

---

## 5. Architecture de la passerelle IA (chargement sélectif en 2 temps)

Les agents IA locaux opèrent directement à la racine du Workspace en lisant `AGENTS.md`. Pour les IA cloud (comme Gemini Web), l'export complet d'un dépôt Git privé sous forme d'archive ou de gros fichier unique sature rapidement le contexte ou échoue côté connecteur.

La passerelle retenue s'appuie sur trois briques :
1. **Allowlist et sanitisation (Pipeline B) :** seuls les dossiers IT autorisés sont extraits, filtrés puis anonymisés avant export.
2. **Conversion en documents natifs + Index léger (`00-INDEX-CMDB`) :** `sync-drive.bash` convertit les `.md` et `.csv` en Google Docs natifs (préservant les `;` des CSV sans doublons) et publie une carte globale `00-INDEX-CMDB` (~5 Ko) listant chaque document avec son type et son résumé en 1 ligne.
3. **Chargement en 2 temps :** le skill IA lit d'abord `00-INDEX-CMDB`, identifie les 2 à 4 documents strictement utiles à la question (ex. `inventory-csv`, `network-flows-csv` et une fiche machine), puis restitue les modifications en **Mode Handoff** (3 blocs séparés : dépôt générique, `core/infra-ops/`, `core/smart-cmdb/`).
