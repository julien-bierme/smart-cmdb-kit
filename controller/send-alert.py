#!/usr/bin/env python3
#
# Auteur       : Julien Bierme
# Fichier      : send-alert.py
# Description  : Client d'alerte SMTP STARTTLS HTML/texte (stdlib Python).
# Usage        : send-alert.py --tag <TAG> --subject <SUJET> [--body <TXT>]
#                [--body-file <FIC>] [--conf <FIC>] [--env-file <FIC>]
#                [--to <EMAIL>] [--plain-only] [--save-html <FIC>]
#                [--dry-run] [-h] [-v]
# Dependances  : python3 (stdlib: os, re, sys, ssl, html, socket, smtplib, email)
#
################################################################################

# ------------------------------------ #
#    DEBUT      send-alert.py          #
# ------------------------------------ #

# Dependances #

import html
import os
import re
import smtplib
import socket
import ssl
import sys
from email.message import EmailMessage
from email.utils import formataddr, formatdate, make_msgid

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT = "send-alert"
VERSION_SCRIPT = "1.1.0"

# Codes retour conformes a sysexits.h
EX_OK = 0
EX_USAGE = 64
EX_DATAERR = 65
EX_NOINPUT = 66
EX_UNAVAILABLE = 69
EX_IOERR = 74
EX_TEMPFAIL = 75
EX_CONFIG = 78

SCRIPT_DIR = os.path.dirname(os.path.realpath(__file__))
SYSTEM_CONF = "/etc/infra-alerts/send-alert.conf"
LOCAL_CONF = os.path.join(SCRIPT_DIR, "send-alert.conf")

CONF_MAP = {
  "SMTP_HOST": "smtp.email.eu-frankfurt-1.oci.oraclecloud.com",
  "SMTP_PORT": "587",
  "SMTP_TIMEOUT": "15",
  "SMTP_TLS_MODE": "starttls",
  "SMTP_USER": "",
  "SMTP_PASS": "",
  "SMTP_FROM": "",
  "SMTP_FROM_NAME": "Infra Alerts",
  "SMTP_TO": "",
  "ALERT_ENABLED": "true",
  "ALERT_PREFIX": "INFRA",
  "ALERT_ENV_FILE": "",
}

MODE_DRY_RUN = False
MODE_PLAIN_ONLY = False
ARG_CONF = ""
ARG_ENV_FILE = ""
ARG_TAG = "INFO"
ARG_SUBJECT = ""
ARG_BODY = ""
ARG_BODY_FILE = ""
ARG_TO = ""
ARG_SAVE_HTML = ""

# ---------------------------------------------------------------------------- #
# Fonctions                                                                    #
# ---------------------------------------------------------------------------- #

# @description Affiche l'aide CLI du script.
# @arg Aucun.
# @stdout Texte d'aide.
# @exitcode 0 Toujours.
# @example FN_AIDE()
def FN_AIDE():
  print("Usage : " + NOM_SCRIPT + " [options]")
  print("  --tag <TAG>        Etiquette objet (CRITICAL, DRIFT, UPDATES, BTC)")
  print("  --subject <TXT>    Objet court de l'alerte (obligatoire)")
  print("  --body <TXT>       Corps texte ou Markdown de l'alerte")
  print("  --body-file <FIC>  Fichier texte/Markdown ('-' pour stdin)")
  print("  --conf <FIC>       Fichier send-alert.conf")
  print("  --env-file <FIC>   Fichier secrets SMTP (SMTP_USER, SMTP_PASS...)")
  print("  --to <EMAIL>       Surcharge destinataire (separes par virgules)")
  print("  --plain-only       Envoie uniquement text/plain (desactive HTML)")
  print("  --save-html <FIC>  Sauvegarde le rendu HTML localement")
  print("  --dry-run          Affiche le resume sans ouvrir de connexion SMTP")
  print("  -h, --help         Affiche cette aide")
  print("  -v, --version      Affiche la version")

# @description Affiche une erreur sur stderr et quitte avec un code sysexits.
# @arg CODE int Code de sortie sysexits.
# @arg MSG string Message d'erreur.
# @stdout Aucun (ecrit sur stderr).
# @exitcode CODE Code transmis.
# @example FN_ANOMALIE(EX_USAGE, "Option inconnue")
def FN_ANOMALIE(CODE, MSG):
  sys.stderr.write("[ERREUR] " + MSG + "\n")
  sys.exit(CODE)

