---
type: skill-process
id: proc-new-machine
commande: /new-machine
scope: it
visibility: gemini-it
updated: 2026-12-29
tags:
  - system/procedure
  - it/machine
---

# Procedure : Integration d'une nouvelle machine (`/new-machine`)

## Objectif
Enregistrer proprement une nouvelle machine physique, VM, LXC, SBC ou equipement reseau dans le SSOT, la documentation et le socle de securite sans oublier aucun maillon Zero-Trust.

## Sequence d'execution (6 etapes)

### 1. Enregistrement dans l'inventaire maitre
* Choisir un `short_name` unique en `kebab-case` ASCII (sans majuscules).
* Ajouter sa ligne complete (12 colonnes) dans `10_INFRA_DATA/inventory.csv` (`site`, `type_hote`, `admin_ip`, `ssh_port`, `os`, `criticality`, `deploy_level`, `pre_backup_mode`, `night_shutdown`, `status`, `role_summary`).

### 2. Creation de la fiche machine
* Creer `20_INFRA_DOCS/machines/<short-name>.md` depuis `tpl-machine.md`.
* Renseigner le frontmatter (`site`, `type_hote`, `hypervisor`, `vmid`, `vlan`, `os_family`, `criticality`, `deploy_level`).
* Lier la machine dans sa fiche `site-*.md` (`20_INFRA_DOCS/sites/`).
* Documenter les utilisateurs systeme/service et lier les `[[service-*]]`.

### 3. Declaration des flux reseau initiaux
* Ajouter dans `10_INFRA_DATA/network-flows.csv` (20 colonnes) tous les flux requis :
  * Le flux d'administration sortant depuis le controleur autonome (`ctrl-hq-01` -> cible sur `ssh_port` si geree en Niveau 2, avec `chiffrement_auth` et `point_filtrage`).
  * Les flux de sauvegarde (`pre_backup_mode` / PBS) et de supervision.

### 4. Enregistrement dans `core/infra-ops/`
* Ajouter l'hote dans `inventory/hosts.yml` (dans son site, son sous-groupe fonctionnel et `ansible_actifs`), creer `inventory/host_vars/<short-name>/vault.yml` (mot de passe `ansible_become_password` unique 36 car. chiffre cle `infra`) et si besoin `vars.yml`.
* Creer `configs/<short-name>/` (Niveau 1) ou `snapshots/<short-name>/` (Niveau 3) selon `deploy_level`.

### 5. Bootstrap securise (selon `deploy_level`)
* **Niveau 2 (Linux) :** creer le compte `ansible` avec mot de passe unique (zero `NOPASSWD: ALL`), basculer `sudo-rs` -> `sudo.ws` si Ubuntu 25.10+/26.04, poser la cle Ed25519 restreinte (`from=<IP_CONTROLEUR>`), enregistrer l'empreinte `ssh-keyscan` sur le controleur puis executer `ansible-playbook ansible/playbooks/bootstrap.yml --limit <short-name>` (`timezone`, paquets, `sudo`, `baseline_shell` v2, `hardening_ssh`).
* **Niveau 3 (GUI / isolee) :** realiser le premier export de configuration chiffre dans `core/infra-ops/snapshots/<short-name>/`.

### 6. Synchronisation SSOT et verification
* Lancer `ops ssot` pour mettre a jour `topo-sites.md`, `flux-par-projet.md` et les blocs `<!-- AUTO:... -->` de la nouvelle fiche.
* Verifier le `drift-check` puis committer/pousser via `ops push`.
