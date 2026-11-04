---
key: homepage-dashboard
type: factual
tags: [dashboard, homepage, frontpage]
priority: medium
---

Homepage (gethomepage.dev v1.12.3) rodando como LXC CT 105 no `virt`.
Hostname `homepage`. Instalação via community-scripts (Node.js/Next.js),
systemd service `homepage.service`.

- IP: 192.168.1.65 (estático).
- URL: http://192.168.1.65:3000.
- Config: `/opt/homepage/config/` (`settings.yaml`, `services.yaml`,
  `bookmarks.yaml`, `widgets.yaml`) — editado diretamente no CT, não
  versionado neste repo (mesmo padrão dos outros LXCs nativos: OmniRoute,
  Immich, NetBox, BookStack — config vive no serviço, não em Git).

v1 (2026-11-04): "frontpage" única catalogando os serviços do lab,
agrupados em 6 colunas — Infraestrutura Core (Proxmox `virt`/`pve2`,
Pi-hole, NetBox, Vaultwarden), CI/CD (Gitea, ArgoCD, Tekton, Harbor),
Aplicações K3s (amfit, realtpmsys), IA e Dados (Open-WebUI, OmniRoute,
Immich, [[omniroute-gateway|Hermes Agent]]), Observabilidade (Grafana) e
Documentação (BookStack). Widgets de recursos (cpu/memory/disk) e busca
(DuckDuckGo) — sem nenhuma API key/widget que exija credencial.

Ver `docs/runbook.md` P54 para o processo de criação. Evolução esperada:
adicionar widgets com API (ex. status real do Proxmox/ArgoCD via token
read-only do `agente-ia`, se fizer sentido) conforme a necessidade — não
feito na v1 de propósito, pra manter o escopo simples.

Referências: [[proxmox-cluster]] · [[omniroute-gateway]] · [[netbox-lab]]