# @description Charge un fichier cle=valeur simple dans CONF_MAP.
# @arg CHEMIN string Chemin du fichier .conf ou .env.
# @arg OBLIGATOIRE bool True si l'absence du fichier doit bloquer.
# @return Aucun (met a jour CONF_MAP).
# @example FN_CHARGER_KV("/etc/infra-alerts/smtp.env", True)
def FN_CHARGER_KV(CHEMIN, OBLIGATOIRE):
  if not CHEMIN:
    return
  if not os.path.isfile(CHEMIN):
    if OBLIGATOIRE:
      FN_ANOMALIE(EX_NOINPUT, "Fichier introuvable : " + CHEMIN)
    return
  try:
    with open(CHEMIN, "r", encoding="utf-8") as FIC:
      for LIGNE in FIC:
        PROPRE = LIGNE.strip()
        if not PROPRE or PROPRE.startswith("#"):
          continue
        if PROPRE.startswith("export "):
          PROPRE = PROPRE[7:].strip()
        if "=" not in PROPRE:
          continue
        CLE, VAL = PROPRE.split("=", 1)
        CLE = CLE.strip()
        VAL = VAL.strip()
        if len(VAL) >= 2 and VAL[0] == VAL[-1] and VAL[0] in ("'", '"'):
          VAL = VAL[1:-1]
        CONF_MAP[CLE] = VAL
  except OSError as ERR:
    FN_ANOMALIE(EX_IOERR, "Lecture impossible (" + CHEMIN + ") : " + str(ERR))

# @description Applique les variables d'environnement prioritaires (CI / CLI).
# @arg Aucun.
# @return Aucun (met a jour CONF_MAP).
# @example FN_APPLIQUER_ENV()
def FN_APPLIQUER_ENV():
  for CLE in list(CONF_MAP.keys()):
    VAL_ENV = os.environ.get(CLE)
    if VAL_ENV is not None and VAL_ENV != "":
      CONF_MAP[CLE] = VAL_ENV

# @description Lit le corps du message depuis --body, --body-file ou stdin.
# @arg Aucun.
# @return string Contenu brut texte ou Markdown.
# @example CORPS = FN_LIRE_CORPS()
def FN_LIRE_CORPS():
  if ARG_BODY_FILE == "-":
    return sys.stdin.read()
  if ARG_BODY_FILE:
    if not os.path.isfile(ARG_BODY_FILE):
      FN_ANOMALIE(EX_NOINPUT, "Fichier corps introuvable : " + ARG_BODY_FILE)
    try:
      with open(ARG_BODY_FILE, "r", encoding="utf-8", errors="replace") as FIC:
        return FIC.read()
    except OSError as ERR:
      FN_ANOMALIE(EX_IOERR, "Lecture corps impossible : " + str(ERR))
  if ARG_BODY:
    return ARG_BODY
  if not sys.stdin.isatty():
    return sys.stdin.read()
  return "(Aucun detail fourni)"

# @description Choisit la palette de couleurs du bandeau selon tag et sujet.
# @arg TAG_UP string Tag en majuscules.
# @arg SUJET string Objet du message.
# @return tuple (couleur_fond, couleur_badge_bg, couleur_badge_fg).
# @example BG, BBG, BFG = FN_THEME_COULEUR("DRIFT", "0 derive")
def FN_THEME_COULEUR(TAG_UP, SUJET):
  SUJ_LOW = SUJET.lower()
  if TAG_UP in ("CRITICAL", "CRITIQUE", "ERROR", "ECHEC"):
    return ("#991b1b", "#fee2e2", "#991b1b")
  if TAG_UP == "DRIFT":
    if re.search(r"\b0\s+derive", SUJ_LOW) or "conforme" in SUJ_LOW:
      return ("#166534", "#dcfce7", "#166534")
    return ("#b45309", "#fef3c7", "#92400e")
  if TAG_UP == "UPDATES":
    if re.search(r"\b0\s+paquet", SUJ_LOW) and re.search(r"\b0\s+reboot", SUJ_LOW):
      return ("#1e40af", "#dbeafe", "#1e40af")
    return ("#1d4ed8", "#dbeafe", "#1e3a8a")
  if TAG_UP == "BTC":
    return ("#c2410c", "#ffedd5", "#9a3412")
  return ("#1e293b", "#e2e8f0", "#1e293b")

