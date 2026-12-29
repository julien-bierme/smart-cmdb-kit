---
type: skill-process
id: proc-retrodoc
commande: "/retrodoc"
scope: it
visibility: gemini-it
created: 2026-12-22
updated: 2026-12-23
tags:
  - system/procedure
  - it/retrodoc
---

# Procedure : `/retrodoc` (Retro-documentation d'un projet existant)

## 1. Declenchement
Invoquee pour migrer un script, service ou ancien depot non documente vers l'architecture Smart CMDB sans casser la production en cours.

## 2. Sequence d'execution
1. **Inventaire de l'existant (lecture seule) :**
   * Relever sur la machine cible les chemins reels, droits (`chmod`/`chown`), compte systeme, unites `systemd` / cron et ports ouverts.
2. **Separation Zero-Trust (Code vs Production) :**
   * Creer le depot generique dans `/workspace/<org>/<projet>/` (code conforme a `normes-code-doc.md`, `.conf.example`, `.gitignore`, `.gitattributes`, `README.md` en 6 sections).
   * Isoler la vraie `.conf` dans `core/infra-ops/configs/<machine>/<projet>/` et chiffrer les secrets dans `secrets.vault.env` (cle `infra`).
   * Ajouter les lignes correspondantes dans `core/infra-ops/deployments/deploy-map.csv`.
3. **Documentation Smart CMDB :**
   * Creer la note maitre `30_PROJETS/it/<projet>/<projet>.md` (6 sections + bloc `<!-- AUTO:DEPLOY_MAP:START -->`).
   * Relier `[[<projet>]]` dans la fiche machine `20_INFRA_DOCS/machines/<short-name>.md`.
   * Declarer tous les flux entrants/sortants dans `10_INFRA_DATA/network-flows.csv`.
4. **Verification et purge des doublons :**
   * Lancer `ops ssot` puis `ops diff <projet>` (`0 ecart(s)` attendu).
   * Pousser via `ops push` et retirer l'ancien dossier/depot une fois la reprise validee.


