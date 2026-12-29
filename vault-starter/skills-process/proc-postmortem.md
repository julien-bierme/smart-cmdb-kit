---
type: skill-process
id: proc-postmortem
commande: "/postmortem"
scope: it
visibility: gemini-it
created: 2026-12-22
updated: 2026-12-22
tags:
  - system/procedure
  - it/incident
---

# Procedure : `/postmortem` (Capitalisation apres incident)

## 1. Declenchement
Invoquee apres une panne, un blocage CI critique ou un depannage long afin de transformer le diagnostic en connaissance exploitable sans conserver le bruit de debug.

## 2. Structure obligatoire de la fiche
Creer la note dans le dossier du projet impacte (`30_PROJETS/it/<projet>/postmortem-YYYY-MM-DD-<sujet>.md`) ou relier son resume dans la section `Depannage connu` de la fiche machine/service concernee :

1. **Symptome et impact :** horodatage, machines/services touches (`[[...]]`), mode de detection, duree d'indisponibilite.
2. **Cause racine :** explication factuelle et verifiee (exclure les hypotheses invalidees).
3. **Correctif applique :** commandes exactes, fichiers modifies, commits associes.
4. **Mesures preventives :** regle pare-feu, controle `drift-check`, test CI, mise a jour de fiche ou tache `To-Do` ajoutee.

## 3. Cloture
Relier le postmortem depuis la fiche machine/projet concernee et enchainer si besoin sur `/done`.
