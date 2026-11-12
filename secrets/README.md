# secrets/

Credenciais do lab criptografadas via **SOPS + age**, versionadas no git.

## O que fica aqui

| Arquivo | Decripta em | Conteúdo |
|---|---|---|
| `env.proxmox.enc.yaml` | `~/.env.proxmox` | Token API + SSH info do cluster Proxmox (`virt` + `pve2`) |
| `env.omniroute.enc.yaml` | `~/.env.omniroute` | Bearer key + URL do gateway OmniRoute |
| `kubeconfig.enc.yaml` | `~/.kube/infra-lab.yaml` | Admin kubeconfig do cluster K3s |
| `ssh-keys.enc.yaml` | `~/.ssh/{id_ed25519,lab_id_rsa}{,.pub}` | Chaves SSH usadas para acesso ao lab |
| `app-passwords.enc.yaml` | `~/.env.lab-apps` | Senhas admin: Grafana, NetBox token, Gitea admin, etc |
| `env.vaultwarden-agent.enc.yaml` | `~/.env.vaultwarden-agent` | Login (email + senha mestra) da conta `agente-ia-vault@lab.local` no Vaultwarden — bootstrap mínimo que destrava o resto via `scripts/vault-refresh.sh`, ver seção "Vaultwarden como fonte de secrets" abaixo |

> `env.agent.enc.yaml` (credenciais de agente de IA) foi **removido** em
> 2026-10-23 — substituído pela collection `Agent-Scoped` do Vaultwarden
> (ver seção "Vaultwarden como fonte de secrets" e `docs/runbook.md` P39/P42).

## Fluxo — host novo entra no lab

1. **No host novo**, roda o bootstrap (instala sops+age + gera chave):
   ```bash
   git clone git@github.com:netomussauer/infra-lab.git
   cd infra-lab
   ./scripts/secrets-bootstrap.sh
   ```
   O script imprime a **public key** dele. Anote.

2. **No repo (owner)**, adiciona essa public key em [`.sops.yaml`](../.sops.yaml)
   sob `creation_rules[].age`, e reencripta os arquivos:
   ```bash
   sops updatekeys secrets/*.enc.yaml
   git add .sops.yaml secrets/*.enc.yaml
   git commit -m "chore(secrets): add recipient <hostname>"
   git push
   ```

3. **De volta no host novo**, puxa e descripta:
   ```bash
   git pull
   ./scripts/secrets-refresh.sh
   ```

## Fluxo — atualizar um secret

Sempre editar via `sops` para nunca deixar plaintext no disco:

```bash
export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt
sops secrets/env.proxmox.enc.yaml   # abre no $EDITOR já decriptado, salva encriptado
git diff secrets/env.proxmox.enc.yaml   # deve mostrar só ENC[...] mudando
git add secrets/env.proxmox.enc.yaml
git commit -m "chore(secrets): rotate proxmox token"
git push
```

Em cada host que consome, `git pull && ./scripts/secrets-refresh.sh` pega a versão nova.

## Fluxo — revogar acesso de um host

1. Remover a linha da public key correspondente em [`.sops.yaml`](../.sops.yaml).
2. `sops updatekeys secrets/*.enc.yaml` → reencripta sem aquela recipient.
3. Commit + push.
4. **Importante**: rotacionar os secrets em si (tokens, senhas, kubeconfig).
   Só remover da whitelist age não invalida uma cópia local que já foi descriptada
   antes da revogação — o dono da chave privada revogada ainda tem os valores
   que já viu.

## Como funciona por baixo

- **age**: cada host tem par de chaves em `~/.config/sops/age/keys.txt`
  (chmod 600). Public key vai no `.sops.yaml`; private key **nunca** sai do host.
- **SOPS**: lê `.sops.yaml`, pega os recipients, encripta apenas os valores
  do YAML sob `data:` (o resto — chaves YAML, comentários, metadata sops —
  fica em cleartext). Cada value fica como `ENC[AES256_GCM,...]` no arquivo.
