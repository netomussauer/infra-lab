# Backup do PostgreSQL compartilhado

Backup lógico diário (`pg_dump -Fc`) de todos os bancos de aplicação do `postgresql-0` para o NAS
`192.168.1.112`, export NFS `/nasmussauer/backup` (share `backup`). Antes disso o único backup era
um `pg_dump` manual; o dado vive em PVC `local-path` (disco de um único nó).

| Arquivo | Papel |
|---|---|
| `cronjob.yaml` | ConfigMap com o script e CronJob `postgresql-backup` (03:30 America/Sao_Paulo) |
| `provisioning.template.sql` | Cria o role `backup_ro` (somente leitura); template, sem senha |
| `backup-credentials.sealed.yaml` | SealedSecret `postgresql-backup-credentials` (chave `PGPASSWORD`) |
| `prometheusrule.yaml` | Alertas `PostgresBackupFailed` e `PostgresBackupStale` |

## O que é copiado

Todo banco que permite conexão, exceto `postgres`, templates e bancos `*_test`: hoje `amactive`,
`amfit`, `realtpmsys` e `training_hub`. Mais `globals.sql` (`pg_dumpall --globals-only
--no-role-passwords`): papéis e atributos, **sem** senhas (elas estão nos Secrets selados dos
projetos). Banco novo entra sozinho no dia seguinte.

## Layout no NAS

```
/nasmussauer/backup/postgresql/AAAA-MM-DD-HHMM/
    <banco>.dump          pg_dump -Fc
    globals.sql
    SHA256SUMS
```

Uma execução grava em `...HHMM.partial` e só renomeia no fim, depois de cada dump passar em
`pg_restore --list` e de o `SHA256SUMS` existir. **Diretório sem `.partial` = backup completo.**
Retenção: tudo com menos de 30 dias e o primeiro de cada mês por 12 meses; o resto é apagado ao
fim de cada execução bem-sucedida.

## Papel `backup_ro`, RLS e falha parcial

- `pg_read_all_data` **não** atravessa a segurança por linha (RLS). Bancos com `FORCE ROW LEVEL
  SECURITY` (`amfit_pro`) fazem o `pg_dump` falhar com "query would be affected by row-level security
  policy". O role precisa de `BYPASSRLS` (ver `provisioning.template.sql`); segue somente leitura, com
  no máximo 2 conexões. Nunca use `pg_dump --enable-row-security`: o dump sairia só com as linhas
  visíveis, sem aviso.
- Se o role já existia (criado antes de 2026-12-03): `ALTER ROLE backup_ro BYPASSRLS;` uma vez, como
  superusuário.
- Falha em um banco não interrompe os demais. O job faz o dump dos outros, grava a pasta como
  `AAAA-MM-DD-HHMM.incompleto` (com `FALHAS.txt`, sem `SHA256SUMS`) e **termina com erro**, o que
  aciona `PostgresBackupFailed`. Só pasta sem `.partial` e sem `.incompleto` é backup completo.
  Pastas `.incompleto` são apagadas depois de 30 dias.
- Incidente (2026-11-29 a 2026-12-03): sem `BYPASSRLS` o dump do `amfit_pro` falhou toda noite e, por
  a execução parar na primeira falha, `realtpmsys` e `training_hub` também ficaram sem backup.

## Por que assim (NAS Seagate BlackArmor)

- NFSv3 apenas (ADR-009); o volume é montado direto no pod com `nfs:`, não por PVC (ADR-005).
- `root_squash`: tudo é gravado como `nobody` (65534). A raiz do share é `root:1000` modo 775, então
  o job roda como UID 1000, sem root. Testado em 2026-11-13 com pods descartáveis.
- O NAS está na mesma LAN: protege contra perda do nó ou do PVC, **não** contra perda do local.

## Aplicar (cada passo escreve no cluster e exige aprovação)

1. Gerar a senha localmente (`openssl rand -base64 32`), criar o role: `provisioning.template.sql`
   com a senha, por `kubectl exec -i -n shared-infra postgresql-0 -- psql -U postgres` pela stdin.
2. Criar o Secret `postgresql-backup-credentials` (namespace `shared-infra`, chave `PGPASSWORD`) com a
   mesma senha, selar com `scripts/seal-secret.sh` e versionar só o `backup-credentials.sealed.yaml`.
3. `kubectl apply -f backup-credentials.sealed.yaml -f cronjob.yaml -f prometheusrule.yaml`.
4. Primeira execução manual: `kubectl create job -n shared-infra --from=cronjob/postgresql-backup
   postgresql-backup-manual-1`, ler o log e conferir a pasta no NAS.

## Verificar

```bash
kubectl get cronjob,job -n shared-infra | grep backup
kubectl logs -n shared-infra job/<job>          # "backup completo: ..." ao fim
```

No NAS: pasta nova sem `.partial`, um `.dump` por banco, `SHA256SUMS` presente. A integridade se confere
com `sha256sum -c SHA256SUMS` dentro da pasta.

## Restaurar

Restaure sempre primeiro em um banco descartável e só depois, se for o caso, no definitivo.

```bash
# 1. Copiar o dump do NAS para uma máquina com acesso ao NAS e ao cluster (ou montar o NFS no pod)
# 2. Criar o banco destino com o dono certo (os papéis estão em globals.sql, sem senha)
kubectl exec -i -n shared-infra postgresql-0 -- psql -U postgres -c 'CREATE DATABASE training_hub_restore OWNER training_hub'
# 3. Restaurar (pode haver avisos de ownership se o papel não existir)
kubectl exec -i -n shared-infra postgresql-0 -- pg_restore -U postgres -d training_hub_restore --no-owner --role=training_hub < training_hub.dump
# 4. Conferir contagens de linhas contra o banco de origem e remover o banco temporário
kubectl exec -n shared-infra postgresql-0 -- psql -U postgres -c 'DROP DATABASE training_hub_restore'
```

Para um desastre completo: recriar os papéis (`globals.sql`, definindo as senhas a partir dos
Secrets), criar cada banco e restaurar os dumps.

## Alertas

- `PostgresBackupFailed`: algum Job `postgresql-backup-*` falhou.
- `PostgresBackupStale`: sem sucesso há mais de 26 horas. Antes da primeira execução bem-sucedida a série
  não existe e este alerta não dispara: faça a execução manual do passo 4 logo após aplicar.

## Limites conhecidos

- Backup lógico a cada 24 h: o RPO é de até um dia.
- Sem cópia fora do local. Um segundo destino (outro disco ou nuvem) é um passo futuro.
- O restore foi testado em 2026-11-13: `training_hub` restaurado em banco descartável com contagens iguais às da origem.
- O host de virtualização do lab trava de forma recorrente (queda do `k3s-server` de 15/11 16:52 a 16/11 09:12, que
  custou o backup das 03:30 de 16/11). O dono fará manutenção preventiva do host mais adiante, sem data. Por isso o
  CronJob tem `startingDeadlineSeconds: 43200`: a execução perdida roda uma vez quando o control plane volta (validado em
  16/11). Depois de uma queda, confira se existe a pasta do dia em `/nasmussauer/backup/postgresql/`.
