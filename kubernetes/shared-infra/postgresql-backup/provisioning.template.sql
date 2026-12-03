-- TEMPLATE ONLY — run once by an authorized PostgreSQL administrator over the pod's local socket
-- (kubectl exec -i -n shared-infra postgresql-0 -- psql -U postgres -f -), passing the generated
-- password through the statement text on stdin. Do not store that value here or in shell history.
-- Read-only role used by the postgresql-backup CronJob: it can read every table and sequence of
-- every database (pg_read_all_data) and nothing else. It is not idempotent on purpose: it fails if
-- the role already exists.
-- BYPASSRLS is required: pg_read_all_data does NOT cross row-level security, and databases with
-- FORCE ROW LEVEL SECURITY (amfit_pro) make pg_dump fail ("query would be affected by row-level
-- security policy"). The role stays read-only (default_transaction_read_only) with 2 connections max.
-- Never replace this by pg_dump --enable-row-security: it would dump only the visible rows, silently.
-- Existing installations (role created before 2026-12-03), once, as the superuser:
--   ALTER ROLE backup_ro BYPASSRLS;
\set ON_ERROR_STOP on

CREATE ROLE backup_ro LOGIN PASSWORD '<GENERATED_BACKUP_PASSWORD>'
  NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS CONNECTION LIMIT 2;
GRANT pg_read_all_data TO backup_ro;
ALTER ROLE backup_ro SET default_transaction_read_only = on;