- **Deriva chave**: SOPS gera uma DEK (Data Encryption Key) AES-256 nova por
  arquivo, encripta a DEK com **cada** age public key da lista, e armazena
  todas as versões dentro do próprio arquivo. Descriptar precisa da private
  key de **algum** recipient (basta um).

## Trade-offs conhecidos

- **Revogação real ≠ remover recipient**. A chave privada de um host removido
  não pode mais descriptar versões futuras, mas se ela já tinha uma cópia
  local antes da revogação, o segredo pré-revogação está comprometido.
  Sempre rotacione os valores em si quando revogar um host.

- **Não versionar plaintext**. `.gitignore` cobre `~/.config/sops/age/keys.txt`
  e `*.enc.yaml.dec`. Nunca fazer `sops -d secret.enc.yaml > secret.yaml` e
  commitar por engano.

- **Backup da chave privada age**. Se você perder `~/.config/sops/age/keys.txt`
  e for o único recipient, **os secrets ficam permanentemente inacessíveis**.
  Guarde uma cópia offline (papel, dispositivo separado, cofre).

## Credenciais de agente de IA (histórico — `env.agent.enc.yaml` removido)

> ⚠️ **Desde 2026-10-23, este mecanismo foi substituído.** Todo o conjunto
> abaixo foi **rotacionado** e migrado para a collection `Agent-Scoped` do
> Vaultwarden (ver seção "Vaultwarden como fonte de secrets" mais abaixo, e
> `docs/runbook.md` P39/P42) — use `./scripts/vault-refresh.sh`, não mais
> `secrets-refresh.sh`, para credenciais de agente.
> `env.agent.enc.yaml` foi removido do repo (`git rm`); seção mantida só
> como registro histórico de como/onde cada credencial original foi criada.

`env.agent.enc.yaml` guardava um conjunto de credenciais **separado e de escopo
reduzido**, criado em 2026-09-18 especificamente para sessões de agente de IA
(Claude Code e afins) rodando neste WSL. A diferença para os outros arquivos
não era só "mais uma credencial encriptada" — é que, uma vez decriptado, esse
conjunto **não tinha os mesmos privilégios** que as credenciais admin:

| Credencial | Escopo | Onde foi criada |
|---|---|---|
| `PROXMOX_AGENT_TOKEN_ID`/`_SECRET` | usuário `agente-ia@pve`, role `PVEAuditor` (somente auditoria — sem `VM.Allocate`, `Sys.Modify`, `Sys.PowerMgmt`), token expira em 90 dias | Datacenter → Permissions → Users/API Tokens |
| ⚠️ ACL do token `agente-ia@pve!agent-token` | tem `privsep: 1` (separação de privilégios), por isso **não herda** a role concedida ao usuário `agente-ia@pve` — precisa de uma entrada de ACL própria apontando pro token, senão `Sys.Audit`/`VM.Audit` falham mesmo com a role certa no usuário (achado em 2026-09-27: `nodes/virt/status` "Permission check failed"; `nodes/virt/qemu` retornava lista vazia em silêncio) | Corrigido com `PUT /access/acl` (`path=/`, `roles=PVEAuditor`, `tokens=agente-ia@pve!agent-token`, `propagate=1`). **Se o token for recriado, repita esse passo.** Ver P33 no runbook |
| `NETBOX_AGENT_TOKEN` | usuário `agente-ia` (não-staff, não-superuser), permissão `view`-only em dcim/ipam/virtualization/tenancy/extras, token com `write_enabled: false` e expira em 90 dias | Admin → Users |
| `AGENT_SSH_PRIVATE_KEY`/`AGENT_SSH_PUBLIC_KEY` | usuário Linux `agente-ia` (criado por `ansible/playbooks/01-base-setup.yml`, tag `agente-ia`) em todos os nós do cluster — sudo restrito a uma allowlist de comandos de diagnóstico (`systemctl status`, `journalctl`, `df`, `free`, `crictl ps/logs`, etc.), **sem** `NOPASSWD:ALL` como o `labadmin` | `/etc/sudoers.d/agente-ia` em cada nó |
| `AGENT_KUBECONFIG` | `ServiceAccount agente-ia` (namespace `kube-system`) + `ClusterRole agente-ia-readonly` — leitura ampla (inclui, desde 2026-10-27, os CRDs de `tekton.dev`, `triggers.tekton.dev` e `argoproj.io` — ver `docs/runbook.md` P43), **sem** acesso a `Secrets`, sem nenhuma permissão de escrita | `kubernetes/bootstrap/agente-ia-rbac.yaml` |

