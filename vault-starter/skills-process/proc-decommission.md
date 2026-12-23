---
type: skill-process
id: proc-decommission
commande: /decommission
scope: it
visibility: gemini-it
updated: 2026-12-22
---

# Procedure : Decommissionnement Zero-Trust (`/decommission`)

## Objectif
Retirer proprement une machine, un service ou un projet sans laisser de regles
pare-feu orphelines, de cles SSH actives, de taches planifiees zombies ou de
documentation trompeuse.

## Sequence d'execution (6 etapes)

### 1. Cartographie complete des dependances avant suppression
* Rechercher toutes les occurrences de l'identifiant (`<short-name>` ou
  `<projet>`) dans :
  * `10_INFRA_DATA/inventory.csv`
  * `10_INFRA_DATA/network-flows.csv`
  * `core/infra-ops/deployments/deploy-map.csv`
  * `20_INFRA_DOCS/` et `30_PROJETS/it/`

### 2. Liste de purge Zero-Trust (Pare-feu, Cles, Acces)
* Extraire toutes les lignes de `network-flows.csv` impliquant la cible et
  grouper les actions de nettoyage par valeur de `point_filtrage` (ex. regles
  pfSense a supprimer par `id_flux`, regles `nftables`, regles `ufw`, tunnels
  WireGuard).
* Lister les cles SSH (`authorized_keys`), comptes de service, jetons API/PAT,
  entrees DNS/HAProxy/ACME et moniteurs Uptime Kuma a revoquer ou supprimer.

### 3. Sauvegarde finale avant arret
* Si necessaire, archiver un dernier snapshot chiffre dans
  `core/infra-ops/snapshots/` ou un backup PBS avant destruction de la VM/LXC.

### 4. Mise a jour des referentiels SSOT et `core/infra-ops/`
* Dans `inventory.csv` : passer `status` a `desactive` (ou supprimer la ligne
  si definitivement detruite et archivee).
* Dans `network-flows.csv` : passer `statut` a `desactive` sur chaque `id_flux`
  concerne apres confirmation de purge des pare-feux.
* Dans `deploy-map.csv` : passer `actif` a `false` (ou retirer les lignes
  apres nettoyage sur cible).
* Retirer l'hote de `inventory/hosts.yml` si gere par Ansible.

### 5. Archivage documentaire (`core/smart-cmdb/`)
* Passer `status: desactive` (ou `termine`) dans le frontmatter de la fiche
  machine/projet et noter la date + raison d'arret dans le journal de decisions.
* Si le projet est definitivement clos : deplacer son dossier de
  `30_PROJETS/it/` vers `90_ARCHIVE/it/`.
* Retirer ou marquer `*(desactive)*` les liens dans `site-*.md` et `service-*.md`.

### 6. Regeneration et verification
* Lancer `ssot-gen.bash` (les elements `desactive` apparaissent en pointilles /
  grises dans Mermaid).
* Confirmer qu'aucune alerte `drift-check` ni aucun faux positif Uptime Kuma
  ne subsiste, puis clore par `/done`.