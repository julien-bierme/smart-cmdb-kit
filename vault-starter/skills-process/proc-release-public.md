---
type: procedure
id: proc-release-public
commande: "/release-public"
scope: it
visibility: gemini-it
created: 2026-12-22
updated: 2026-12-22
tags:
  - system/procedure
  - it/release
---

# Procedure : `/release-public` (Audit avant publication publique)

## 1. Declenchement
Invoquee avant la premiere publication publique d'un projet ou la pose d'un tag de version (`vX.Y.Z`) sur GitLab.com, GitHub public et Google Drive `GITHUB_PUBLIC/`.

## 2. Checklist bloquante (Zero-Trust et qualite)
1. **Etancheite Zero-Trust :**
   * Aucun fichier `.conf` reel, `secrets.env`, `*.vault.*` ni cle privee suivi par Git.
   * Aucune adresse IP RFC1918 ou publique reelle, aucun domaine personnel (`acme.example`, `acme.example`), aucun chemin local (`/mnt/FIC`), aucun nom propre dans le code, les commentaires ou le `README.md`.
   * Presence d'un `.gitignore` excluant `*.conf`, `secrets.env`, `*.vault.*`, `*.secret`, `.env` et d'un `.gitattributes` imposant `LF`.
2. **Completude documentaire (`README.md`) :**
   * Verifier les 6 sections : Presentation, Architecture technique, Prerequis, Installation, Configuration (`.conf.example`), Exploitation et verification.
   * Verifier que `.conf.example` documente 100 % des variables attendues par le code (avec valeurs factices).
3. **Conformite code :**
   * Respect strict de `00_SYSTEM/normes-code-doc.md` (100 % ASCII, bannieres, Allman, `sysexits`).
   * Validation locale sans erreur : `bash -n <scripts>` et `shellcheck --severity=error <scripts>`.
4. **Configuration CI Forgejo :**
   * Presence de `.forgejo/workflows/publish-public.yml`.
   * Verification des secrets dans l'organisation Forgejo cible (`GITLAB_PAT`, `GITHB_PUBLIC_PAT`, `FORBIDDEN_PATTERNS`, `RCLONE_CONF_GDRIVE`).

## 3. Validation et pose de tag
1. Tester le sas anti-fuite sur une branche `test-*` si premier deploiement.
2. Pousser sur `main`, poser le tag annoté (`git tag -a v1.0.0 -m "Release v1.0.0" && git push origin v1.0.0`).
3. Verifier le passage au vert du Pipeline A et l'apparition sur GitLab, GitHub public et `GITHUB_PUBLIC/`.
