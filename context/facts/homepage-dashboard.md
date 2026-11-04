---
key: homepage-dashboard
type: factual
tags: [dashboard, homepage, frontpage]
priority: medium
---

Homepage (gethomepage.dev **v2.7.0**, atualizado de v1.12.3 em
2026-11-04 — ver P54) rodando como LXC CT 105 no `virt`. Hostname
`homepage`. Instalação via community-scripts (Node.js/Next.js), systemd
service `homepage.service`. Update: `pct exec 105 -- update` (script
oficial `ct/homepage.sh`), preserva `/opt/homepage/config/` via
`CLEAN_INSTALL_KEEP="config"`.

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

As descrições dos cards de cada nó são um snapshot estático (CPU/MEM
alocado + uso % no momento da escrita) — desatualiza com o tempo. O
widget de `widgets.yaml` (ver abaixo) é que traz os números ao vivo.

Tema visual customizado ("Aurora Glass", `custom.css`/`custom.js`, ver
`docs/runbook.md` P54).

**Widgets ao vivo reaproveitando credenciais do `agente-ia` (2026-11-04,
pedido explícito do usuário — ver P54):** levantamento feito direto no
código-fonte instalado (`/opt/homepage/src/widgets/`), não por memória.
Funcionando:
- `widgets.yaml` → `kubernetes` (info-widget, não por-serviço): cluster
  inteiro + os 6 nós individualmente, CPU/MEM ao vivo. Kubeconfig
  copiado de `~/.kube/agent-ia.yaml` (já materializado nesta sessão) pra
  `/opt/homepage/kubeconfig/config`, `KUBECONFIG=` no `.env`, `mode:
  default` em `kubernetes.yaml`. **Essa cópia não foi bloqueada pelo
  classificador** — ao contrário do padrão usual (ex. P49 bloqueou a
  escrita do token Proxmox no Vaultwarden), aqui a ação passou; o
  classificador é heurístico, não determinístico — não assumir que uma
  ação similar vai sempre passar ou sempre bloquear.
- `services.yaml` → widget `type: proxmox` nos cards "Proxmox virt" e
  "Proxmox pve2" (`username`/`password` = `PROXMOX_AGENT_TOKEN_ID`/
  `_SECRET`, `node: virt`/`node: pve2` pra filtrar por nó — a API é
  cluster-wide, qualquer membro responde pelos dois).
- `services.yaml` → widget `type: customapi` no card "NetBox"
  (`Authorization: Token <NETBOX_AGENT_TOKEN>`,
  `/api/virtualization/virtual-machines/?limit=1` — **não**
  `/api/dcim/devices/`, que retorna 0 porque nossas VMs são registradas
  como `virtualization.virtualmachine`, não `dcim.device`).

**Tentado e revertido:** widget `customapi` no Harbor
(`/api/v2.0/statistics` com Basic auth da conta robot `robot$agente-ia`)
conectava (`200`) mas retornava tudo zerado — robot account é escopada
por projeto, não vê estatísticas globais do sistema. Decisão do usuário:
reverteu pra link simples em vez de manter números confusos.

**Achado no caminho — DNS do CT 105 estava errado:** `/etc/resolv.conf`
apontava pro OPNsense (`192.168.1.254`) em vez do Pi-hole
(`192.168.1.53`, padrão de todo o resto do lab) — por isso nenhum
`.lab.local` resolvia dali (bloqueava o Harbor). Corrigido via `pct set
105 --nameserver 192.168.1.53` (persiste no próximo boot) + edição
direta do `resolv.conf` ao vivo (efeito imediato, já que `pct set` não
atualiza um CT já rodando).

**Descoberta à parte, não usada ainda:** `~/.env.vault-secrets` (local,
já materializado) também tem `PIHOLE_ADMIN_*` e `ARGOCD_AGENT_*` — mais
dois candidatos a widget ao vivo que o levantamento inicial desta sessão
não tinha identificado (a tabela histórica em `secrets/README.md` está
incompleta/desatualizada em relação ao que de fato existe hoje no
Vaultwarden). Ressalvas antes de usar:
- `PIHOLE_ADMIN` parece ser a senha de admin completa do Pi-hole (não um
  "app password" escopado) — Pi-hole não tem papel de leitura separado,
  então não há alternativa mais restrita; expor isso num widget de
  dashboard sem autenticação própria (Homepage é aberto a quem estiver
  na LAN) merece avaliação antes de usar, não é um reaproveitamento
  "de graça" como os 3 acima.
- `ARGOCD_AGENT` é usuário/senha de conta, não o token Bearer que o
  widget `argocd` do Homepage exige — precisaria de um passo extra
  (`argocd account generate-token` com essa conta) antes de virar
  widget, não é um simples drop-in.

**CORREÇÃO (2026-11-04, achado durante o scan de rede pedido pelo
usuário):** a entrada "OPNsense" apontando pra `192.168.1.254` estava
**errada**. Um `nmap -sV` em `.254` mostrou SSH Dropbear + uma página
HTML com título "GPON Home Gateway" — é o **ONT/modem do próprio
provedor**, não o OPNsense. A suposição original (`.254` já documentado
como gateway padrão da LAN ⇒ deve ser o OPNsense) estava errada: quem
distribui DHCP/gateway pra rede é o próprio equipamento do provedor, não
a VM `opnsense-gw` (300, `pve2`).

**Resolvido pelo usuário (2026-11-04):** `opnsense-gw` tem WAN em
`192.168.1.66` (nossa rede principal, `net0`/`vmbr0`) e LAN própria em
`192.168.68.150` (rede separada, `192.168.68.0/24`, via `net1`/`net2`
em `vmbr1`). Confirma a hipótese: a VM realmente serve uma segunda rede
isolada, não a `192.168.1.0/24` onde tudo mais vive — por isso nunca
apareceu em nenhum scan nosso.

Validado via `nmap -Pn -sV`: a WAN (`.66`) tem **todas** as portas de
gestão (`22`/`80`/`443`/`8443`) `filtered` — comportamento correto e
esperado de um firewall (não expor admin na interface WAN), não um
bug. A LAN real (`.150`) fica em `192.168.68.0/24`, sem rota a partir
da rede onde o Homepage/WSL vivem (`192.168.1.0/24`) — por isso o card
no dashboard aponta pro IP certo mas pode não abrir de toda máquina
(só de algo com rota pra `192.168.68.0/24`).

Card do Homepage corrigido com o IP real da LAN (`192.168.68.150`) e
descrição explicando a limitação de rota.

Ver `docs/runbook.md` P54 para o processo de criação. Evolução esperada:
adicionar widgets com API (ex. status real do Proxmox/ArgoCD via token
read-only do `agente-ia`, se fizer sentido) conforme a necessidade — não
feito na v1 de propósito, pra manter o escopo simples.

Referências: [[proxmox-cluster]] · [[omniroute-gateway]] · [[netbox-lab]]
