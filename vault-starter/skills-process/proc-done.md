---
type: skill-process
id: proc-done
commande: /done
scope: global
visibility: gemini-it
updated: 2026-12-22
---

# Procedure : Cloture de session (`/done`)

## Objectif
Cloturer proprement une session de travail (IT ou Vie) en capitalisant
uniquement les faits durables et en supprimant les informations perimees, afin
de pouvoir fermer la conversation et repartir proprement a la suivante.

## Regles strictes
* Ne jamais empiler un recit chronologique brut dans les notes maitres.
* Toujours privilegier la mise a jour chirurgicale (remplacer l'ancien par le
  nouveau) pour eviter les contradictions.
* Ne jamais editer manuellement les blocs `<!-- AUTO:...:START -->` a
  `<!-- AUTO:...:END -->` : modifier les CSV sources a la place.
* Ne jamais inventer une valeur non validee pendant la session : marquer
  `[A_COMPLETER]`.

## Sequence d'execution (4 etapes obligatoires)

### 1. Decisions structurelles (Note maitre)
* Identifier uniquement les arbitrages definitifs pris durant la session.
* Mettre a jour la note maitre concernee (`30_PROJETS/it/<projet>/<projet>.md`,
  `30_PROJETS/vie/...` ou `40_CASQUETTES/...`) :
  * Ajouter une ligne datee dans `Journal des decisions structurelles`.
  * Actualiser les sections impactees et le champ YAML `updated`.

### 2. Impacts techniques et SSOT (si session IT)
* Verifier et proposer/appliquer les mises a jour necessaires dans :
  * `10_INFRA_DATA/inventory.csv` (12 colonnes)
  * `10_INFRA_DATA/network-flows.csv` (20 colonnes)
  * `core/infra-ops/deployments/deploy-map.csv` (9 colonnes)
  * Fiches `20_INFRA_DOCS/` strictement impactees (machines, services, conf, cmd).
* Si un CSV a change, rappeler d'executer `ssot-gen.bash`.

### 3. Nettoyage des contradictions et To-Do
* Supprimer ou corriger toute information devenue obsolete dans les notes
  touchees pendant la session.
* Cocher les taches terminees (`- [x]`) et ajouter les prochaines actions
  concretes (`- [ ]`) dans la note maitre et/ou la fiche machine.

### 4. Trace courte dans le journal mensuel
* Ouvrir `40_CASQUETTES/journal/YYYY-MM.md` (le creer depuis
  `tpl-journal-mensuel.md` s'il n'existe pas).
* Ajouter 3 a 5 puces factuelles sous la date du jour, prefixees par
  `[IT / <projet>]` ou `[Vie]`.

## Adaptation selon l'IA
* **Agent local (Nod / Claude Code / Hermes)** : appliquer les modifications
  dans le Workspace puis presenter un resume des fichiers modifies avant tout
  commit/push.
* **Gemini (lecture seule)** : generer un bloc unique intitule
  `## Handoff /done — YYYY-MM-DD` regroupant les 3 zones (Depot projet,
  `core/infra-ops/`, `core/smart-cmdb/` + entree journal) pret a etre
  applique en local, puis clore la conversation.