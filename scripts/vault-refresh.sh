#!/usr/bin/env bash
# vault-refresh.sh
#
# Materializa os secrets da collection "Agent-Scoped" (organização "infra-lab"
# no Vaultwarden, ver ADR-017 e docs/runbook.md P36) em ~/.env.vault-secrets.
#
# Bootstrap: o login do Vaultwarden usado aqui (conta agente-ia-vault@lab.local,
# papel "User", só enxerga a collection Agent-Scoped) vem de
# secrets/env.vaultwarden-agent.enc.yaml — o único credential deste mecanismo
# que ainda precisa do fluxo SOPS tradicional, porque é o que destranca o
# resto. Tudo que está DENTRO da collection Agent-Scoped (tokens, senhas de
# apps, etc.) é gerenciado direto no Vaultwarden, sem passar por SOPS.
#
# Convenção de item — dois formatos suportados, pelo campo customizado presente:
#
#   1) Login (username/password) com campo "env_prefix" (ex: PROXMOX_ADMIN):
#        export <PREFIX>_USERNAME="<login.username>"
#        export <PREFIX>_PASSWORD="<login.password>"
#      vai para ~/.env.vault-secrets.
#
#   2) Nota segura (segredo multi-linha: chave SSH, kubeconfig) com campo
#      "materialize_path" (ex: ~/.ssh/agent-ia/agente_ia_ed25519): o conteúdo
#      de "notes" é escrito literalmente nesse path (chmod 600). Campo
#      opcional "derive_pubkey=true" roda `ssh-keygen -y` em cima do arquivo
#      materializado e grava o .pub ao lado (chmod 644) — usado pra não
#      precisar guardar a chave pública (não é segredo) como item separado.
#
# Itens sem nenhum desses campos são listados mas ignorados (evita adivinhar
# formato a partir do título/tipo do item).
#
# Requer: bw (Bitwarden CLI), jq, sops, age — mesmo bootstrap de
# scripts/secrets-bootstrap.sh.
#
# Uso:
#   cd infra-lab && git pull
#   ./scripts/vault-refresh.sh
#   source ~/.env.vault-secrets

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SECRETS_DIR="$REPO_ROOT/secrets"
CA_CERT="$REPO_ROOT/kubernetes/security/vaultwarden/lab-ca.crt"
BOOTSTRAP_ENC="$SECRETS_DIR/env.vaultwarden-agent.enc.yaml"
BOOTSTRAP_LOCAL="$HOME/.env.vaultwarden-agent"
OUT_FILE="$HOME/.env.vault-secrets"
ORG_NAME="infra-lab"
COLLECTION_NAME="Agent-Scoped"
# IP direto (não o hostname vaultwarden.lab.local): nem todo host resolve o
# Pi-hole do lab como DNS (ex.: WSL usa o relay padrão da própria VM, não o
# resolver da rede) — o certificado TLS já inclui o IP no SAN.
VAULTWARDEN_SERVER="https://192.168.1.73"

export PATH="$HOME/.local/bin:$PATH"

for bin in bw jq sops; do
  command -v "$bin" >/dev/null 2>&1 || { echo "ERRO: $bin não instalado." >&2; exit 1; }
done

if [ ! -f "$BOOTSTRAP_ENC" ]; then
  echo "ERRO: $BOOTSTRAP_ENC não encontrado. Rode scripts/secrets-bootstrap.sh / peça o arquivo ao owner." >&2
  exit 1
fi

if [ ! -f "$HOME/.config/sops/age/keys.txt" ]; then
  echo "ERRO: chave age não encontrada em ~/.config/sops/age/keys.txt." >&2
  exit 1
fi

export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"

echo "=== vault-refresh ==="

# -----------------------------------------------------------------------
# 1. Decripta o bootstrap (login do Vaultwarden) via SOPS
# -----------------------------------------------------------------------
sops -d "$BOOTSTRAP_ENC" | python3 -c "
import yaml, sys, os
d = yaml.safe_load(sys.stdin)['data']
os.umask(0o077)
with open('$BOOTSTRAP_LOCAL', 'w') as f:
    for k, v in d.items():
        v = str(v).replace('\"', '\\\\\"')
        f.write(f'export {k}=\"{v}\"\n')
"
chmod 600 "$BOOTSTRAP_LOCAL"
echo "  ✓ $BOOTSTRAP_LOCAL"

# shellcheck source=/dev/null
source "$BOOTSTRAP_LOCAL"

if [ ! -f "$CA_CERT" ]; then
  echo "ERRO: CA do Vaultwarden não encontrada em $CA_CERT." >&2
  exit 1
fi
export NODE_EXTRA_CA_CERTS="$CA_CERT"

