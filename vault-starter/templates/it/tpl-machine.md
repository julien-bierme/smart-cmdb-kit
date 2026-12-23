---
type: machine
id: short-name
site: "[[site-exemple]]"
status: actif
criticality: haute
deploy_level: 1
visibility: gemini-it
updated: YYYY-MM-DD
---

# Machine : short-name

## 1. Objectif et rôle
* **Rôle principal :** [A_COMPLETER]
* **Attributs d'autorité :** voir `10_INFRA_DATA/inventory.csv`.

## 2. Accès et utilisateurs
| Utilisateur | Rôle / Usage | Sudo | Accès SSH |
| :--- | :--- | :---: | :--- |
| `admin` | Administration interactive | Oui | Clé Ed25519 (VPN uniquement) |
| `ansible` | Contrôleur autonome | Restreint | Clé Ed25519 (`from=IP`) |

## 3. Services et projets hébergés
* [[service-exemple]]
* Projets rattachés :
  * [A_COMPLETER]

## 4. Fichiers déployés (auto-généré depuis `deploy-map.csv`)
<!-- AUTO:DEPLOY_MAP:START -->
<!-- AUTO:DEPLOY_MAP:END -->

## 5. Flux réseau associés (auto-généré depuis `network-flows.csv`)
<!-- AUTO:FLOWS:START -->
<!-- AUTO:FLOWS:END -->

## 6. Commandes d'exploitation courantes
* Snippets liés : [[cmd-exemple]]

## 7. To-Do
- [ ] [A_COMPLETER]
