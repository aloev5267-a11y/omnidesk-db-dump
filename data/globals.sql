--
-- PostgreSQL cluster globals for the Omnidesk database
-- Source: 150.241.81.161, PostgreSQL 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1)
-- Dump date: 2026-11-29 12:10 UTC
--
-- SANITIZED: the SCRAM-SHA-256 verifier of the "omnidesk" role was removed from
-- this copy on purpose. A password hash is a credential, not data: it is not
-- needed to restore the database and it can be cracked offline. The original
-- file is kept on the server at
-- /root/omnidesk-db-dump-2026-11-29/globals.sql (mode 600, root only).
--
-- To recreate the role with a fresh password instead:
--   CREATE ROLE omnidesk WITH LOGIN PASSWORD '<new-password>';
--

SET default_transaction_read_only = off;

SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;

--
-- Roles
--
CREATE ROLE omnidesk;
ALTER ROLE omnidesk WITH NOSUPERUSER INHERIT NOCREATEROLE NOCREATEDB LOGIN NOREPLICATION NOBYPASSRLS;

CREATE ROLE postgres;
ALTER ROLE postgres WITH SUPERUSER INHERIT CREATEROLE CREATEDB LOGIN REPLICATION BYPASSRLS;

--
-- User Configurations
--

--
-- PostgreSQL database cluster dump complete
--
