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
agrupados em 8 colunas — Infraestrutura Core (Proxmox `virt`/`pve2`,
OPNsense, Pi-hole, NetBox, Vaultwarden), **Cluster K3s (lab-k8s-01)**
(os 6 nós reais do cluster — ver abaixo), CI/CD (Gitea, ArgoCD, Tekton,
Harbor), Aplicações K3s (amfit, realtpmsys), IA e Dados (Open-WebUI,
OmniRoute, Immich, [[omniroute-gateway|Hermes Agent]]), Observabilidade
(Grafana), Automação Residencial (Home Assistant, VM 104 em `virt`,
192.168.1.107:8123) e Documentação (BookStack). Widgets de recursos
(cpu/memory/disk) e busca (DuckDuckGo) — sem nenhuma API key/widget que
exija credencial.

**Grupo "Cluster K3s (lab-k8s-01)"** — dados reais via `kubectl get
nodes -o wide` + `kubectl top nodes` com o kubeconfig read-only do
`agente-ia` (sem credencial nova, reaproveito de leitura já existente,
sem escrita/criação de nada). O cluster tem **6 nós**, não só os 4 já
documentados como VMs Proxmox — achado nesta passada: `raspneto`
(Raspberry Pi bare-metal) e `ubuntu-neto` (bare-metal, o mesmo host do
teste de cabo físico no início desta sessão) também são workers do
cluster:
- `k3s-server` — control-plane/master, VM 200 (`virt`), 192.168.1.30
- `k3s-worker-cicd` — worker, VM 201 (`virt`), 192.168.1.31
- `ci-runner` — worker (runner CI/CD), VM 202 (`virt`), 192.168.1.32
- `k3s-worker-pve2` — worker, VM 203 (`pve2`), 192.168.1.33
- `raspneto` — worker, bare-metal Raspberry Pi, 192.168.1.110
- `ubuntu-neto` — worker, bare-metal Ubuntu 24.04, 192.168.1.67

Descrições no card trazem um snapshot estático (CPU/MEM alocado + uso %
no momento da escrita) — **não é live**, vai ficar desatualizado com o
tempo. Evolução natural: integração nativa `kubernetes.yaml` do Homepage
(widget `type: kubernetes`, dados ao vivo) — exigiria um `ServiceAccount`
+ `ClusterRole` read-only dedicado ao Homepage (mesmo padrão do
`agente-ia`/`hermes-agent`, nunca reaproveitar o kubeconfig de outro
consumidor) materializado no CT 105. Não feito nesta passada por
simplicidade.

Tema visual customizado ("Aurora Glass", `custom.css`/`custom.js`, ver
`docs/runbook.md` P54).

**OPNsense (VM 300, `opnsense-gw`, `pve2`):** descoberto durante a
atualização de 2026-11-04 — é o gateway/firewall da LAN em
192.168.1.254 (o próprio IP já documentado como gateway padrão em
[[proxmox-cluster]]/`lab-services-inventory.md`, nunca antes ligado
explicitamente à VM que o serve). QEMU guest agent não roda nele (BSD),
por isso o IP não foi confirmado por `qm guest cmd` como o do Home
Assistant — confirmado só por ter uma UI HTTPS respondendo em `.254`.

Ver `docs/runbook.md` P54 para o processo de criação. Evolução esperada:
adicionar widgets com API (ex. status real do Proxmox/ArgoCD via token
read-only do `agente-ia`, se fizer sentido) conforme a necessidade — não
feito na v1 de propósito, pra manter o escopo simples.

Referências: [[proxmox-cluster]] · [[omniroute-gateway]] · [[netbox-lab]]