Uma sessão de agente deve carregar **só** `~/.env.vault-secrets` +
`~/.ssh/agent-ia/agente_ia_ed25519` + `~/.kube/agent-ia.yaml` (via
`./scripts/vault-refresh.sh`, ver seção "Vaultwarden como fonte de secrets")
— nunca `~/.env.proxmox`, `~/.kube/infra-lab.yaml` ou a chave
`~/.ssh/lab_id_rsa` admin. Qualquer operação que exija privilégio maior
(escrita em VM, deploy no cluster, restart de serviço) deve ser feita pelo
humano com as credenciais admin, não contornada dando mais escopo ao agente.

**Rotação/revogação (fluxo atual, pós-migração para Vaultwarden)**: os
tokens Proxmox/NetBox expiram sozinhos em 90 dias. Pra rotacionar: gerar
token/chave/kubeconfig novo na origem (Proxmox/NetBox/Ansible/K8s), editar o
item correspondente na collection `Agent-Scoped` do Vaultwarden (pela conta
owner ou pela própria conta do agente, que tem permissão de edição) e rodar
`vault-refresh.sh` de novo. Pra revogar imediatamente: apagar o token em
Proxmox/NetBox, deletar o Secret/ServiceAccount do cluster, remover o
usuário `agente-ia` dos nós — e apagar o item correspondente no Vaultwarden
(não há mais SOPS nesse caminho).

## Credencial do túnel Cloudflare (exposição pública)

`env.cloudflared.enc.yaml` guarda `CLOUDFLARE_TUNNEL_CREDENTIALS_JSON` — o
conteúdo do `credentials.json` gerado por `cloudflared tunnel create
lab-edge` (ver `docs/adr.md` ADR-013 e `kubernetes/edge/cloudflared/`). É a
única credencial deste diretório que **não** vai direto para um arquivo de
uso local: `./scripts/secrets-refresh.sh` materializa em
`~/.cloudflared/credentials.json` só como insumo para gerar o `Secret`
Kubernetes real, que precisa ser selado antes de ir pro cluster:

```bash
kubectl create secret generic cloudflared-credentials \
  --from-file=credentials.json=$HOME/.cloudflared/credentials.json \
  --namespace=edge \
  --dry-run=client -o yaml \
  | ./scripts/seal-secret.sh /dev/stdin > kubernetes/edge/cloudflared/sealedsecret.yaml
```

O `SealedSecret` resultante é seguro para commit (mesmo padrão do
ADR-011) — o `Secret` puro (`$HOME/.cloudflared/credentials.json`) nunca é.

**Revogação**: `cloudflared tunnel delete lab-edge` no dashboard/CLI do
Cloudflare invalida a credencial imediatamente, independente de apagar o
`SealedSecret` do cluster.

## Credencial do BookStack (scripts/bookstack-sync/)

`env.bookstack.enc.yaml` (ainda não criado neste host — ver abaixo) guarda
`BOOKSTACK_URL`, `BOOKSTACK_TOKEN_ID` e `BOOKSTACK_TOKEN_SECRET`, usados por
`scripts/bookstack-sync/sync.py` para publicar `README.md`/`docs/*.md` no
BookStack do lab (`192.168.1.64`). Ferramenta migrada de
`infra-lab-proxmox` em 2026-09-22 (ver `docs/adr.md` ADR-014).