# @description Nettoie les wikilinks Obsidian pour la version text/plain.
# @arg TEXTE string Contenu Markdown source.
# @return string Version texte lisible.
# @example PLAIN = FN_NETTOYER_PLAIN(CORPS)
def FN_NETTOYER_PLAIN(TEXTE):
  PROPRE = re.sub(r"\[\[([^\]|]+)\|([^\]]+)\]\]", r"\2", TEXTE)
  PROPRE = re.sub(r"\[\[([^\]]+)\]\]", r"\1", PROPRE)
  return PROPRE

# @description Formate une portion inline Markdown en HTML securise.
# @arg TEXTE string Texte brut inline.
# @return string HTML echappe avec bold, code et wikilinks propres.
# @example OUT = FN_INLINE_HTML("**OK** `pve1`")
def FN_INLINE_HTML(TEXTE):
  TMP = re.sub(r"\[\[([^\]|]+)\|([^\]]+)\]\]", r"\2", TEXTE)
  TMP = re.sub(r"\[\[([^\]]+)\]\]", r"\1", TMP)
  ESC = html.escape(TMP, quote=True)
  ESC = re.sub(
    r"`([^`]+)`",
    r'<code style="background:#f1f5f9;color:#0f172a;padding:1px 5px;'
    r'border-radius:4px;font-family:Consolas,Menlo,monospace;'
    r'font-size:12px;">\1</code>',
    ESC,
  )
  ESC = re.sub(
    r"\*\*([^*]+)\*\*",
    r'<strong style="color:#0f172a;">\1</strong>',
    ESC,
  )
  return ESC

# @description Retourne un badge HTML colore pour les statuts et listes de ports.
# @arg CELL_RAW string Valeur brute d'une cellule de tableau.
# @return string HTML formate.
# @example HTML_CELL = FN_CELLULE_HTML("`OK`")
def FN_CELLULE_HTML(CELL_RAW):
  NET = CELL_RAW.strip()
  NET = re.sub(r"\[\[([^\]|]+)\|([^\]]+)\]\]", r"\2", NET)
  NET = re.sub(r"\[\[([^\]]+)\]\]", r"\1", NET)
  SANS_BT = NET.strip("`").strip()
  UP = SANS_BT.upper()

  BADGE_MAP = {
    "OK": ("#dcfce7", "#166534"),
    "CONFORME": ("#dcfce7", "#166534"),
    "AUCUN": ("#f1f5f9", "#64748b"),
    "NON": ("#f1f5f9", "#64748b"),
    "SKIPPED": ("#f1f5f9", "#475569"),
    "INACTIF": ("#f1f5f9", "#475569"),
    "DERIVE": ("#fef3c7", "#92400e"),
    "REMEDIATE": ("#fef3c7", "#92400e"),
    "WARN": ("#fef3c7", "#92400e"),
    "WARNING": ("#fef3c7", "#92400e"),
    "OUI": ("#ffedd5", "#9a3412"),
    "ECHEC": ("#fee2e2", "#991b1b"),
    "FAILED": ("#fee2e2", "#991b1b"),
    "ERROR": ("#fee2e2", "#991b1b"),
    "CRITICAL": ("#fee2e2", "#991b1b"),
    "CRITIQUE": ("#fee2e2", "#991b1b"),
  }

  if UP in BADGE_MAP:
    BG, FG = BADGE_MAP[UP]
    LABEL = html.escape(SANS_BT)
    return (
      '<span style="display:inline-block;padding:2px 8px;border-radius:12px;'
      'background:' + BG + ';color:' + FG + ';font-size:11px;'
      'font-weight:700;letter-spacing:0.3px;">' + LABEL + '</span>'
    )

  if re.match(r"^(tcp|udp)/\d+([,\s]+(tcp|udp)/\d+)*$", SANS_BT):
    ITEMS = re.split(r"[,\s]+", SANS_BT)
    CHIPS = []
    for IT in ITEMS:
      if not IT:
        continue
      CHIPS.append(
        '<span style="display:inline-block;margin:1px 2px 1px 0;'
        'padding:1px 5px;border-radius:4px;background:#eef2ff;color:#3730a3;'
        'font-family:Consolas,Menlo,monospace;font-size:10px;">'
        + html.escape(IT) + '</span>'
      )
    return "".join(CHIPS)

  return FN_INLINE_HTML(CELL_RAW)

