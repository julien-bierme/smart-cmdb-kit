---
type: projet-it
id: nom-projet
status: actif
visibility: gemini-it
repo_forgejo: linux/nom-projet
public_mirror: false
deploy_level: 1
machines:
  - "[[short-name]]"
created: YYYY-MM-DD
updated: YYYY-MM-DD
tags:
  - projet/it
---

# Projet : <Nom> (`nom-projet`)

## 1. Vue d'ensemble et objectif
[A_COMPLETER]

## 2. Problématique et cahier des charges
* **Besoin résolu :** [A_COMPLETER]
* **Contraintes Zero-Trust :** [A_COMPLETER]
* **Critères de validation :** [A_COMPLETER]

## 3. Architecture, flux et emplacements réels
* **Machines et services :** [[short-name]]
* **Schéma de flux :** voir `10_INFRA_DATA/generated/flux-par-projet.md`
* **Emplacements réels (`deploy-map.csv`) :**
<!-- AUTO:DEPLOY_MAP:START -->
<!-- AUTO:DEPLOY_MAP:END -->

## 4. Configuration complète
* **Paramètres `.conf` :** [A_COMPLETER]
* **Variables sensibles (vault) :** noms des clés uniquement.
* **Dépendances système :** [A_COMPLETER]

## 5. Procédure d'installation et de déploiement
```bash
ops diff nom-projet
ops deploy nom-projet
```

## 6. Exploitation, maintenance et décisions
* **Contrôles et journaux :** [A_COMPLETER]
* **Sauvegarde et restauration :** [A_COMPLETER]
* **Dépannage connu :** Aucun
* **Journal des décisions structurelles :**
  * `YYYY-MM-DD` : Initialisation.
* **To-Do :**
  - [ ] [A_COMPLETER]

<!-- PRIVATE -->
<!-- /PRIVATE -->
