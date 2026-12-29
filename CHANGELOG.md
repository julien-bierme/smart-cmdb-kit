# Changelog

Toutes les évolutions notables de **Smart CMDB Kit** sont consignées dans ce fichier (versionnage sémantique `SemVer`).

---

## [2.1.0] - 2026-12-29

### Ajouts
* **Alerting SMTP HTML sans dépendance (`controller/send-alert.py` v1.1.0) :** client `python3` stdlib `multipart/alternative` (bandeau couleur selon tag/sujet, cartes KPI, tableaux zébrés responsives, badges de statut, pastilles de ports, `Auto-Submitted: auto-generated`) + `controller/send-alert.conf.example`.
* **Hooks CI `if: failure()` (`ci-templates/`) :** notification `[INFRA-CRITICAL]` sur échec des Pipelines A & B via secrets Forgejo et variable `ALERT_CI_ENABLED`.

---

## [2.0.0] - 2026-12-29

### Ajouts majeurs
* **Automatisation Niveau 2 complète (`ansible/`) :**
  * Nouveau rôle **`hardening_ssh`** : durcissement OpenSSH Post-Quantique (`mlkem768x25519-sha256` sur OpenSSH 9.9+, `sntrup761` socle 9.2+), validation transactionnelle (`sshd -t`, `sshd -T -C`, vérification port 22), rollback automatique anti-lockout et séquence dédiée de bascule `ssh.socket` / `RequiredBy=ssh.service` sur Ubuntu 24.04+/26.04.
  * 4 nouveaux playbooks : **`bootstrap.yml`** (timezone, paquets, bascule `sudo-rs` -> `sudo.ws`, `sudoers`, `baseline_shell` v2, `hardening_ssh`), **`hardening-ssh.yml`**, **`daily-maintenance.yml`** (pré-backups YunoHost/ZFS Proxmox purge 7j, MAJ APT `safe`, garde-fous post-MAJ `sudo.ws`/`ssh.socket`, rapport consolidé) et **`drift-probe.yml`**.
  * Modèles d'inventaire multi-sites `acme-lab` (`ansible.cfg.example`, `hosts.yml.example`, `group_vars/`, `host_vars/` + `vault.yml.example`).
* **Contrôleur autonome 24/7 (`controller/`) :**
  * **`infra-ops-pull.bash`** (+ unité `systemd` horaire sandboxée) : pull Git lecture seule (`--ff-only`) avec pré-test TCP forge (résilient à l'extinction nocturne).
  * **`drift-controller.bash`** (+ unité `systemd` hebdomadaire) : audit autonome Couche 2 (`drift-probe.yml`) + Couche 3 (fraîcheur snapshots 30j) -> `/var/log/infra-ops/drift-report.md`.
  * Modèles `sudoers` Zero-Trust (`ansible.sudoers.example` : zéro `NOPASSWD: ALL`, `timestamp_timeout=0`, `log_input, log_output` + profil de secours `ansible-sudors.sudoers.example`).
* **Vault Starter enrichi (`vault-starter/`) :**
  * 4 templates Vie (`tpl-projet-vie.md`, `tpl-casquette.md`, `tpl-note-veille.md`, `tpl-daily.md`).
  * 3 procédures locales personnelles (`proc-triage-inbox.md`, `proc-weekly-review.md`, `proc-ingest-veille.md`).
  * Normes complètes `normes-code-doc.md`, guide de référence `guides/guide-templates-et-procedures.md`, et 2 tableaux centralisés de tâches (`dashboards/tableau-taches.md`, `dashboards/_tableau-taches-it.md`).
* **Documentation publique complète :**
  * Nouveaux guides [`docs/controller-setup.md`](docs/controller-setup.md) et [`docs/ci-pipelines.md`](docs/ci-pipelines.md), refonte de `README.md`, `docs/architecture.md`, `docs/security-model.md`, `docs/workflow-guide.md`, et README dédiés par dossier.

### Améliorations
* **`bin/ops.bash` (`v2.0.0`) :** création de nouveaux coffres chiffrés (`NEW_VAULT` `infra`/`admin`), prévisualisation `--dry-run` + confirmation dans `ops sync`, affichage `ops diff` avant confirmation dans `ops deploy`, sélecteur d'options interactif pour `pull` et `drift`, transfert multi-arguments CLI.
* **`bin/sync-target.bash` (`v1.1.0`) :** prise en charge documentée et complète de `--only-missing` (rapatriement initial avec chiffrement en RAM pour `type_source = vault`).
* **`ci-templates/` :** support `workflow_dispatch` avec option `force_full` (`--force-full`) aligné sur `sync-drive.bash` v1.1.0 (cache SHA-256 incrémental).
* **Template `00-common.bashrc.j2` :** correction syntaxique et nettoyage de `FN_IS_NOHIST_USER` / `BG_COUNT`.

### Corrections
* Correction de `SECURITY.md` et `CONTRIBUTING.md` (alignés sur `smart-cmdb-kit`).
* Harmonisation `type: skill-process` sur les 9 procédures et référence `tpl-daily.md` dans `proc-done.md`.
* Nettoyage de `proc-new-machine.md` (suppression de toute référence d'hôte non générique).

---

## [1.0.0] - 2026-12-23

### Première version publique
* Publication initiale de l'architecture 4 zones, des 10 scripts CLI `bin/`, du rôle Ansible `baseline_shell` v1, des 6 templates IT, des 6 procédures IT, des pipelines CI A/B et de l'exemple `acme-lab` (RFC 2544).