# @description Convertit un tableau Markdown en tableau HTML responsive.
# @arg LIGNES list Lignes brutes du tableau Markdown.
# @return string Bloc HTML complet.
# @example HTML_TBL = FN_TABLEAU_HTML(BUF_TBL)
def FN_TABLEAU_HTML(LIGNES):
  if len(LIGNES) < 2:
    return ""

  def FN_SPLIT_ROW(ROW):
    R = ROW.strip()
    if R.startswith("|"):
      R = R[1:]
    if R.endswith("|"):
      R = R[:-1]
    return [C.strip() for C in R.split("|")]

  HEADERS = FN_SPLIT_ROW(LIGNES[0])
  ALIGN_LINE = FN_SPLIT_ROW(LIGNES[1])
  ALIGNS = []
  for A in ALIGN_LINE:
    if A.startswith(":") and A.endswith(":"):
      ALIGNS.append("center")
    elif A.endswith(":"):
      ALIGNS.append("right")
    else:
      ALIGNS.append("left")

  while len(ALIGNS) < len(HEADERS):
    ALIGNS.append("left")

  PARTS = [
    '<div style="overflow-x:auto;margin:10px 0 18px 0;'
    'border:1px solid #e2e8f0;border-radius:8px;">',
    '<table cellpadding="0" cellspacing="0" border="0" '
    'style="width:100%;border-collapse:collapse;font-size:12px;">',
    '<thead><tr style="background:#f8fafc;border-bottom:2px solid #cbd5e1;">',
  ]
  for IDX_C, H_TXT in enumerate(HEADERS):
    AL = ALIGNS[IDX_C]
    PARTS.append(
      '<th style="padding:8px 10px;text-align:' + AL + ';color:#334155;'
      'font-weight:700;font-size:11px;text-transform:uppercase;'
      'letter-spacing:0.4px;white-space:nowrap;">'
      + html.escape(H_TXT) + '</th>'
    )
  PARTS.append('</tr></thead><tbody>')

  DATA_ROWS = LIGNES[2:]
  for IDX_R, ROW in enumerate(DATA_ROWS):
    COLS = FN_SPLIT_ROW(ROW)
    BG_ROW = "#ffffff" if (IDX_R % 2 == 0) else "#f8fafc"
    BORDER_B = "border-bottom:1px solid #e2e8f0;" if IDX_R < len(DATA_ROWS) - 1 else ""
    PARTS.append('<tr style="background:' + BG_ROW + ';' + BORDER_B + '">')
    for IDX_C in range(len(HEADERS)):
      VAL = COLS[IDX_C] if IDX_C < len(COLS) else ""
      AL = ALIGNS[IDX_C]
      STYLE_TD = (
        'padding:7px 10px;text-align:' + AL + ';vertical-align:middle;'
        'color:#1e293b;line-height:1.45;'
      )
      if IDX_C == 0:
        STYLE_TD += 'font-weight:600;white-space:nowrap;'
      PARTS.append('<td style="' + STYLE_TD + '">' + FN_CELLULE_HTML(VAL) + '</td>')
    PARTS.append('</tr>')

  PARTS.append('</tbody></table></div>')
  return "".join(PARTS)

# @description Extrait des paires KPI depuis une ligne de puce synthese.
# @arg TEXTE string Corps Markdown complet.
# @return list Liste de tuples (label, valeur).
# @example KPIS = FN_EXTRAIRE_KPIS(CORPS)
def FN_EXTRAIRE_KPIS(TEXTE):
  KPIS = []
  PAT_PAIR = re.compile(r"\*\*([^*:]+?)\s*:\*\*\s*([^|\n]+)")
  for LIGNE in TEXTE.splitlines():
    PROPRE = LIGNE.strip()
    if not (PROPRE.startswith("* ") or PROPRE.startswith("- ")):
      continue
    if " | " in PROPRE and len(PAT_PAIR.findall(PROPRE)) >= 2:
      for K, V in PAT_PAIR.findall(PROPRE):
        KPIS.append((K.strip(), V.strip().strip("`")))
    elif PROPRE.lower().startswith(("* **synthese", "- **synthese")):
      RESTE = re.sub(r"^[\*\-]\s*\*\*[^*]+\*\*\s*", "", PROPRE)
      for SEG in RESTE.split(","):
        M_NUM = re.match(r"^\s*(\d+)\s+(.+?)\s*$", SEG)
        if M_NUM:
          KPIS.append((M_NUM.group(2).strip(), M_NUM.group(1)))
  return KPIS[:4]

