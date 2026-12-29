---
type: skill-process
id: proc-triage-inbox
commande: /triage-inbox
scope: local
visibility: private
updated: 2026-12-29
tags:
  - system/procedure
  - local/inbox
---

# Procedure : Triage de la boite de capture (`/triage-inbox`)

## Objectif
Vider regulierement `01_INBOX/` (chaque semaine ou des que le dossier depasse 15 a 20 elements) sans laisser d'accumulations brutes ni casser l'ontologie du vault.

## Sequence d'execution (agent local dans le Workspace)

1. **Inventaire complet :**
   * Lister tous les fichiers de `01_INBOX/` avec leur date de creation/modification.
   * Consulter `AGENTS.md` et la liste des dossiers actifs dans `30_PROJETS/it/`, `30_PROJETS/vie/` et `40_CASQUETTES/`.
2. **Application de l'arbre de decision (dans l'ordre strict) :**
   1. Sert un projet actif ou planifie -> `30_PROJETS/it/<projet>/` ou `30_PROJETS/vie/<projet>/`.
   2. Releve d'une aire de responsabilite permanente -> `40_CASQUETTES/<casquette>/`.
   3. Reflexion personnelle, idee en incubation ou synthese de veille -> `50_GARDEN/{reflexions,idees,veille-visionnages}/`.
   4. Connaissance froide de reference -> `60_RESSOURCES/<theme>/`.
   5. **Expiration > 30 jours :** tout element brut non traite depuis plus de 30 jours est propose par defaut en `SUPPRIMER` ou `ARCHIVER`.
3. **Tableau de validation humaine (obligatoire avant toute ecriture) :**
   Produire un tableau recapitulatif :
   `| Fichier Inbox | Age (j) | Resume 1 ligne | Action (Deplacer/Fusionner/Supprimer) | Destination proposee |`
4. **Execution apres validation :**
   * Deplacer, renommer en `kebab-case`, appliquer le template adapte (`templates/it/` ou `templates/vie/`) ou fusionner dans la fiche cible.
   * Supprimer les fichiers traites de `01_INBOX/`.
   * Ne jamais deplacer de binaire lourd dans Git : laisser les binaires hors Git et creer uniquement une fiche Markdown avec `source_archive:`.
