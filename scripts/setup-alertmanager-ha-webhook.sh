#!/usr/bin/env bash
# setup-alertmanager-ha-webhook.sh — liga o Alertmanager ao Home Assistant por webhook.
#
# O que faz (rode no terminal do operador, com o kubeconfig do lab):
#   1. gera um ID de webhook aleatório (a URL com esse ID É a credencial: quem a conhece dispara a
#      automação), sem exibi-lo em log nem gravá-lo em arquivo;
#   2. cria o Secret `alertmanager-ha-webhook` (chave `url`) no namespace `monitoring`, direto no
#      cluster. Nada de segredo no Git;
#   3. imprime, só no seu terminal, o YAML da automação para colar no Home Assistant.
#
# Ordem correta: este script -> colar a automação no HA -> `helm upgrade` com o helm-values.yaml.
# O Secret precisa existir antes do upgrade (o pod do Alertmanager monta esse Secret).
#
# Variáveis:
#   HA_URL      base do Home Assistant (default http://192.168.1.107:8123; o IP é DHCP, ver
#               context/facts/homeassistant-lab.md — fixe uma reserva no roteador)
#   KUBECONFIG  default ~/.kube/infra-lab.yaml
#   NOTIFY      serviço de notificação do HA (default notify.notify; troque por
#               notify.mobile_app_<seu_celular> para chegar no app)
set -euo pipefail
umask 077

HA_URL="${HA_URL:-http://192.168.1.107:8123}"
NOTIFY="${NOTIFY:-notify.notify}"
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/infra-lab.yaml}"
NS=monitoring
NAME=alertmanager-ha-webhook

command -v openssl >/dev/null || { echo "openssl nao encontrado" >&2; exit 1; }
command -v kubectl >/dev/null || { echo "kubectl nao encontrado" >&2; exit 1; }

if kubectl -n "$NS" get secret "$NAME" >/dev/null 2>&1; then
  echo "O Secret $NAME ja existe em $NS. Para trocar o webhook, apague-o antes:" >&2
  echo "  kubectl -n $NS delete secret $NAME" >&2
  exit 1
fi

ID="alertmanager-lab-$(openssl rand -hex 24)"

# A URL vai por stdin/arquivo temporario: fora do argv, do historico e dos logs.
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
printf '%s/api/webhook/%s' "${HA_URL%/}" "$ID" > "$TMP"
kubectl -n "$NS" create secret generic "$NAME" --from-file=url="$TMP" >/dev/null
echo "Secret $NAME criado em $NS." >&2

cat <<EOF

=== Cole no Home Assistant: Configuracoes > Automacoes > Criar > Editar em YAML ===
(este texto contem o ID do webhook: nao o cole em chat, ticket ou Git)

alias: Alertas do lab (Alertmanager)
description: Recebe os alertas do Alertmanager do lab-k8s-01 e notifica no celular.
mode: queued
triggers:
  - trigger: webhook
    webhook_id: $ID
    allowed_methods:
      - POST
    local_only: true
actions:
  - action: $NOTIFY
    data:
      title: >-
        {{ 'RESOLVIDO' if trigger.json.status == 'resolved' else 'ALERTA' }}:
        {{ trigger.json.commonLabels.alertname | default('lab') }}
      message: >-
        {% for a in trigger.json.alerts %}- {{ a.annotations.summary | default(a.labels.alertname) }}
        ({{ a.labels.namespace | default('-') }}){% if not loop.last %}
        {% endif %}{% endfor %}

=== Fim do YAML ===
Depois: helm upgrade kube-prometheus-stack ... -f kubernetes/monitoring/kube-prometheus-stack/helm-values.yaml
EOF
