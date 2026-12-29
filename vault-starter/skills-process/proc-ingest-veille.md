---
type: skill-process
id: proc-ingest-veille
commande: /veille
scope: local
visibility: private
updated: 2026-12-29
tags:
  - system/procedure
  - local/veille
---

# Procedure : Digestion d'une source de veille (`/veille`)

## Objectif
Transformer une source longue (video, article, podcast, documentation ou PDF technique) en note courte, actionnable et reliee au graphe Obsidian, sans recopier passivement la source.

## Regles
* **Zero binaire dans Git :** si la source est un PDF/manuel stocke hors Git, referencer son chemin exact dans le champ YAML `source_archive:` sans le copier dans `core/smart-cmdb/`.
* **Confidentialite :** `visibility: private` par defaut (hors miroir Drive).

## Sequence d'execution
1. **Qualification de la destination :**
   * Reflexion / decouverte / article ou video d'actualite -> `50_GARDEN/veille-visionnages/<sujet-kebab>.md` (modele `tpl-note-veille.md`).
   * Reference technique durable (cours, referentiel technique) -> `60_RESSOURCES/<theme>/<sujet-kebab>.md`.
2. **Synthese structuree :**
   * Extraire 3 a 5 idees cles concretes (pas de resume fleuve).
   * Identifier explicitement les points actionnables et ajouter les Wikilinks `[[...]]` vers les projets (`30_PROJETS/`) ou casquettes (`40_CASQUETTES/`) impactes.
   * Ajouter une tache `- [ ]` dans la note maitre du projet concerne si une action concrete decoule de la veille.
3. **Nettoyage :**
   * Si le lien ou extrait venait de `01_INBOX/`, supprimer la capture brute d'origine.
