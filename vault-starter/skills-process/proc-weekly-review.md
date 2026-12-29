---
type: skill-process
id: proc-weekly-review
commande: /weekly-review
scope: local
visibility: private
updated: 2026-12-29
tags:
  - system/procedure
  - local/review
---

# Procedure : Revue hebdomadaire unifiee (`/weekly-review`)

## Objectif
Maintenir en 10 a 15 minutes par semaine la proprete du Smart CMDB, la conformite Zero-Trust de l'infrastructure et la priorisation des projets actifs (IT + Vie).

## Sequence en 4 etapes

### 1. Vider la boite de capture (`/triage-inbox`)
* Executer `00_SYSTEM/skills-process/proc-triage-inbox.md` sur `01_INBOX/`.

### 2. Controler la derive infrastructure
* Consulter `10_INFRA_DATA/generated/drift-report.md` (ou lancer `ops drift`) ainsi que `/var/log/infra-ops/drift-report.md` et `/var/log/infra-ops/maintenance-report.md` sur le controleur autonome.
* Traiter immediatement tout statut `DERIVE` :
  * Derive fichier Niveau 1 -> `ops diff <cible>` puis `ops pull` ou `ops deploy`.
  * Snapshot Niveau 3 > 30 jours -> renouveler l'export chiffre.
  * Machine avec `Reboot requis = OUI` dans `maintenance-report.md` -> planifier le redemarrage.

### 3. Point d'avancement sur les projets actifs (`30_PROJETS/`)
* Parcourir les notes maitres en `status: actif` dans `30_PROJETS/it/` et `30_PROJETS/vie/`.
* Traiter au moins **1 element** de retro-documentation ou de tri en cours.
* Archiver vers `90_ARCHIVE/{it,vie}/` tout projet termine ou abandonne.

### 4. Cloture et priorites de la semaine
* Consigner 3 a 5 lignes de bilan + les 3 priorites de la semaine dans `40_CASQUETTES/journal/YYYY-MM.md`.
* Lancer `ops ssot` puis `ops push` si des fichiers CMDB ou `infra-ops` ont evolue.