# -----------------------------------------------------------------------
# 2. Login no Vaultwarden como agente, sincroniza
# -----------------------------------------------------------------------
bw logout >/dev/null 2>&1 || true
bw config server "$VAULTWARDEN_SERVER" >/dev/null
BW_SESSION="$(bw login "$VAULTWARDEN_AGENT_EMAIL" "$VAULTWARDEN_AGENT_PASSWORD" --raw)"
export BW_SESSION
bw sync >/dev/null
echo "  ✓ login Vaultwarden ($VAULTWARDEN_AGENT_EMAIL)"

# -----------------------------------------------------------------------
# 3. Resolve organização + collection pelo nome (evita UUID fixo no script)
# -----------------------------------------------------------------------
ORG_ID="$(bw list organizations | jq -r --arg n "$ORG_NAME" '.[] | select(.name==$n) | .id')"
if [ -z "$ORG_ID" ]; then
  echo "ERRO: organização '$ORG_NAME' não encontrada para esta conta." >&2
  bw logout >/dev/null 2>&1 || true
  exit 1
fi

COLLECTION_ID="$(bw list org-collections --organizationid "$ORG_ID" | jq -r --arg n "$COLLECTION_NAME" '.[] | select(.name==$n) | .id')"
if [ -z "$COLLECTION_ID" ]; then
  echo "ERRO: collection '$COLLECTION_NAME' não encontrada na organização '$ORG_NAME'." >&2
  bw logout >/dev/null 2>&1 || true
  exit 1
fi

# -----------------------------------------------------------------------
# 4. Materializa cada item (login->env var, ou nota segura->arquivo)
# -----------------------------------------------------------------------
umask 077
{
  echo "# gerado por vault-refresh.sh em $(date -Iseconds) — não editar manualmente"
} > "$OUT_FILE"

ITEMS="$(bw list items --organizationid "$ORG_ID" --collectionid "$COLLECTION_ID")"
COUNT=0
SKIPPED=0
while IFS= read -r item; do
  NAME="$(echo "$item" | jq -r '.name')"
  PREFIX="$(echo "$item" | jq -r '(.fields // []) | map(select(.name=="env_prefix")) | .[0].value // empty')"
  MATERIALIZE_PATH="$(echo "$item" | jq -r '(.fields // []) | map(select(.name=="materialize_path")) | .[0].value // empty')"
  DERIVE_PUBKEY="$(echo "$item" | jq -r '(.fields // []) | map(select(.name=="derive_pubkey")) | .[0].value // empty')"

  if [ -n "$MATERIALIZE_PATH" ]; then
    EXPANDED_PATH="${MATERIALIZE_PATH/#\~/$HOME}"
    mkdir -p "$(dirname "$EXPANDED_PATH")"
    echo "$item" | jq -r '.notes // empty' > "$EXPANDED_PATH"
    chmod 600 "$EXPANDED_PATH"
    echo "  ✓ $EXPANDED_PATH  (item: $NAME)"
    COUNT=$((COUNT + 1))
    if [ "$DERIVE_PUBKEY" = "true" ]; then
      if ssh-keygen -y -f "$EXPANDED_PATH" > "${EXPANDED_PATH}.pub" 2>/dev/null; then
        chmod 644 "${EXPANDED_PATH}.pub"
        echo "  ✓ ${EXPANDED_PATH}.pub (derivada de $EXPANDED_PATH)"
      else
        echo "  ⚠ falha ao derivar chave pública de $EXPANDED_PATH" >&2
      fi
    fi
    continue
  fi

  if [ -z "$PREFIX" ]; then
    echo "  ⚠ item '$NAME' sem env_prefix nem materialize_path — ignorado"
    SKIPPED=$((SKIPPED + 1))
    continue
  fi
  USERNAME="$(echo "$item" | jq -r '.login.username // empty')"
  PASSWORD="$(echo "$item" | jq -r '.login.password // empty')"
  {
    echo "export ${PREFIX}_USERNAME=\"${USERNAME}\""
    echo "export ${PREFIX}_PASSWORD=\"${PASSWORD}\""
  } >> "$OUT_FILE"
  echo "  ✓ ${PREFIX}_USERNAME / ${PREFIX}_PASSWORD  (item: $NAME)"
  COUNT=$((COUNT + 1))
done < <(echo "$ITEMS" | jq -c '.[]')

chmod 600 "$OUT_FILE"

bw logout >/dev/null 2>&1 || true

echo
echo "OK — $COUNT item(ns) materializados em $OUT_FILE ($SKIPPED ignorado(s) sem env_prefix)."
echo "Para carregar no shell atual:"
echo "  source $OUT_FILE"