# @description Rend le corps Markdown en HTML epure compatible clients mail.
# @arg TEXTE string Corps Markdown brut.
# @return string Fragments HTML du contenu.
# @example BODY_HTML = FN_MARKDOWN_VERS_HTML(CORPS)
def FN_MARKDOWN_VERS_HTML(TEXTE):
  LIGNES = TEXTE.replace("\r\n", "\n").splitlines()
  OUT = []
  BUF_TBL = []
  BUF_UL = []
  BUF_CODE = []
  IN_CODE = False

  def FN_FLUSH_TBL():
    if BUF_TBL:
      OUT.append(FN_TABLEAU_HTML(BUF_TBL))
      BUF_TBL.clear()

  def FN_FLUSH_UL():
    if BUF_UL:
      OUT.append('<ul style="margin:6px 0 14px 0;padding-left:18px;color:#334155;">')
      for ITEM in BUF_UL:
        OUT.append(
          '<li style="margin:3px 0;line-height:1.5;font-size:13px;">'
          + ITEM + '</li>'
        )
      OUT.append('</ul>')
      BUF_UL.clear()

  def FN_FLUSH_CODE():
    if BUF_CODE:
      BLOC = html.escape("\n".join(BUF_CODE))
      OUT.append(
        '<pre style="background:#0f172a;color:#e2e8f0;padding:12px 14px;'
        'border-radius:8px;font-family:Consolas,Menlo,monospace;font-size:12px;'
        'line-height:1.5;overflow-x:auto;margin:10px 0 14px 0;">'
        + BLOC + '</pre>'
      )
      BUF_CODE.clear()

  for LIGNE in LIGNES:
    S = LIGNE.strip()
    if S.startswith("```"):
      FN_FLUSH_TBL()
      FN_FLUSH_UL()
      if IN_CODE:
        FN_FLUSH_CODE()
        IN_CODE = False
      else:
        IN_CODE = True
      continue
    if IN_CODE:
      BUF_CODE.append(LIGNE)
      continue

    if S.startswith("|") and S.endswith("|"):
      FN_FLUSH_UL()
      BUF_TBL.append(S)
      continue
    FN_FLUSH_TBL()

    if not S:
      FN_FLUSH_UL()
      continue

    if S.startswith("# "):
      FN_FLUSH_UL()
      continue
    if S.startswith("## "):
      FN_FLUSH_UL()
      TITRE = S[3:].strip()
      OUT.append(
        '<h2 style="margin:18px 0 8px 0;padding-bottom:5px;'
        'border-bottom:1px solid #e2e8f0;font-size:14px;font-weight:700;'
        'color:#0f172a;">' + FN_INLINE_HTML(TITRE) + '</h2>'
      )
      continue
    if S.startswith("### "):
      FN_FLUSH_UL()
      TITRE = S[4:].strip()
      OUT.append(
        '<h3 style="margin:14px 0 6px 0;font-size:13px;font-weight:700;'
        'color:#334155;">' + FN_INLINE_HTML(TITRE) + '</h3>'
      )
      continue
    if S.startswith("* ") or S.startswith("- "):
      BUF_UL.append(FN_INLINE_HTML(S[2:].strip()))
      continue

    FN_FLUSH_UL()
    OUT.append(
      '<p style="margin:6px 0 10px 0;font-size:13px;line-height:1.55;'
      'color:#334155;">' + FN_INLINE_HTML(S) + '</p>'
    )

  FN_FLUSH_TBL()
  FN_FLUSH_UL()
  FN_FLUSH_CODE()
  return "\n".join(OUT)

