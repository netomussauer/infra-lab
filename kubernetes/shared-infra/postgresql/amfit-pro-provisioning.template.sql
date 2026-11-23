-- TEMPLATE ONLY — run once by an authorized PostgreSQL administrator after
-- supplying amfit_pro_password through psql -v. Do not store that value here.
--   psql -v amfit_pro_password=... -f amfit-pro-provisioning.template.sql
-- This follows the existing dedicated-database and dedicated-role convention.
-- This script is intentionally not idempotent: it fails if the role or database
-- already exists. The operator must verify absence before the one authorized run.
\set ON_ERROR_STOP on

CREATE ROLE amfit_pro LOGIN PASSWORD :'amfit_pro_password';
CREATE DATABASE amfit_pro OWNER amfit_pro;

\connect amfit_pro

-- Extensions need superuser privileges (pg_trgm/unaccent/pgcrypto are not all trusted),
-- so they are created here by the administrator, before the app role takes over.
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS unaccent;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT ALL ON SCHEMA public TO amfit_pro;
