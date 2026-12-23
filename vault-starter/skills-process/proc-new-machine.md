---
type: skill-process
id: proc-new-machine
commande: /new-machine
scope: it
visibility: gemini-it
updated: 2026-12-22
---

# Procedure : Integration d'une nouvelle machine (`/new-machine`)

## Objectif
Enregistrer proprement une nouvelle machine physique, VM, LXC, SBC ou
equipement reseau dans le SSOT, la documentation et le socle de securite sans
oublier aucun maillon Zero-Trust.

## Sequence d'execution (6 etapes)

### 1. Enregistrement dans l'inventaire maitre
* Choisir un `short_name` unique en `kebab-case` ASCII (sans majuscules).
* Ajouter sa ligne complete (12 colonnes) dans `10_INFRA_DATA/inventory.csv`
  (verifier `site`, `type_hote`, `admin_ip`, `ssh_port`, `os`, `criticality`,
  `deploy_level`, `pre_backup_mode`, `night_shutdown`, `status`, `role_summary`).

### 2. Creation de la fiche machine
* Creer `20_INFRA_DOCS/machines/<short-name>.md` depuis `tpl-machine.md`.
* Renseigner le frontmatter (`site`, `type_hote`, `hypervisor`, `vmid`, `vlan`,
  `os_family`, `criticality`, `deploy_level`).
* Lier la machine dans sa fiche `site-*.md` (`20_INFRA_DOCS/sites/`).
* Documenter les utilisateurs systeme/service et lier les `[[service-*]]`.

### 3. Declaration des flux reseau initiaux
* Ajouter dans `10_INFRA_DATA/network-flows.csv` (20 colonnes) tous les flux
  requis, en commencant par :
  * Le flux d'administration sortant uniquement (`rpi-julien-ansible` -> cible
    sur `ssh_port` si geree en Niveau 1/2, avec `chiffrement_auth` et
    `point_filtrage`).
  * Les flux de sauvegarde (`pre_backup_mode` / PBS) et de supervision
    (Uptime Kuma, futur Wazuh/FleetDM, Ntfy si applicable).

### 4. Enregistrement dans `core/infra-ops/`
* Ajouter l'hote dans `inventory/hosts.yml` et creer `inventory/host_vars/<short-name>/`
  si la machine est geree par Ansible (Niveau 2).
* Creer `configs/<short-name>/` (Niveau 1) ou `snapshots/<short-name>/`
  (Niveau 3) selon `deploy_level`.

### 5. Bootstrap securise (selon `deploy_level`)
* **Niveau 1 / 2 (Linux)** : creer le compte `ansible` (cle Ed25519 restreinte
  `from=<IP_RPI>`), durcir SSH (desactivation root login/mdp), appliquer le
  role `baseline_shell` et configurer le filtrage pare-feu conforme aux `id_flux`.
* **Niveau 3 (GUI / isolee)** : realiser le premier export de configuration
  chiffre dans `core/infra-ops/snapshots/<short-name>/`.

### 6. Synchronisation SSOT et verification
* Lancer `ssot-gen.bash` pour mettre a jour `topo-sites.md`, `flux-par-projet.md`
  et les blocs `<!-- AUTO:... -->` de la nouvelle fiche.
* Verifier la connectivite ou le `drift-check` puis committer/pousser via
  `ws-push`.