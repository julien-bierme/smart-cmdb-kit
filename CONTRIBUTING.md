# Contribuer à `smart-cmdb-kit`

Les contributions (correctifs, améliorations de rôles Ansible, nouveaux templates ou clarifications documentaires) sont les bienvenues sous réserve de respecter strictement les règles Zero-Trust et les normes d'écriture du projet.

---

## 1. Règles Zero-Trust obligatoires (Pipeline A *Fail-Closed*)

Toute Pull Request / Merge Request doit respecter l'ensemble de ces verrous :

1. **Adressage RFC 2544 uniquement :** utilisez exclusivement la plage de test `198.18.0.0/15` (ex. `198.18.10.10`, `198.18.120.10`) et les noms d'hôtes fictifs d'`acme-lab` (`ctrl-hq-01`, `pve-hq-01`, `forge-hq`, `cloud-web-01`, `cloud-mon-01`, `siem-dr-01`, `pbs-dr-01`). **Aucune adresse RFC 1918 ni adresse IP publique réelle.**
2. **Aucun fichier privé :** ne jamais inclure de `.conf` brut (utiliser `.conf.example` ou `.conf.j2`), de fichier `.vault.*`, de `secrets.env`, de `.vault_pass` ni de clé privée.
3. **Placeholders compatibles `gitleaks` :** pour tout exemple de mot de passe ou jeton dans un `.example`, utiliser un marqueur court à faible entropie tel que `'<CHANGE_ME>'` afin de ne pas déclencher de faux positif d'entropie sur l'historique Git.
4. **Scripts publics autonomes :** les scripts de `bin/` et `controller/` doivent rester 100 % autonomes (aucune dépendance obligatoire vers `/usr/local/lib/sh/common.sh`).

---

## 2. Normes d'écriture (`vault-starter/normes-code-doc.md`)

* **Code (`bin/*.bash`, `controller/*.bash`, `ansible/**/*.yml`) :**
  * 100 % ASCII (aucun accent dans le code, les commentaires ni les messages affichés).
  * Indentation 2 espaces (jamais de tabulation), style Allman (`then`, `do`, `{` sur la ligne suivante), largeur max 80 caractères.
  * Entête 80 caractères, bannières `DEBUT` (40c) et `FIN` (80c), bloc `# Dependances #`, variables en `MAJUSCULES_SNAKE_CASE`, fonctions en `FN_MAJUSCULES` documentées au format `shdoc`, codes retour `sysexits.h`, options `-h`, `-v` et `--dry-run` (pour tout script modifiant l'état).
* **Documentation (`README.md`, `docs/*.md`, `vault-starter/*.md`) :**
  * Français standard clair et structuré, fichiers IT nommés en `kebab-case` ASCII.
  * Frontmatter YAML normalisé sur les templates et procédures (`type: skill-process` pour toute procédure dans `vault-starter/skills-process/`).

---

## 3. Contrôles locaux avant soumission

Exécutez cette vérification à la racine du dépôt avant tout commit :

```bash
# 1. Syntaxe Bash et ShellCheck sur tous les scripts
for S in bin/*.bash controller/*.bash
do
  bash -n "$S"
  shellcheck --severity=error "$S"
done

# 2. Validation YAML sur Ansible et CI
python3 -c '
import yaml, glob
paths = (
    glob.glob("ansible/**/*.yml", recursive=True)
    + glob.glob("ansible/**/*.yml.example", recursive=True)
    + glob.glob("ci-templates/*.yml.example")
)
for p in paths:
    yaml.safe_load(open(p))
print(f"[OK] {len(paths)} fichiers YAML valides")
'

# 3. Controle gitleaks (si installe)
gitleaks detect --source . --redact
```
