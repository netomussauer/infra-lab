---
key: homeassistant-lab
type: factual
tags: [home-assistant, iot, automation]
priority: medium
---

Home Assistant OS 15.2 rodando como VM 104 (`haos15.2`) no `virt`, DHCP
(IP observado 192.168.1.107, não fixado — item pendente). Painel web em
http://192.168.1.107:8123. Guest agent QEMU habilitado (permite
`qm guest exec 104` direto do Proxmox, sem precisar de SSH/credencial
própria — usado nesta sessão pra achar o IP e inspecionar containers
Docker do Supervisor sem tocar na API da própria HA).

Supervisor roda os containers: `homeassistant` (core), `hassio_supervisor`,
`hassio_cli`, `hassio_dns`, `hassio_audio`, `hassio_multicast`,
`hassio_observer`, e o add-on `app_ccab4aaf_frigate-fa` (**Frigate NVR**).

**Frigate — instalado mas não integrado (achado 2026-11-04):** o
add-on está rodando (container ativo), mas `core.config_entries` da HA
não tem nenhum domínio `frigate` nem `mqtt` configurado — ou seja,
Frigate funciona isolado (sua própria gravação/detecção), sem criar
nenhuma entidade (`camera.*`, `binary_sensor.*_person`) dentro da HA.
Porta web do Frigate (5000) não é publicada no host (só 8555/WebRTC) —
só acessível via Ingress da própria HA, autenticado. Pra aparecer em
qualquer integração (Homepage, automações da HA), precisaria primeiro
configurar a integração Frigate + MQTT dentro da própria HA — não feito,
tratado como fora de escopo por ora (decisão do usuário).

**Credencial do `agente-ia` (2026-11-04):** usuário dedicado `agente-ia`
criado na HA (Administrator **desligado**), Long-Lived Access Token
gerado por esse usuário, guardado no Vaultwarden (`HOMEASSISTANT_AGENT`,
ver `secrets/README.md`). Validado com `GET /api/config` → `200`.

**Ressalva de segurança importante, diferente de todo o resto do
`agente-ia` neste lab:** a HA não tem RBAC real por entidade/serviço —
"Administrator desligado" só bloqueia a área de Configurações na UI; o
token desse usuário **ainda consegue tecnicamente chamar
`/api/services`** (acionar qualquer dispositivo real da casa) mesmo sem
flag de admin. O escopo "somente leitura" do `agente-ia` aqui é
**convenção operacional** (só usar `/api/states`, `/api/config`,
`/api/history/period`, `/api/logbook`), não uma garantia tecnicamente
imposta pela plataforma como Proxmox (`PVEAuditor`)/NetBox
(`write_enabled: false`)/K8s (RBAC). Não testar/chamar `/api/services`
em tarefas do agente, mesmo que pareça inofensivo.

Ver `docs/runbook.md` P56.

Referências: [[proxmox-cluster]]
