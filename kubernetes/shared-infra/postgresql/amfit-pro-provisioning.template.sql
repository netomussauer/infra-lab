-- TEMPLATE ONLY — run once by an authorized PostgreSQL administrator after
-- supplying amfit_pro_password, amfit_pro_app_password and amfit_pro_worker_password through psql -v. Do not store those values here.
--   psql -v amfit_pro_password=... -v amfit_pro_app_password=... -v amfit_pro_worker_password=... -f amfit-pro-provisioning.template.sql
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

-- Runtime roles (the amfit_pro owner role keeps owning schema and tables).
-- amfit_pro_app is the API role: subject to RLS. amfit_pro_worker is for
-- background workers: BYPASSRLS, never superuser.
-- Table/sequence DML grants are NOT issued here: they come from the project's
-- migrations (run as amfit_pro), which GRANT to these roles.
CREATE ROLE amfit_pro_app LOGIN PASSWORD :'amfit_pro_app_password';
CREATE ROLE amfit_pro_worker LOGIN BYPASSRLS PASSWORD :'amfit_pro_worker_password';
GRANT CONNECT ON DATABASE amfit_pro TO amfit_pro_app, amfit_pro_worker;
GRANT USAGE ON SCHEMA public TO amfit_pro_app, amfit_pro_worker;

-- The project's migrations (run as amfit_pro, not a superuser) create
-- SECURITY DEFINER functions and hand them to the worker with
-- ALTER FUNCTION ... OWNER TO amfit_pro_worker (migrations 000013-000015).
-- That needs amfit_pro to be a member of amfit_pro_worker, and the new owner
-- to hold CREATE on the function's schema.
GRANT amfit_pro_worker TO amfit_pro;
GRANT CREATE ON SCHEMA public TO amfit_pro_worker;