# @description Enveloppe le rapport dans un gabarit HTML complet responsive.
# @arg TAG_UP string Tag majuscules.
# @arg SUJET_COURT string Sujet sans prefixe.
# @arg CORPS_MD string Corps Markdown source.
# @return string Document HTML complet.
# @example DOC_HTML = FN_CONSTRUIRE_HTML("DRIFT", "0 derive", CORPS)
def FN_CONSTRUIRE_HTML(TAG_UP, SUJET_COURT, CORPS_MD):
  HDR_BG, BADGE_BG, BADGE_FG = FN_THEME_COULEUR(TAG_UP, SUJET_COURT)
  PREFIX = CONF_MAP["ALERT_PREFIX"].strip()
  BADGE_TXT = (PREFIX + "-" + TAG_UP) if PREFIX else TAG_UP
  HOTE = socket.gethostname()
  DATE_TXT = formatdate(localtime=True)

  KPIS = FN_EXTRAIRE_KPIS(CORPS_MD)
  KPI_HTML = ""
  if KPIS:
    WIDTH_PCT = str(int(100 / len(KPIS)))
    CELLS = []
    for LABEL, VAL in KPIS:
      CELLS.append(
        '<td style="width:' + WIDTH_PCT + '%;padding:4px;vertical-align:top;">'
        '<div style="background:#f8fafc;border:1px solid #e2e8f0;'
        'border-radius:8px;padding:10px 12px;text-align:center;">'
        '<div style="font-size:20px;font-weight:800;color:#0f172a;'
        'line-height:1.1;">' + html.escape(VAL) + '</div>'
        '<div style="font-size:10px;color:#64748b;text-transform:uppercase;'
        'letter-spacing:0.4px;margin-top:4px;">'
        + html.escape(LABEL) + '</div></div></td>'
      )
    KPI_HTML = (
      '<table cellpadding="0" cellspacing="0" border="0" '
      'style="width:100%;margin:0 0 14px 0;border-collapse:collapse;"><tr>'
      + "".join(CELLS) + '</tr></table>'
    )

  CONTENU_HTML = FN_MARKDOWN_VERS_HTML(CORPS_MD)

  return (
    '<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width,initial-scale=1">'
    '<title>' + html.escape(SUJET_COURT) + '</title></head>'
    '<body style="margin:0;padding:16px 8px;background:#f1f5f9;'
    'font-family:-apple-system,BlinkMacSystemFont,Segoe UI,Roboto,Arial,sans-serif;">'
    '<table cellpadding="0" cellspacing="0" border="0" align="center" '
    'style="width:100%;max-width:860px;background:#ffffff;border-radius:10px;'
    'overflow:hidden;border:1px solid #e2e8f0;">'
    '<tr><td style="background:' + HDR_BG + ';padding:18px 22px;color:#ffffff;">'
    '<div style="margin-bottom:8px;">'
    '<span style="display:inline-block;padding:3px 9px;border-radius:12px;'
    'background:' + BADGE_BG + ';color:' + BADGE_FG + ';font-size:11px;'
    'font-weight:800;letter-spacing:0.5px;">' + html.escape(BADGE_TXT) + '</span>'
    '<span style="margin-left:10px;font-size:11px;color:#e2e8f0;">'
    'Hote : ' + html.escape(HOTE) + '</span></div>'
    '<div style="font-size:18px;font-weight:700;line-height:1.3;">'
    + html.escape(SUJET_COURT) + '</div></td></tr>'
    '<tr><td style="padding:18px 22px;">'
    + KPI_HTML + CONTENU_HTML +
    '</td></tr>'
    '<tr><td style="background:#f8fafc;border-top:1px solid #e2e8f0;'
    'padding:12px 22px;font-size:11px;color:#64748b;">'
    'Notification automatique &bull; ' + html.escape(HOTE) + ' &bull; '
    + html.escape(DATE_TXT) + ' &bull; send-alert v' + VERSION_SCRIPT
    + '</td></tr></table></body></html>'
  )

