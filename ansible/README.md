# Automatisation Niveau 2 (`ansible/`)

Socle Ansible prêt à l'emploi pour homogénéiser l'environnement terminal de l'ensemble d'un parc Linux (`baseline_shell` v1).

## Ce que déploie `baseline_shell`
* **`~/.bashrc.d/common.sh`** (géré par Ansible) : ~18 alias et fonctions d'exploitation (`ll`, `dfh`, `duh`, `mkcd`, `ports`, `ipa`, `routes`, `myip`, `jerr`, `jlog`, `st`, `sfail`, `gs`, `gd`, `gl`, `reload`) et prompt `PS1` à code couleur selon la criticité (`root` rouge, `public` jaune/orange, `internal` vert/cyan).
* **`~/.bashrc.d/local.sh`** (jamais écrasé, `force: false`) : réservé aux personnalisations propres à chaque machine.
* **`~/.vimrc`** unifié : `set mouse=` (copier-coller terminal natif), numérotation, coloration syntaxique et indentation à 2 espaces.

## Variables principales (`defaults/main.yml`)
```yaml
BASELINE_USERS:
  - admin
BASELINE_PROMPT_ENV: "internal"   # Passer a "public" en group_vars pour les VM exposees
```

## Exécution depuis le contrôleur
```bash
ansible-playbook -i inventory/hosts.yml ansible/playbooks/baseline-shell.yml --check --diff
ansible-playbook -i inventory/hosts.yml ansible/playbooks/baseline-shell.yml
```
