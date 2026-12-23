---
type: generated-ssot
id: topo-sites-example
status: actif
visibility: gemini-it
updated: 2026-12-23
---

# Topologie globale par site (`acme-lab` — Exemple généré par `ssot-gen.bash`)

> Fichier d'exemple issu de `examples/inventory.csv` (plages RFC 2544 fictives).

```mermaid
flowchart TB
  classDef inactif fill:#f3f4f6,stroke:#9ca3af,stroke-dasharray: 5 5,color:#6b7280

  subgraph site_hq["site-hq"]
    fw_hq_01{{"fw-hq-01<br/>Pare-feu perimetrique et VPN WireGuard"}}
    pve_hq_01[["pve-hq-01<br/>Hyperviseur principal (extinction nocturne)"]]
    forge_hq["forge-hq<br/>Forgejo prive et Runner CI/CD"]
    ctrl_hq_01(["ctrl-hq-01<br/>Controleur autonome Ansible et drift-check"])
    admin_ws[/"admin-ws<br/>Poste administrateur maitre (Workspace Git)"/]
  end

  subgraph site_dr["site-dr"]
    pbs_dr_01[("pbs-dr-01<br/>Serveur de sauvegarde hors site (Site DR)")]
    siem_dr_01["siem-dr-01<br/>Futur serveur SIEM/SOAR de centralisation"]
    class siem_dr_01 inactif
  end

  subgraph site_cloud["site-cloud"]
    cloud_web_01["cloud-web-01<br/>Serveur web statique et jobs planifies"]
    cloud_mon_01["cloud-mon-01<br/>Supervision 24/7 (Uptime Kuma et Ntfy)"]
  end
```
