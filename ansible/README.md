# Automatisation Niveau 2 (`ansible/`)

Socle Ansible prêt à l'emploi pour homogénéiser l'environnement terminal, Vim et la bibliothèque de scripts POSIX/Bash sur l'ensemble d'un parc Linux (`baseline_shell` v2 — compatible Debian 12/13 et Ubuntu Server 26).

## Architecture déployée (système global + surcharges locales)

Tous les fichiers sont déployés au niveau système pour l'ensemble des utilisateurs (`root` compris) sans réécrire les fichiers d'origine de la distribution. Un bloc `blockinfile` (`# BEGIN INFRA SHELL`) est injecté en fin de `/etc/skel/.bashrc` et de tous les `~/.bashrc` des comptes Bash existants afin de surpasser proprement les réglages par défaut.

| Chemin cible | Droits | Géré par Ansible | Rôle |
| :--- | :---: | :---: | :--- |
| `/etc/bashrc.d/00-common.bashrc` | `0644` | Oui | Session globale : `PS1` dynamique, historique, Readline, `less`/`man`, `shopt` |
| `/etc/bashrc.d/10-aliases.bashrc` | `0644` | Oui | Alias, fonctions interactives et aide dynamique (`ahelp`) |
| `/etc/bashrc.d/90-local.bashrc` | `0644` | Init (`force: false`) | Surcharges de session propres à la machine |
| `/etc/bashrc.d/99-local-aliases.bashrc` | `0644` | Init (`force: false`) | Alias et fonctions interactives propres à la machine |
| `/etc/profile.d/99-infra-shell.sh` | `0644` | Oui | Exporte `SH_LIB` et sert de filet de sécurité pour les comptes sans `~/.bashrc` |
| `/etc/vim/vimrc.local` | `0644` | Oui | Configuration Vim unifiée (`skip_defaults_vim = 1`, `set mouse=`, 2 espaces) |
| `/usr/local/lib/sh/common.sh` | `0755` | Oui | Bibliothèque 100% POSIX `/bin/sh` (charge automatiquement les modules ci-dessous) |
| `/usr/local/lib/sh/common-bash.bash` | `0755` | Oui | Extensions `/bin/bash` (mode strict, `ERR` trap, `flock`, tableaux, TCP natif) |
| `/usr/local/lib/sh/common-local.sh` | `0755` | Init (`force: false`) | Variables et fonctions POSIX locales à la machine |
| `/usr/local/lib/sh/common-local-bash.bash` | `0755` | Init (`force: false`) | Extensions Bash locales à la machine |

## Points clés

* **Prompt `PS1` dynamique (`FN_BUILD_PROMPT`)** :
  * `root` en bleu/cyan (`#`), compte `ansible` en rouge, autres comptes en vert/jaune.
  * Badges automatiques : code retour `[ERR:X]`, jobs en arrière-plan `[BG:N]`, tag d'environnement `[PROMPT_ENV]` et branche Git active.
* **Aide dynamique `ahelp`** : générée en temps réel par `awk` à partir des balises `# @cat` et des commentaires ` ## ` présents dans `10-aliases.bashrc` et `99-local-aliases.bashrc` (`ahelp [filtre]`, `ahelp -v [filtre]`, `ahelp -l`).
* **Bibliothèque hybride POSIX + Bash** : une seule ligne à sourcer dans tout script `/bin/sh` ou `/bin/bash` :
  ```sh
  . /usr/local/lib/sh/common.sh
  ```


En `/bin/sh`, seul le socle POSIX (`common.sh` + `common-local.sh`) est chargé. En `/bin/bash`, les extensions (`common-bash.bash` + `common-local-bash.bash`) s'activent automatiquement.

- **Politique d'historique** : historique horodaté (`5000`/`10000`) par défaut, ou désactivé à `0` (`HISTSIZE=0`, `unset HISTFILE`, purge `~/.bash_history`) pour les comptes déclarés dans `BASELINE_SHELL_NOHIST_USERS`.
    

## Variables principales (`roles/baseline_shell/defaults/main.yml`)

```yaml
BASELINE_PROMPT_ENV: ""              # Ex: "PROD", "CLOUD" (surchargeable en group_vars ou 90-local.bashrc)
BASELINE_SHELL_NOHIST_USERS: []      # Liste des comptes avec historique desactive a 0
BASELINE_SHELL_CLEANUP_LEGACY: true  # Nettoie les fichiers de baseline_shell v1 (~/.bashrc.d/common.sh, ~/.vimrc)
```

## Exécution et vérification

```shell
ansible-playbook -i inventory/hosts.yml ansible/playbooks/baseline-shell.yml --check --diff
ansible-playbook -i inventory/hosts.yml ansible/playbooks/baseline-shell.yml

# Tests rapides sur une cible
ahelp -v reseau
sh -c '. /usr/local/lib/sh/common.sh && FN_LOG_OK posix_ok'
bash -c '. /usr/local/lib/sh/common.sh && FN_UPPER bash_ok'
```
