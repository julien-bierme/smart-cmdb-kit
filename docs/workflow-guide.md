# Guide opérationnel : Chaînes A/B, dépannage SSH et rituels

Ce guide décrit les flux de travail quotidiens de **Smart CMDB Kit** pour modifier l'infrastructure, amorcer un projet, rapatrier une intervention urgente et maintenir la documentation alignée sans surcharge mentale.

---

## 1. Chaîne A : Modifier un projet ou une configuration existante

La Chaîne A garantit qu'une modification traverse toujours le Workspace local, la cible de production et la forge centrale dans un ordre contrôlé :

```mermaid
flowchart LR
  E["1. Edition locale<br/>Workspace (code + infra-ops + docs)"]
  D["2. Verification<br/>ops diff &lt;projet&gt;"]
  P["3. Deploiement cible<br/>ops deploy (Niveau 1) ou Ansible (Niveau 2)"]
  G["4. Push groupe<br/>ops push (ssot-gen + anti-fuite)"]
  CI["5. Forgejo CI<br/>Pipeline A (Public) & Pipeline B (IA)"]

  E --> D --> P --> G --> CI
```

1. **Éditer dans le Workspace (`/workspace/`) :**
   * Code générique, `.conf.example` et `README.md` dans `<org>/<projet>/`.
   * Vraie `.conf`, secret `.vault.*` ou entrée `deploy-map.csv` dans `core/infra-ops/`.
   * Note maître projet, fiche machine ou lignes CSV (`inventory.csv`, `network-flows.csv`) dans `core/smart-cmdb/`.
