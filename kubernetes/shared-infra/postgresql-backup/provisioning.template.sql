-- TEMPLATE ONLY — run once by an authorized PostgreSQL administrator over the pod's local socket
-- (kubectl exec -i -n shared-infra postgresql-0 -- psql -U postgres -f -), passing the generated
-- password through the statement text on stdin. Do not store that value here or in shell history.
-- Read-only role used by the postgresql-backup CronJob: it can read every table and sequence of
-- every database (pg_read_all_data) and nothing else. It is not idempotent on purpose: it fails if
-- the role already exists.
\set ON_ERROR_STOP on

CREATE ROLE backup_ro LOGIN PASSWORD '<GENERATED_BACKUP_PASSWORD>'
  NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION CONNECTION LIMIT 2;
GRANT pg_read_all_data TO backup_ro;
ALTER ROLE backup_ro SET default_transaction_read_only = on;