# @description Construit l'EmailMessage multipart (text/plain + text/html).
# @arg SUJET_FINAL string Objet complet avec prefixe.
# @arg TAG_UP string Tag majuscules.
# @arg SUJET_COURT string Sujet sans prefixe.
# @arg CORPS_MD string Corps brut Markdown/texte.
# @arg DEST string Destinataire(s) separes par virgules.
# @return tuple (EmailMessage, string_html_ou_vide).
# @example MSG, H = FN_CONSTRUIRE_MSG("[INFRA-DRIFT] OK", "DRIFT", "OK", C, D)
def FN_CONSTRUIRE_MSG(SUJET_FINAL, TAG_UP, SUJET_COURT, CORPS_MD, DEST):
  MSG = EmailMessage()
  FROM_ADDR = CONF_MAP["SMTP_FROM"]
  FROM_NAME = CONF_MAP["SMTP_FROM_NAME"].strip()
  if FROM_NAME:
    MSG["From"] = formataddr((FROM_NAME, FROM_ADDR))
  else:
    MSG["From"] = FROM_ADDR
  MSG["To"] = DEST
  MSG["Subject"] = SUJET_FINAL
  MSG["Date"] = formatdate(localtime=True)
  MSG["Message-ID"] = make_msgid(domain=socket.getfqdn())
  MSG["Auto-Submitted"] = "auto-generated"
  MSG["X-Infra-Alert-Tag"] = TAG_UP
  MSG["X-Infra-Host"] = socket.gethostname()

  PLAIN_TXT = FN_NETTOYER_PLAIN(CORPS_MD)
  MSG.set_content(PLAIN_TXT, subtype="plain", charset="utf-8")

  HTML_DOC = ""
  if not MODE_PLAIN_ONLY:
    HTML_DOC = FN_CONSTRUIRE_HTML(TAG_UP, SUJET_COURT, CORPS_MD)
    MSG.add_alternative(HTML_DOC, subtype="html", charset="utf-8")
  return (MSG, HTML_DOC)

# @description Envoie le message via SMTP STARTTLS ou SMTPS avec check TLS.
# @arg MSG EmailMessage Message a expedier.
# @arg DEST_LIST list Liste des adresses destinataires.
# @stdout Aucun.
# @exitcode 0 Si l'envoi reussit, 75 en cas d'erreur reseau/SMTP.
# @example FN_ENVOYER_SMTP(MSG, ["admin@example.com"])
def FN_ENVOYER_SMTP(MSG, DEST_LIST):
  HOST = CONF_MAP["SMTP_HOST"]
  PORT = int(CONF_MAP["SMTP_PORT"])
  TIMEOUT = int(CONF_MAP["SMTP_TIMEOUT"])
  TLS_MODE = CONF_MAP["SMTP_TLS_MODE"].lower()
  CTX = ssl.create_default_context()

  try:
    if TLS_MODE == "smtps":
      with smtplib.SMTP_SSL(HOST, PORT, timeout=TIMEOUT, context=CTX) as SRV:
        SRV.ehlo()
        if CONF_MAP["SMTP_USER"]:
          SRV.login(CONF_MAP["SMTP_USER"], CONF_MAP["SMTP_PASS"])
        SRV.send_message(MSG, from_addr=CONF_MAP["SMTP_FROM"], to_addrs=DEST_LIST)
    else:
      with smtplib.SMTP(HOST, PORT, timeout=TIMEOUT) as SRV:
        SRV.ehlo()
        SRV.starttls(context=CTX)
        SRV.ehlo()
        if CONF_MAP["SMTP_USER"]:
          SRV.login(CONF_MAP["SMTP_USER"], CONF_MAP["SMTP_PASS"])
        SRV.send_message(MSG, from_addr=CONF_MAP["SMTP_FROM"], to_addrs=DEST_LIST)
  except (smtplib.SMTPException, OSError, ssl.SSLError) as ERR:
    FN_ANOMALIE(EX_TEMPFAIL, "Echec SMTP (" + HOST + ":" + str(PORT) + ") : " + str(ERR))

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

ARGS = sys.argv[1:]
IDX = 0

while IDX < len(ARGS):
  CUR = ARGS[IDX]
  if CUR in ("-h", "--help"):
    FN_AIDE()
    sys.exit(EX_OK)
  if CUR in ("-v", "--version"):
    print(NOM_SCRIPT + " version " + VERSION_SCRIPT)
    sys.exit(EX_OK)
  if CUR == "--dry-run":
    MODE_DRY_RUN = True
    IDX += 1
    continue
  if CUR == "--plain-only":
    MODE_PLAIN_ONLY = True
    IDX += 1
    continue
  if CUR in (
    "--tag", "--subject", "--body", "--body-file",
    "--conf", "--env-file", "--to", "--save-html"
  ):
    if IDX + 1 >= len(ARGS):
      FN_ANOMALIE(EX_USAGE, "Valeur manquante pour l'option : " + CUR)
    VAL_ARG = ARGS[IDX + 1]
    if CUR == "--tag":
      ARG_TAG = VAL_ARG
    elif CUR == "--subject":
      ARG_SUBJECT = VAL_ARG
    elif CUR == "--body":
      ARG_BODY = VAL_ARG
    elif CUR == "--body-file":
      ARG_BODY_FILE = VAL_ARG
    elif CUR == "--conf":
      ARG_CONF = VAL_ARG
    elif CUR == "--env-file":
      ARG_ENV_FILE = VAL_ARG
    elif CUR == "--to":
      ARG_TO = VAL_ARG
    elif CUR == "--save-html":
      ARG_SAVE_HTML = VAL_ARG
    IDX += 2
    continue
  FN_ANOMALIE(EX_USAGE, "Argument inconnu : " + CUR)