Gerar o token: BookStack → Settings → API Tokens → Create Token. Depois,
criar o arquivo localmente (nunca commitar o `.yaml` decriptado):

```bash
cat <<'EOF' > /tmp/bookstack-staging.yaml
data:
  BOOKSTACK_URL: "http://192.168.1.64:80"
  BOOKSTACK_TOKEN_ID: "<token id gerado>"
  BOOKSTACK_TOKEN_SECRET: "<token secret gerado>"
EOF
sops --encrypt --filename-override secrets/env.bookstack.enc.yaml \
  /tmp/bookstack-staging.yaml > secrets/env.bookstack.enc.yaml
shred -u /tmp/bookstack-staging.yaml
```

`./scripts/secrets-refresh.sh` materializa em `~/.env.bookstack` a partir
daí — mesmo fluxo dos demais arquivos deste diretório.

**Revogação**: apagar o token em BookStack → Settings → API Tokens invalida
imediatamente, independente do arquivo `.enc.yaml` no repo.

## Vaultwarden como fonte de secrets (ADR-017)

A partir de 2026-10, o Vaultwarden self-hosted (`vaultwarden.lab.local`, CT 109
em `pve2`, ver `docs/adr.md` ADR-017 e `docs/runbook.md` P36) passou a ser a
fonte de verdade para a maior parte dos secrets operacionais do lab — SOPS
continua existindo, mas seu papel se reduz a destravar o acesso ao Vaultwarden
(e a guardar o que o próprio Vaultwarden depende para existir, como
`kubeconfig.enc.yaml`).

Organização `infra-lab` no Vaultwarden, collection **`Agent-Scoped`**: só essa
collection é visível pela conta `agente-ia-vault@lab.local` (papel `User`,
permissão de edição concedida — ver runbook). `scripts/vault-refresh.sh` lê
todos os itens da collection e materializa dois formatos (ver cabeçalho do
script para o detalhe completo):

- item *login* com campo customizado `env_prefix` → `<PREFIX>_USERNAME` /
  `<PREFIX>_PASSWORD` em `~/.env.vault-secrets` (tokens, user+senha).
- item *nota segura* com campo `materialize_path` → conteúdo de `notes`
  escrito literalmente nesse path (chave SSH, kubeconfig).

Itens sem nenhum desses campos são listados e ignorados (nunca adivinha
formato a partir do título).

**Itens atuais (2026-10-23):**

| Item | env_prefix / materialize_path | Escopo |
|---|---|---|
| Proxmox — agente-ia-admin | `PROXMOX_ADMIN` | Administrator completo (ver memória "infra-lab-agent-proxmox-admin-access", decisão deliberada só pra Proxmox) |
| Proxmox — agente-ia | `PROXMOX_AGENT` | `PVEAuditor`, somente leitura |
| NetBox — agente-ia | `NETBOX_AGENT` | view-only, `write_enabled: false` |
| SSH — agente-ia | `~/.ssh/agent-ia/agente_ia_ed25519` | sudo restrito a diagnóstico read-only, todos os nós K3s |
| Kubeconfig — agente-ia | `~/.kube/agent-ia.yaml` | ServiceAccount + ClusterRole read-only |
| Harbor — agente-ia | `HARBOR_AGENT` | robot account de sistema, só pull/list em todos os projetos |
| ⚠️ Harbor — admin (sysadmin) | `HARBOR_ADMIN` | **não escopado**. Senha padrão de instalação que esteve em texto puro neste repositório público até 2026-11-12 e segue no histórico git. Decisão do dono em 2026-11-12: **não rotacionar**, risco assumido por ele |
| ⚠️ Gitea — labadmin (admin) | `GITEA_ADMIN` | **não escopado**. Idem: esteve em texto puro até 2026-11-12; decisão do dono de não rotacionar, risco assumido por ele |
| ArgoCD — agente-ia | `ARGOCD_AGENT` | conta local `apiKey`-only, `role:readonly` (padrão do `argocd-rbac-cm`, não está em `role:admin`) |
| ⚠️ Pi-hole — ADMIN COMPLETO | `PIHOLE_ADMIN` | **não escopado** — Pi-hole v5 não tem conceito de credencial read-only/API token, só a senha admin única. Escolha explícita do usuário em 2026-10-23, ciente do risco (ver runbook P41) |
| ⚠️ Home Assistant — agente-ia | `HOMEASSISTANT_AGENT` | usuário dedicado `agente-ia`, flag Administrator desligada, Long-Lived Access Token. **Escopo "somente leitura" é só convenção** — a HA não tem RBAC real por entidade/serviço; o token tecnicamente consegue chamar `/api/services` (acionar dispositivos) mesmo sem o flag de admin. Decisão do usuário em 2026-11-04 de usar só pra leitura (states/config/history/logbook), ver runbook P56 |

