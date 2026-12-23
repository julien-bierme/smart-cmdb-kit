---
type: generated-ssot
id: flux-par-projet-example
status: actif
visibility: gemini-it
updated: 2026-12-23
---

# Matrices de flux par projet (`acme-lab` — Exemple généré par `ssot-gen.bash`)

> Fichier d'exemple issu de `examples/network-flows.csv` (trait plein = `actif`, pointillé = `planifie`).

## Smart-CMDB

```mermaid
flowchart LR
  admin_ws["admin-ws"] -->|"FLX-001 \| ssh/22 [VLAN_ADMIN]"| forge_hq["forge-hq"]
  admin_ws["admin-ws"] -->|"FLX-002 \| https/443 [VLAN_ADMIN]"| forge_hq["forge-hq"]
  forge_hq["forge-hq"] -->|"FLX-003 \| https/443 [WAN_PUBLIC]"| internet["internet"]
```

## Infra-Admin

```mermaid
flowchart LR
  admin_ws["admin-ws"] -->|"FLX-004 \| ssh/22 [WG_CLOUD]"| cloud_web_01["cloud-web-01"]
  admin_ws["admin-ws"] -->|"FLX-004 \| ssh/22 [WG_CLOUD]"| forge_hq["forge-hq"]
  ctrl_hq_01["ctrl-hq-01"] -->|"FLX-005 \| ssh/22 [WG_MESH]"| cloud_web_01["cloud-web-01"]
  ctrl_hq_01["ctrl-hq-01"] -->|"FLX-005 \| ssh/22 [WG_MESH]"| pve_hq_01["pve-hq-01"]
  ctrl_hq_01["ctrl-hq-01"] -->|"FLX-005 \| ssh/22 [WG_MESH]"| pbs_dr_01["pbs-dr-01"]
```

## Security-Blocklist

```mermaid
flowchart LR
  fw_hq_01["fw-hq-01"] -->|"FLX-006 \| ssh/22 [WG_CLOUD]"| cloud_web_01["cloud-web-01"]
```

## Monitoring

```mermaid
flowchart LR
  ctrl_hq_01["ctrl-hq-01"] -->|"FLX-007 \| https/443 [WG_CLOUD]"| cloud_mon_01["cloud-mon-01"]
  forge_hq["forge-hq"] -->|"FLX-007 \| https/443 [WG_CLOUD]"| cloud_mon_01["cloud-mon-01"]
```

## Backup

```mermaid
flowchart LR
  pve_hq_01["pve-hq-01"] -->|"FLX-008 \| https/8007 [WG_SITES]"| pbs_dr_01["pbs-dr-01"]
```

## SIEM-SOAR

```mermaid
flowchart LR
  cloud_web_01["cloud-web-01"] -.->|"FLX-009 \| tcp/1514 [WG_SITES]"| siem_dr_01["siem-dr-01"]
  ctrl_hq_01["ctrl-hq-01"] -.->|"FLX-009 \| tcp/1514 [WG_SITES]"| siem_dr_01["siem-dr-01"]
```