2. **Contrôler l'écart puis déployer (Niveau 1) :**
   ```bash
   ops diff <projet>
   ops deploy <projet>     # Lance --dry-run puis demande confirmation
   ops diff <projet>       # Resultat attendu : 0 ecart(s)
   ```
   *(Pour le Niveau 2, lancer le playbook Ansible depuis le contrôleur en `--check --diff` puis en réel ; pour le Niveau 3 GUI, appliquer dans l'interface Web puis archiver un snapshot chiffré dans `core/infra-ops/snapshots/`.)*
3. **Régénérer la SSOT et pousser vers Forgejo :**
   ```bash
   ops push
   ```
   `ws-push.bash` propose automatiquement `ssot-gen.bash`, bloque toute fuite locale avant commit, affiche le `git diff` puis pousse vers Forgejo (déclenchant automatiquement les Pipelines A et B).

---

## 2. Chaîne B : Créer un nouveau projet de zéro

L'amorçage complet s'exécute depuis le cockpit interactif (`ops new`) ou directement en CLI :

```bash
proj-new.bash <org> <nom-kebab-case> --machine <short_name> [--public|--private] \
  --desc "Description courte"
```

### Séquence automatisée
1. **Contrôles préalables :** validation du format `kebab-case` ASCII, vérification de l'existence exacte de `<short_name>` dans `10_INFRA_DATA/inventory.csv` et absence de dossier existant.
2. **Création Forgejo (clé `admin`) :** création du dépôt via API REST.
3. **Squelette générique local :** clonage avec `core.filemode false`, génération de `.gitattributes` (`LF`), `.gitignore` Zero-Trust, `src/<nom>.conf.example`, `README.md` en 6 sections et copie du workflow Pipeline A si `--public`.
4. **Enregistrement `core/infra-ops/` :** création de `configs/<machine>/<nom>/` et ajout de 2 lignes squelettes dans `deployments/deploy-map.csv` avec **`actif=false`** (évite tout faux positif dans `drift-check` tant que le projet est en chantier).
5. **Documentation `core/smart-cmdb/` :** génération de la note maître `30_PROJETS/it/<nom>/<nom>.md` (6 sections + bloc `AUTO:DEPLOY_MAP`) et insertion du Wikilink `[[<nom>]]` dans la fiche machine cible.

Il ne reste plus qu'à compléter le code, adapter les chemins dans `deploy-map.csv`, passer `actif=true`, déclarer les flux dans `network-flows.csv`, puis suivre la **Chaîne A**.

---

## 3. Dépannage d'urgence en SSH (`sync-target pull`)

Lorsqu'un incident impose de corriger un script ou une configuration directement en SSH sur une machine cible, le retour à la normale suit 4 étapes rapides :

1. **Rapatrier le fichier modifié vers le Workspace :**
   ```bash
   ops pull <projet|machine>
   ```
   *(Par sécurité Zero-Trust, `sync-target pull` refuse systématiquement de rapatrier un fichier de type `vault` afin de ne jamais écrire un secret en clair sur le disque local.)*
2. **Inspecter exactement ce qui a changé :**
   ```bash
   git -C /workspace/core/infra-ops diff
   git -C /workspace/<org>/<projet> diff
   ```
3. **Réaligner la documentation :** consigner le symptôme, la cause racine et le correctif (via `/postmortem` ou dans la section 6 de la fiche projet).
4. **Valider et pousser :** vérifier `ops diff <projet>` (`0 ecart(s)`) puis lancer `ops push`.

---

## 4. Gouvernance des sessions IA : « 1 objectif = 1 conversation »

Pour éviter les discussions interminables sujettes à la perte de contexte et aux pistes abandonnées :

* **Phase de conception / arbitrage (IA Cloud ou locale) :** explorer les options, figer l'architecture, exécuter `/done` pour mettre à jour la note maître, puis fermer le fil.
* **Phase d'exécution (Agent local dans `/workspace/`) :** ouvrir une session neuve qui lit directement la note maître à jour et les fichiers CSV SSOT, sans traîner l'historique des essais précédents.

---

## 5. Catalogue des rituels opérationnels

Les procédures sont versionnées dans `00_SYSTEM/skills-process/` et partagées entre agents locaux et IA Cloud (pour le périmètre IT) :

| Commande | Périmètre | Objectif et séquence clé |
| :--- | :---: | :--- |
| **`/done`** | IT + Local | Clôture une session : enregistre uniquement les décisions structurelles finales dans la note maître, supprime les infos périmées, met à jour les CSV et produit un résumé court. *(Avec IA Cloud : génère un bloc Handoff en 3 parties prêt à appliquer.)* |
| **`/retrodoc`** | IT | Absorbe un ancien script ou service non documenté : sépare code générique (`.conf.example`, `README.md`) et prod (`infra-ops`, `deploy-map.csv`), rédige la fiche projet en 6 sections et ajoute les flux dans `network-flows.csv`. |
| **`/new-machine`** | IT | Intègre un nouvel hôte : ligne `inventory.csv`, fiche machine `<short-name>.md`, entrée `targets.vault.csv`, flux SSH initiaux dans `network-flows.csv` et régénération `ops ssot`. |
| **`/decommission`** | IT | Retrait Zero-Trust : passe `actif=false` dans `deploy-map.csv` et `status=desactive` dans les CSV, extrait de la colonne `point_filtrage` toutes les règles pare-feu et clés SSH à purger, puis archive la fiche vers `90_ARCHIVE/it/`. |
| **`/release-public`** | IT | Audit préalable à une publication Open-Source : vérification Zero-Trust, 6 sections `README.md`, complétude `.conf.example`, `bash -n`/`shellcheck` et pose de tag `vX.Y.Z`. |
| **`/postmortem`** | IT | Capitalise après une panne : fiche structurée *Symptôme -> Cause racine -> Correctif -> Mesure préventive* reliée à la machine ou au service impacté. |
| **`/triage-inbox`** | Local | Routine hebdomadaire sur `01_INBOX/` : résume les captures brutes, applique l'arbre de décision (Projet -> Casquette -> Garden -> Ressources), signale les notes de plus de 30 jours et soumet un tableau avant déplacement. |
| **`/weekly-review`** | Local | Revue complète (10-15 min) : `/triage-inbox`, lecture de `10_INFRA_DATA/generated/drift-report.md`, revue des projets actifs et ajustement des priorités. |