**Pendentes (não migrados ainda, mecanismo de bootstrap de cada ferramenta
não permite gerar credencial nova sem antes ter uma):**

- **OmniRoute**: tem comando próprio pra tokens escopados
  (`omniroute tokens create --scope read`), mas esse comando exige um
  "management token" diferente da `OMNIROUTE_API_KEY` normal — não
  identificado ainda como obtê-lo (possivelmente só via `omniroute login`
  OAuth). `secrets/env.omniroute.enc.yaml` continua sendo a fonte via SOPS
  por enquanto.
- **BookStack**: não tem API para se auto-criar um token — só UI
  (Settings → API Tokens → Create Token). `secrets/env.bookstack.enc.yaml`
  continua sendo a fonte via SOPS por enquanto (quando criado).

```bash
cd infra-lab && git pull
./scripts/vault-refresh.sh
source ~/.env.vault-secrets
```

O bootstrap (`env.vaultwarden-agent.enc.yaml` → `~/.env.vaultwarden-agent`)
segue o fluxo SOPS normal igual aos demais arquivos deste diretório — é o
único segredo deste mecanismo que precisa ser rotacionado/distribuído assim;
o resto (tokens, senhas de apps, etc.) se gerencia direto no Vaultwarden, sem
tocar em SOPS nem reencriptar nada no repo.

**Adicionar um secret novo**: criar o item na collection `Agent-Scoped` pela
conta owner (`netomussauer@gmail.com`) ou pela própria conta do agente
(tem permissão de edição), preencher `login.username`/`login.password` e o
campo customizado `env_prefix`. Próximo `vault-refresh.sh` já pega.

**Revogação**: remover o acesso da conta `agente-ia-vault@lab.local` à
collection (Admin Console → Membros), ou apagar o item em si. Tokens
embutidos nos itens (ex. Proxmox) seguem sua própria política de revogação
(apagar o token na origem).

## Chave da CA do Harbor

`harbor-ca.enc.yaml` guarda `HARBOR_CA_KEY` (chave privada) e `HARBOR_CA_CRT` da CA `harbor-ca`
que assina o certificado TLS do Harbor (ver `docs/runbook.md` P28). Só é necessária para
**emitir um novo certificado de servidor** com a mesma CA; o dia a dia usa a CA pública em
`kubernetes/cicd/harbor/harbor-ca.crt` e o SealedSecret `harbor-tls`. Não é materializada
por `secrets-refresh.sh` — decriptar sob demanda com `sops -d secrets/harbor-ca.enc.yaml`.

## Ver também

- `.sops.yaml` — configuração dos recipients (public keys)
- `scripts/secrets-bootstrap.sh` — setup de host novo
- `scripts/secrets-refresh.sh` — atualiza secrets locais