if ARG_CONF:
  FN_CHARGER_KV(ARG_CONF, True)
elif os.path.isfile(SYSTEM_CONF):
  FN_CHARGER_KV(SYSTEM_CONF, False)
else:
  FN_CHARGER_KV(LOCAL_CONF, False)

ENV_CIBLE = ARG_ENV_FILE if ARG_ENV_FILE else CONF_MAP["ALERT_ENV_FILE"]
if ENV_CIBLE:
  FN_CHARGER_KV(ENV_CIBLE, True if ARG_ENV_FILE else False)

FN_APPLIQUER_ENV()

if CONF_MAP["ALERT_ENABLED"].lower() not in ("true", "1", "yes", "oui"):
  print("[SKIPPED] Alertes desactivees (ALERT_ENABLED=" + CONF_MAP["ALERT_ENABLED"] + ").")
  sys.exit(EX_OK)

if not ARG_SUBJECT:
  FN_ANOMALIE(EX_USAGE, "Option --subject obligatoire.")

DEST_FINAL = ARG_TO if ARG_TO else CONF_MAP["SMTP_TO"]
for REQ_KEY in ("SMTP_HOST", "SMTP_PORT", "SMTP_FROM"):
  if not CONF_MAP[REQ_KEY]:
    FN_ANOMALIE(EX_CONFIG, "Parametre manquant : " + REQ_KEY)

if not DEST_FINAL:
  FN_ANOMALIE(EX_CONFIG, "Parametre manquant : SMTP_TO (ou --to)")

if not CONF_MAP["SMTP_USER"] or not CONF_MAP["SMTP_PASS"]:
  if not MODE_DRY_RUN:
    FN_ANOMALIE(EX_CONFIG, "Identifiants SMTP manquants (SMTP_USER / SMTP_PASS).")

PREFIX = CONF_MAP["ALERT_PREFIX"].strip()
TAG_UP = ARG_TAG.strip().upper()
if PREFIX:
  SUJET_COMPLET = "[" + PREFIX + "-" + TAG_UP + "] " + ARG_SUBJECT
else:
  SUJET_COMPLET = "[" + TAG_UP + "] " + ARG_SUBJECT

CORPS_FINAL = FN_LIRE_CORPS()
DEST_LIST = [X.strip() for X in DEST_FINAL.split(",") if X.strip()]
MSG_OBJ, HTML_DOC = FN_CONSTRUIRE_MSG(
  SUJET_COMPLET, TAG_UP, ARG_SUBJECT, CORPS_FINAL, ", ".join(DEST_LIST)
)

if ARG_SAVE_HTML and HTML_DOC:
  with open(ARG_SAVE_HTML, "w", encoding="utf-8") as FIC_H:
    FIC_H.write(HTML_DOC)

if MODE_DRY_RUN:
  print("[DRY-RUN] Endpoint : " + CONF_MAP["SMTP_HOST"] + ":" + CONF_MAP["SMTP_PORT"] + " (" + CONF_MAP["SMTP_TLS_MODE"] + ")")
  print("[DRY-RUN] From     : " + MSG_OBJ["From"])
  print("[DRY-RUN] To       : " + ", ".join(DEST_LIST))
  print("[DRY-RUN] Subject  : " + SUJET_COMPLET)
  print("[DRY-RUN] Format   : " + ("text/plain" if MODE_PLAIN_ONLY else "multipart (text/plain + HTML)"))
  sys.exit(EX_OK)

FN_ENVOYER_SMTP(MSG_OBJ, DEST_LIST)
print("[OK] Alerte envoyee : " + SUJET_COMPLET + " -> " + ", ".join(DEST_LIST))
sys.exit(EX_OK)

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
