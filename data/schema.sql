--
-- PostgreSQL database dump
--

\restrict WiAlOekFPePNvmIl2fk6DqCZ9to8O23E7rOkVr4jU6lDvf6svdmbNABqCijH2Gv

-- Dumped from database version 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1)
-- Dumped by pg_dump version 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: pg_trgm; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA public;


--
-- Name: EXTENSION pg_trgm; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION pg_trgm IS 'text similarity measurement and index searching based on trigrams';


--
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;


--
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';


--
-- Name: vector; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA public;


--
-- Name: EXTENSION vector; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION vector IS 'vector data type and ivfflat and hnsw access methods';


--
-- Name: compare_uuid_text(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.compare_uuid_text(uuid_val uuid, text_val text) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    AS $$
BEGIN
    RETURN uuid_val::TEXT = text_val;
END;
$$;


--
-- Name: conversations_stamp_traffic_source(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.conversations_stamp_traffic_source() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF NEW.traffic_source_id IS NULL AND NEW.manager_id IS NOT NULL THEN
    SELECT traffic_source_id INTO NEW.traffic_source_id
      FROM managers WHERE id = NEW.manager_id;
  END IF;
  RETURN NEW;
END;
$$;


--
-- Name: notify_channel_jobs(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.notify_channel_jobs() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF (NEW.status = 'queued') THEN
    PERFORM pg_notify('channel_jobs', NEW.id::text);
  END IF;
  RETURN NEW;
END;
$$;


--
-- Name: notify_deploy_jobs(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.notify_deploy_jobs() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF (NEW.status = 'queued') THEN
    PERFORM pg_notify('deploy_jobs', NEW.id::text);
  END IF;
  RETURN NEW;
END;
$$;


--
-- Name: notify_lead_card_change(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.notify_lead_card_change() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
  rec RECORD;
BEGIN
  rec := COALESCE(NEW, OLD);
  PERFORM pg_notify('realtime', json_build_object(
    'type', 'lead',
    'id', rec.id,
    'managerId', rec.manager_id,
    'curatorId', rec.curator_id
  )::text);
  RETURN COALESCE(NEW, OLD);
END;
$$;


--
-- Name: notify_realtime(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.notify_realtime() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
  payload json;
  conv    record;
BEGIN
  IF (TG_TABLE_NAME = 'messages') THEN
    SELECT c.manager_id, c.curator_id, c.channel_id, c.channel_type,
           c.contact_handle, c.contact_name
      INTO conv
      FROM conversations c
     WHERE c.id = NEW.conversation_id;

    IF (TG_OP = 'UPDATE') THEN
      payload := json_build_object(
        'type', 'message',
        'event', 'update',
        'managerId', conv.manager_id,
        'curatorId', conv.curator_id,
        'channelId', conv.channel_id,
        'channelType', conv.channel_type,
        'conversationId', NEW.conversation_id,
        'contactHandle', conv.contact_handle,
        'contactName', conv.contact_name,
        'id', NEW.id,
        'direction', NEW.direction,
        'body', NEW.body,
        'reactions', NEW.reactions,
        'deletedAt', NEW.deleted_at,
        'deletedOrigin', NEW.deleted_origin,
        'status', NEW.status,
        'errorReason', NEW.error_reason
      );
    ELSE
      payload := json_build_object(
        'type', 'message',
        'event', 'insert',
        'managerId', conv.manager_id,
        'curatorId', conv.curator_id,
        'channelId', conv.channel_id,
        'channelType', conv.channel_type,
        'conversationId', NEW.conversation_id,
        'contactHandle', conv.contact_handle,
        'contactName', conv.contact_name,
        'id', NEW.id,
        'direction', NEW.direction,
        'body', NEW.body,
        'author', NEW.author,
        'createdAt', NEW.created_at,
        'status', NEW.status,
        'errorReason', NEW.error_reason
      );
    END IF;

  ELSIF (TG_TABLE_NAME = 'conversations') THEN
    payload := json_build_object(
      'type', 'conversation',
      'managerId', NEW.manager_id,
      'curatorId', NEW.curator_id,
      'channelId', NEW.channel_id,
      'channelType', NEW.channel_type,
      'id', NEW.id,
      'contactHandle', NEW.contact_handle,
      'contactName', NEW.contact_name,
      'lastMessage', NEW.last_message,
      'unread', NEW.unread
    );

  ELSIF (TG_TABLE_NAME = 'channels') THEN
    payload := json_build_object(
      'type', 'channel',
      'managerId', NEW.manager_id,
      'id', NEW.id,
      'status', NEW.status,
      'sessionStatus', NEW.session_status
    );
  END IF;

  -- pg_notify caps payloads at 8000 bytes; strip bulky text if needed.
  IF octet_length(payload::text) > 7800 THEN
    payload := (
      payload::jsonb - 'body' - 'lastMessage'
      || '{"truncated": true}'::jsonb
    )::json;
  END IF;

  PERFORM pg_notify('realtime', payload::text);
  RETURN NEW;
END;
$$;


--
-- Name: notify_source_change(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.notify_source_change() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
  rec RECORD;
  sid UUID;
BEGIN
  rec := COALESCE(NEW, OLD);
  IF TG_TABLE_NAME = 'traffic_sources' THEN
    sid := rec.id;
  ELSE
    sid := rec.source_id;
  END IF;
  PERFORM pg_notify('realtime', json_build_object(
    'type', 'source',
    'sourceId', sid,
    'buyerId', rec.buyer_id
  )::text);
  RETURN COALESCE(NEW, OLD);
END;
$$;


--
-- Name: set_conversation_first_message_at(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.set_conversation_first_message_at() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  UPDATE conversations
     SET first_message_at =
           LEAST(COALESCE(first_message_at, NEW.created_at), NEW.created_at)
   WHERE id = NEW.conversation_id
     AND (first_message_at IS NULL OR first_message_at > NEW.created_at);
  RETURN NEW;
END;
$$;


--
-- Name: touch_session_status_changed_at(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.touch_session_status_changed_at() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF NEW.session_status IS DISTINCT FROM OLD.session_status THEN
    NEW.session_status_changed_at := now();
  END IF;
  RETURN NEW;
END;
$$;


--
-- Name: uuid_text_compare(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uuid_text_compare(uuid_val uuid, text_val text) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    AS $$
BEGIN
    RETURN uuid_val::TEXT = text_val;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: admin_audit_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.admin_audit_log (
    id bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    actor_id text DEFAULT ''::text NOT NULL,
    actor_name text DEFAULT ''::text NOT NULL,
    action text NOT NULL,
    target_id text,
    summary text DEFAULT ''::text NOT NULL,
    detail jsonb
);


--
-- Name: admin_audit_log_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.admin_audit_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: admin_audit_log_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.admin_audit_log_id_seq OWNED BY public.admin_audit_log.id;


--
-- Name: ai_assist_lessons; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_assist_lessons (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    situation text DEFAULT ''::text NOT NULL,
    draft text DEFAULT ''::text NOT NULL,
    corrected text DEFAULT ''::text NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    source text DEFAULT 'manual'::text NOT NULL
);


--
-- Name: ai_assist_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_assist_settings (
    id boolean DEFAULT true NOT NULL,
    enabled boolean DEFAULT false NOT NULL,
    tone text DEFAULT 'professional'::text NOT NULL,
    persona text DEFAULT ''::text NOT NULL,
    playbook jsonb DEFAULT '[]'::jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    model text DEFAULT ''::text NOT NULL,
    temperature real DEFAULT 0.7 NOT NULL,
    max_tokens integer DEFAULT 400 NOT NULL,
    aggressiveness smallint DEFAULT 2 NOT NULL,
    CONSTRAINT ai_assist_settings_aggr_check CHECK (((aggressiveness >= 0) AND (aggressiveness <= 3))),
    CONSTRAINT ai_assist_settings_maxtok_range CHECK (((max_tokens >= 50) AND (max_tokens <= 4000))),
    CONSTRAINT ai_assist_settings_singleton CHECK ((id = true)),
    CONSTRAINT ai_assist_settings_temp_range CHECK (((temperature >= (0)::double precision) AND (temperature <= (2)::double precision)))
);


--
-- Name: ai_check_cases; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_check_cases (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    client_message text NOT NULL,
    expectation text NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ai_check_cases_client_message_check CHECK (((char_length(client_message) >= 1) AND (char_length(client_message) <= 2000))),
    CONSTRAINT ai_check_cases_expectation_check CHECK (((char_length(expectation) >= 1) AND (char_length(expectation) <= 1000)))
);


--
-- Name: ai_copilot_notes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_copilot_notes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    body text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ai_copilot_notes_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 1000)))
);


--
-- Name: ai_directives; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_directives (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    body text NOT NULL,
    sort_order integer DEFAULT 0 NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: ai_experiment_assignments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_experiment_assignments (
    experiment_id uuid NOT NULL,
    conversation_id uuid NOT NULL,
    branch text NOT NULL,
    assigned_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ai_experiment_assignments_branch_check CHECK ((branch = ANY (ARRAY['A'::text, 'B'::text])))
);


--
-- Name: ai_experiments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_experiments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    overrides jsonb DEFAULT '{}'::jsonb NOT NULL,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    stopped_at timestamp with time zone,
    winner text,
    CONSTRAINT ai_experiments_status_check CHECK ((status = ANY (ARRAY['active'::text, 'stopped'::text]))),
    CONSTRAINT ai_experiments_winner_check CHECK ((winner = ANY (ARRAY['A'::text, 'B'::text])))
);


--
-- Name: ai_followup_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_followup_settings (
    id boolean DEFAULT true NOT NULL,
    enabled boolean DEFAULT false NOT NULL,
    delay_hours integer DEFAULT 24 NOT NULL,
    max_touches integer DEFAULT 2 NOT NULL,
    quiet_start integer DEFAULT 21 NOT NULL,
    quiet_end integer DEFAULT 9 NOT NULL,
    quiet_tz text DEFAULT 'Europe/Moscow'::text NOT NULL,
    channels jsonb DEFAULT '["livechat", "whatsapp", "vk", "max", "telegram"]'::jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ai_followup_settings_delay_hours_check CHECK (((delay_hours >= 1) AND (delay_hours <= 720))),
    CONSTRAINT ai_followup_settings_id_check CHECK (id),
    CONSTRAINT ai_followup_settings_max_touches_check CHECK (((max_touches >= 1) AND (max_touches <= 5))),
    CONSTRAINT ai_followup_settings_quiet_end_check CHECK (((quiet_end >= 0) AND (quiet_end <= 23))),
    CONSTRAINT ai_followup_settings_quiet_start_check CHECK (((quiet_start >= 0) AND (quiet_start <= 23)))
);


--
-- Name: ai_followup_touches; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_followup_touches (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    conversation_id uuid NOT NULL,
    message_id uuid,
    touch_no integer DEFAULT 1 NOT NULL,
    sent_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: ai_generation_metrics; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_generation_metrics (
    id bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    model text DEFAULT ''::text NOT NULL,
    runtime text DEFAULT ''::text NOT NULL,
    purpose text DEFAULT 'reply'::text NOT NULL,
    outcome text DEFAULT 'ok'::text NOT NULL,
    latency_ms integer,
    prompt_tokens integer,
    completion_tokens integer,
    conversation_id uuid
);


--
-- Name: ai_generation_metrics_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ai_generation_metrics_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ai_generation_metrics_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.ai_generation_metrics_id_seq OWNED BY public.ai_generation_metrics.id;


--
-- Name: ai_knowledge; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_knowledge (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    title text DEFAULT ''::text NOT NULL,
    content text NOT NULL,
    embedding public.vector(1536),
    enabled boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: ai_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE UNLOGGED TABLE public.ai_logs (
    id bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    level text DEFAULT 'info'::text NOT NULL,
    source text DEFAULT 'ai'::text NOT NULL,
    event text DEFAULT ''::text NOT NULL,
    message text DEFAULT ''::text NOT NULL,
    conversation_id uuid,
    channel_type text,
    meta jsonb
)
WITH (autovacuum_vacuum_scale_factor='0', autovacuum_vacuum_threshold='200', autovacuum_vacuum_cost_delay='0', autovacuum_analyze_scale_factor='0', autovacuum_analyze_threshold='500');


--
-- Name: ai_logs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE UNLOGGED SEQUENCE public.ai_logs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ai_logs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.ai_logs_id_seq OWNED BY public.ai_logs.id;


--
-- Name: ai_manual_corrections; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_manual_corrections (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    conversation_id uuid,
    channel_id uuid,
    account_label text DEFAULT ''::text NOT NULL,
    context text DEFAULT ''::text NOT NULL,
    target_role text DEFAULT 'ai'::text NOT NULL,
    target_message text DEFAULT ''::text NOT NULL,
    instruction text DEFAULT ''::text NOT NULL
);


--
-- Name: app_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.app_settings (
    key text NOT NULL,
    value jsonb DEFAULT '{}'::jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: audit_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.audit_log (
    id bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    actor_role text NOT NULL,
    actor_id uuid,
    actor_label text NOT NULL,
    action text NOT NULL,
    entity_type text,
    entity_id text,
    details jsonb DEFAULT '{}'::jsonb NOT NULL
);


--
-- Name: audit_log_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.audit_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: audit_log_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.audit_log_id_seq OWNED BY public.audit_log.id;


--
-- Name: autopilot_fires; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.autopilot_fires (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    rule_id uuid NOT NULL,
    conversation_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: autopilot_rules; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.autopilot_rules (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    manager_id uuid NOT NULL,
    name text DEFAULT ''::text NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    sort_order integer DEFAULT 0 NOT NULL,
    event text DEFAULT 'first_message'::text NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: autopilot_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.autopilot_settings (
    manager_id uuid NOT NULL,
    enabled boolean DEFAULT false NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: broadcast_campaigns; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.broadcast_campaigns (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    channel_id uuid NOT NULL,
    context text NOT NULL,
    base_text text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'draft'::text NOT NULL,
    min_delay_sec integer DEFAULT 45 NOT NULL,
    max_delay_sec integer DEFAULT 90 NOT NULL,
    captcha_reply text DEFAULT 'Я не бот, ознакомлен с правилами'::text NOT NULL,
    not_before timestamp with time zone,
    consec_errors integer DEFAULT 0 NOT NULL,
    last_error text,
    batch_id uuid,
    CONSTRAINT broadcast_campaigns_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'running'::text, 'paused'::text, 'done'::text, 'failed'::text])))
);


--
-- Name: broadcast_targets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.broadcast_targets (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    campaign_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    raw_input text NOT NULL,
    resolved_peer_id text,
    resolved_title text,
    draft_text text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    error text,
    attempts integer DEFAULT 0 NOT NULL,
    not_before timestamp with time zone,
    sent_at timestamp with time zone,
    CONSTRAINT broadcast_targets_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'joining'::text, 'verifying'::text, 'sending'::text, 'sent'::text, 'needs_attention'::text, 'failed'::text, 'skipped'::text])))
);


--
-- Name: channel_jobs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.channel_jobs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    channel_id uuid NOT NULL,
    manager_id uuid,
    action text NOT NULL,
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    status text DEFAULT 'queued'::text NOT NULL,
    result jsonb,
    last_error text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    attempts integer DEFAULT 0 NOT NULL,
    not_before timestamp with time zone
);


--
-- Name: channel_secrets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.channel_secrets (
    channel_id uuid NOT NULL,
    tg_session_enc text,
    tg_api_id_enc text,
    tg_api_hash_enc text,
    wa_state_enc text,
    token_enc text,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    max_session_enc text
);


--
-- Name: channels; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.channels (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    manager_id uuid,
    type text NOT NULL,
    name text NOT NULL,
    detail text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_checked_at timestamp with time zone,
    phone text,
    proxy_id uuid,
    session_status text DEFAULT 'idle'::text NOT NULL,
    last_error text,
    connected_at timestamp with time zone,
    ingest_paused boolean DEFAULT false NOT NULL,
    session_status_changed_at timestamp with time zone DEFAULT now() NOT NULL,
    manually_stopped boolean DEFAULT false NOT NULL,
    CONSTRAINT channels_manager_required_check CHECK (((type = ANY (ARRAY['telegram_personal'::text, 'livechat'::text])) OR (manager_id IS NOT NULL))),
    CONSTRAINT channels_status_check CHECK ((status = ANY (ARRAY['connected'::text, 'pending'::text, 'error'::text, 'disconnected'::text]))),
    CONSTRAINT channels_type_check CHECK ((type = ANY (ARRAY['telegram'::text, 'whatsapp'::text, 'livechat'::text, 'max'::text, 'vk'::text, 'telegram_personal'::text])))
);


--
-- Name: COLUMN channels.manually_stopped; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.channels.manually_stopped IS 'True after an explicit stop job: excludes the channel from auto-revival and startup restore until an explicit start clears it.';


--
-- Name: cities; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cities (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    name_norm text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    region_id uuid
);


--
-- Name: console_schedules; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.console_schedules (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id text NOT NULL,
    label text NOT NULL,
    prompt text NOT NULL,
    schedule text NOT NULL,
    run_minute integer DEFAULT 540 NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    next_run_at timestamp with time zone NOT NULL,
    last_run_at timestamp with time zone,
    last_result text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: console_session_archive; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.console_session_archive (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id text NOT NULL,
    title text NOT NULL,
    turns jsonb DEFAULT '[]'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: console_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.console_sessions (
    user_id text NOT NULL,
    turns jsonb DEFAULT '[]'::jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: contact_avatars; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.contact_avatars (
    channel_id uuid NOT NULL,
    contact_handle text NOT NULL,
    media_blob_id uuid,
    has_photo boolean DEFAULT false NOT NULL,
    fetched_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: conversation_ai_memory; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.conversation_ai_memory (
    conversation_id uuid NOT NULL,
    summary text DEFAULT ''::text NOT NULL,
    turns_seen integer DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: TABLE conversation_ai_memory; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.conversation_ai_memory IS 'Manager-brain long-term memory (durable client facts) per conversation. Never used by the client simulator.';


--
-- Name: conversation_transfers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.conversation_transfers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    conversation_id uuid NOT NULL,
    from_manager_id uuid,
    to_manager_id uuid,
    note text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: conversations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.conversations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    channel_id uuid NOT NULL,
    manager_id uuid NOT NULL,
    channel_type text NOT NULL,
    contact_name text DEFAULT 'Unknown'::text NOT NULL,
    contact_handle text DEFAULT ''::text NOT NULL,
    last_message text DEFAULT ''::text NOT NULL,
    last_message_at timestamp with time zone DEFAULT now() NOT NULL,
    unread integer DEFAULT 0 NOT NULL,
    meta jsonb DEFAULT '{}'::jsonb NOT NULL,
    status text,
    status_updated_at timestamp with time zone,
    reply_dismissed_at timestamp with time zone,
    muted boolean DEFAULT false NOT NULL,
    contact_username text,
    visitor_no integer,
    status_detail text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    lead_code text,
    conversion_sent_at timestamp with time zone,
    contact_blocked boolean DEFAULT false NOT NULL,
    contact_name_hidden boolean DEFAULT false NOT NULL,
    ai_autopilot_enabled boolean DEFAULT false NOT NULL,
    ai_paused boolean DEFAULT false NOT NULL,
    ai_handoff_pending boolean DEFAULT false NOT NULL,
    ai_handoff_at timestamp with time zone,
    ai_enrolled boolean DEFAULT true NOT NULL,
    ai_enrolled_at timestamp with time zone DEFAULT now(),
    ai_enrolled_from_message_id uuid,
    first_message_at timestamp with time zone,
    god_read_at timestamp with time zone DEFAULT now() NOT NULL,
    curator_id uuid,
    transferred_to_curator_at timestamp with time zone,
    god_synthetic boolean DEFAULT false NOT NULL,
    traffic_source_id uuid,
    CONSTRAINT conversations_status_check CHECK ((status = ANY (ARRAY['unsubscribed'::text, 'handoff'::text, 'liquid'::text, 'not_liquid'::text, 'transferred'::text]))),
    CONSTRAINT conversations_status_detail_check CHECK (((status_detail IS NULL) OR ((status = 'not_liquid'::text) AND (status_detail = ANY (ARRAY['geo'::text, 'under18'::text, 'na'::text, 'trash'::text])))))
);


--
-- Name: cron_runs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cron_runs (
    id bigint NOT NULL,
    job text NOT NULL,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    duration_ms integer,
    ok boolean NOT NULL,
    error text
);


--
-- Name: cron_runs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.cron_runs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: cron_runs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.cron_runs_id_seq OWNED BY public.cron_runs.id;


--
-- Name: curator_cities; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.curator_cities (
    curator_id uuid NOT NULL,
    city text NOT NULL,
    city_norm text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: deploy_jobs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.deploy_jobs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    server_id uuid,
    app_id uuid,
    deployment_id uuid,
    action text NOT NULL,
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    status text DEFAULT 'queued'::text NOT NULL,
    result jsonb,
    last_error text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: device_push_tokens; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.device_push_tokens (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    manager_id uuid NOT NULL,
    platform text NOT NULL,
    token text NOT NULL,
    app_version text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_used_at timestamp with time zone,
    CONSTRAINT device_push_tokens_platform_check CHECK ((platform = ANY (ARRAY['ios'::text, 'android'::text])))
);


--
-- Name: finance_ad_accounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.finance_ad_accounts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    resource_id uuid NOT NULL,
    name text NOT NULL,
    platform text DEFAULT 'yandex_direct'::text NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    account_ref text DEFAULT ''::text NOT NULL,
    currency text DEFAULT 'RUB'::text NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    external_enabled boolean DEFAULT false NOT NULL,
    yandex_login text DEFAULT ''::text NOT NULL,
    yandex_token_enc text,
    last_sync_at timestamp with time zone,
    sync_error text DEFAULT ''::text NOT NULL
);


--
-- Name: finance_ad_overrides; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.finance_ad_overrides (
    account_id uuid NOT NULL,
    metric text NOT NULL,
    value numeric(16,2) DEFAULT 0 NOT NULL,
    baseline numeric(16,2) DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: finance_ad_stats; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.finance_ad_stats (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    account_id uuid NOT NULL,
    period_start date DEFAULT CURRENT_DATE NOT NULL,
    period_end date DEFAULT CURRENT_DATE NOT NULL,
    impressions bigint DEFAULT 0 NOT NULL,
    clicks bigint DEFAULT 0 NOT NULL,
    leads bigint DEFAULT 0 NOT NULL,
    spend numeric(14,2) DEFAULT 0 NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: finance_ad_sync_stats; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.finance_ad_sync_stats (
    account_id uuid NOT NULL,
    period_start date DEFAULT CURRENT_DATE NOT NULL,
    period_end date DEFAULT CURRENT_DATE NOT NULL,
    impressions bigint DEFAULT 0 NOT NULL,
    clicks bigint DEFAULT 0 NOT NULL,
    leads bigint DEFAULT 0 NOT NULL,
    spend numeric(14,2) DEFAULT 0 NOT NULL,
    synced_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: finance_ad_topups; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.finance_ad_topups (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    account_id uuid NOT NULL,
    amount numeric(14,2) DEFAULT 0 NOT NULL,
    topup_date date DEFAULT CURRENT_DATE NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: finance_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.finance_entries (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    section_id uuid NOT NULL,
    resource_id uuid NOT NULL,
    title text NOT NULL,
    type text DEFAULT 'expense'::text NOT NULL,
    amount numeric(14,2) DEFAULT 0 NOT NULL,
    status text DEFAULT 'planned'::text NOT NULL,
    notes text DEFAULT ''::text NOT NULL,
    entry_date date DEFAULT CURRENT_DATE NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    vendor text DEFAULT ''::text NOT NULL,
    due_date date,
    orig_amount numeric(14,2) DEFAULT 0 NOT NULL,
    orig_currency text DEFAULT 'USD'::text NOT NULL,
    fx_rate numeric(18,8) DEFAULT 1 NOT NULL
);


--
-- Name: finance_entry_tasks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.finance_entry_tasks (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    entry_id uuid NOT NULL,
    label text NOT NULL,
    done boolean DEFAULT false NOT NULL,
    sort_order integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: finance_resources; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.finance_resources (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    currency text DEFAULT 'USD'::text NOT NULL,
    archived boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: finance_sections; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.finance_sections (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    resource_id uuid NOT NULL,
    name text NOT NULL,
    sort_order integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: finance_vault_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.finance_vault_items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    resource_id uuid NOT NULL,
    category text DEFAULT 'credential'::text NOT NULL,
    title text NOT NULL,
    login text DEFAULT ''::text NOT NULL,
    secret_enc text,
    url text DEFAULT ''::text NOT NULL,
    extra_enc text,
    note text DEFAULT ''::text NOT NULL,
    tags text[] DEFAULT '{}'::text[] NOT NULL,
    favorite boolean DEFAULT false NOT NULL,
    sort_order integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: god_push_subscriptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.god_push_subscriptions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    endpoint text NOT NULL,
    p256dh text NOT NULL,
    auth text NOT NULL,
    user_agent text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_used_at timestamp with time zone
);


--
-- Name: god_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.god_settings (
    key text NOT NULL,
    value text NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: god_sites; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.god_sites (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    slug text NOT NULL,
    title text NOT NULL,
    api_key_hash text NOT NULL,
    state jsonb DEFAULT '{"balance": 0, "currency": "$", "campaigns": []}'::jsonb NOT NULL,
    revision integer DEFAULT 1 NOT NULL,
    last_seen_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    ext_label_seq integer,
    ext_version integer DEFAULT 0 NOT NULL,
    api_key_plain text
);


--
-- Name: hosting_apps; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.hosting_apps (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    server_id uuid NOT NULL,
    name text NOT NULL,
    repo_url text NOT NULL,
    branch text DEFAULT 'main'::text NOT NULL,
    domain text,
    runtime text DEFAULT 'node'::text NOT NULL,
    env_encrypted text,
    port integer,
    status text DEFAULT 'stopped'::text NOT NULL,
    last_error text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    repo_token_encrypted text,
    agent_notes text,
    auto_deploy boolean DEFAULT false NOT NULL,
    health_fail_count integer DEFAULT 0 NOT NULL
);


--
-- Name: hosting_deploy_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.hosting_deploy_logs (
    id bigint NOT NULL,
    deployment_id uuid NOT NULL,
    seq integer NOT NULL,
    stream text DEFAULT 'stdout'::text NOT NULL,
    line text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: hosting_deploy_logs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.hosting_deploy_logs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: hosting_deploy_logs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.hosting_deploy_logs_id_seq OWNED BY public.hosting_deploy_logs.id;


--
-- Name: hosting_deployments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.hosting_deployments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    app_id uuid NOT NULL,
    commit_hash text,
    status text DEFAULT 'queued'::text NOT NULL,
    trigger text DEFAULT 'manual'::text NOT NULL,
    started_at timestamp with time zone,
    finished_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    mode text DEFAULT 'manual'::text NOT NULL,
    summary text,
    site_url text,
    tokens_used integer
);


--
-- Name: hosting_servers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.hosting_servers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    ip_address text NOT NULL,
    ssh_port integer DEFAULT 22 NOT NULL,
    auth_type text DEFAULT 'ssh_key'::text NOT NULL,
    ssh_username text DEFAULT 'root'::text NOT NULL,
    secret_encrypted text,
    host_fingerprint text,
    status text DEFAULT 'unknown'::text NOT NULL,
    metrics jsonb DEFAULT '{}'::jsonb NOT NULL,
    last_error text,
    last_checked_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    agent_notes text
);


--
-- Name: lead_card_attachments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lead_card_attachments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    lead_card_id uuid NOT NULL,
    author_id uuid NOT NULL,
    kind text NOT NULL,
    media_blob_id uuid,
    message_id uuid,
    file_name text,
    mime text,
    byte_size bigint,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT lead_card_attachments_check CHECK (((media_blob_id IS NOT NULL) OR (message_id IS NOT NULL))),
    CONSTRAINT lead_card_attachments_kind_check CHECK ((kind = ANY (ARRAY['photo'::text, 'video'::text, 'video_note'::text])))
);


--
-- Name: lead_card_comment_revisions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lead_card_comment_revisions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    comment_id uuid NOT NULL,
    previous_body text NOT NULL,
    edited_by uuid,
    edited_by_name text,
    edited_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: lead_card_comments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lead_card_comments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    lead_card_id uuid NOT NULL,
    author_id uuid,
    body text NOT NULL,
    status text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    author_name text,
    edited_at timestamp with time zone
);


--
-- Name: lead_cards; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lead_cards (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    conversation_id uuid,
    manager_id uuid,
    curator_id uuid,
    full_name text DEFAULT ''::text NOT NULL,
    phone text DEFAULT ''::text NOT NULL,
    telegram_username text DEFAULT ''::text NOT NULL,
    city text DEFAULT ''::text NOT NULL,
    address text DEFAULT ''::text NOT NULL,
    vacancy text DEFAULT ''::text NOT NULL,
    transferred_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    status text,
    previous_status text,
    status_confirmed_at timestamp with time zone,
    status_confirmed_date date,
    archived_at timestamp with time zone,
    deleted_at timestamp with time zone,
    deleted_reason text,
    deleted_by uuid,
    telegram_id text DEFAULT ''::text NOT NULL,
    traffic_source_id uuid,
    team_id uuid,
    rework_trashed_at timestamp with time zone,
    CONSTRAINT lead_cards_previous_status_check CHECK (((previous_status IS NULL) OR (previous_status = ANY (ARRAY['new'::text, 'awaiting_exit'::text, 'training'::text, 'working'::text, 'temporarily_off'::text, 'refused'::text, 'ignore'::text, 'left'::text, 'no_contact'::text])))),
    CONSTRAINT lead_cards_status_check CHECK (((status IS NULL) OR (status = ANY (ARRAY['new'::text, 'awaiting_exit'::text, 'training'::text, 'working'::text, 'temporarily_off'::text, 'refused'::text, 'ignore'::text, 'left'::text, 'no_contact'::text]))))
);


--
-- Name: lead_notifications; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lead_notifications (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    recipient_id uuid NOT NULL,
    lead_card_id uuid,
    kind text NOT NULL,
    title text NOT NULL,
    body text NOT NULL,
    lead_name text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    seen_at timestamp with time zone
);


--
-- Name: lead_sla_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lead_sla_settings (
    id boolean DEFAULT true NOT NULL,
    archive_after_days integer DEFAULT 14 NOT NULL,
    ignore_alert_days integer DEFAULT 5 NOT NULL,
    awaiting_exit_alert_days integer DEFAULT 10 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT lead_sla_settings_archive_after_days_check CHECK (((archive_after_days >= 0) AND (archive_after_days <= 365))),
    CONSTRAINT lead_sla_settings_awaiting_exit_alert_days_check CHECK (((awaiting_exit_alert_days >= 0) AND (awaiting_exit_alert_days <= 365))),
    CONSTRAINT lead_sla_settings_id_check CHECK (id),
    CONSTRAINT lead_sla_settings_ignore_alert_days_check CHECK (((ignore_alert_days >= 0) AND (ignore_alert_days <= 365)))
);


--
-- Name: lead_status_history; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lead_status_history (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    lead_card_id uuid NOT NULL,
    curator_id uuid,
    curator_name text,
    status text,
    reason text DEFAULT 'confirm'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: lead_transfers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lead_transfers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    lead_card_id uuid NOT NULL,
    from_curator_id uuid,
    to_curator_id uuid,
    from_curator_name text,
    to_curator_name text,
    initiated_by uuid,
    initiated_by_role text DEFAULT 'manager'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: livechat_pending_leads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.livechat_pending_leads (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    channel_id uuid NOT NULL,
    contact_name text DEFAULT 'Website visitor'::text NOT NULL,
    contact_handle text NOT NULL,
    body text NOT NULL,
    meta jsonb DEFAULT '{}'::jsonb NOT NULL,
    resolved boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: livechat_visitor_seq; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.livechat_visitor_seq (
    channel_id uuid NOT NULL,
    next_no integer DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: login_bans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.login_bans (
    key text NOT NULL,
    strikes integer DEFAULT 1 NOT NULL,
    blocked_until timestamp with time zone NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: login_devices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.login_devices (
    manager_id uuid NOT NULL,
    device_key text NOT NULL,
    ip text NOT NULL,
    user_agent text,
    first_seen_at timestamp with time zone DEFAULT now() NOT NULL,
    last_seen_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: maintenance_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.maintenance_settings (
    id boolean DEFAULT true NOT NULL,
    fake_502 boolean DEFAULT false NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT maintenance_settings_singleton CHECK ((id = true))
);


--
-- Name: manager_scorecards; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.manager_scorecards (
    conversation_id uuid NOT NULL,
    score integer DEFAULT 0 NOT NULL,
    outcome text DEFAULT ''::text NOT NULL,
    strengths text DEFAULT ''::text NOT NULL,
    weaknesses text DEFAULT ''::text NOT NULL,
    summary text DEFAULT ''::text NOT NULL,
    turns integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: managers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.managers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    email text NOT NULL,
    password_hash text NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    session_version integer DEFAULT 0 NOT NULL,
    on_lunch boolean DEFAULT false NOT NULL,
    username text,
    temp_password_enc text,
    temp_password_set_at timestamp with time zone,
    role text DEFAULT 'manager'::text NOT NULL,
    city text,
    twofa_method text DEFAULT 'off'::text NOT NULL,
    twofa_totp_secret_enc text,
    twofa_telegram_token_enc text,
    twofa_telegram_chat_ids jsonb DEFAULT '[]'::jsonb NOT NULL,
    twofa_backup_codes jsonb DEFAULT '[]'::jsonb NOT NULL,
    twofa_enabled_at timestamp with time zone,
    lunch_started_at timestamp with time zone,
    head_can_edit boolean DEFAULT false NOT NULL,
    traffic_source_id uuid,
    telegram_contact text,
    team_id uuid,
    avatar_url text,
    CONSTRAINT managers_city_role_check CHECK ((((role = 'curator'::text) AND (city IS NOT NULL) AND (length(TRIM(BOTH FROM city)) > 0)) OR ((role = ANY (ARRAY['manager'::text, 'head'::text, 'buyer'::text])) AND (city IS NULL)))),
    CONSTRAINT managers_role_check CHECK ((role = ANY (ARRAY['manager'::text, 'curator'::text, 'head'::text, 'buyer'::text]))),
    CONSTRAINT managers_status_check CHECK ((status = ANY (ARRAY['active'::text, 'blocked'::text])))
);


--
-- Name: media_blobs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.media_blobs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    bytes bytea,
    mime text,
    name text,
    byte_size integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    file_path text
);


--
-- Name: message_edits; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.message_edits (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    message_id uuid NOT NULL,
    version integer NOT NULL,
    body text DEFAULT ''::text NOT NULL,
    media_type text,
    media_mime text,
    media_name text,
    media_blob_id uuid,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    conversation_id uuid NOT NULL,
    direction text NOT NULL,
    body text NOT NULL,
    author text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    provider_message_id text,
    media_type text,
    media_mime text,
    media_name text,
    media_ref jsonb,
    reply_to_message_id uuid,
    reactions jsonb,
    deleted_at timestamp with time zone,
    status text,
    is_autopilot boolean DEFAULT false NOT NULL,
    deleted_origin text,
    error_reason text,
    media_blob_id uuid,
    edited_at timestamp with time zone,
    edit_count integer DEFAULT 0 NOT NULL,
    media_understanding text,
    read_at timestamp with time zone,
    client_message_id uuid,
    CONSTRAINT chk_messages_deleted_origin CHECK (((deleted_origin IS NULL) OR (deleted_origin = ANY (ARRAY['self'::text, 'remote'::text])))),
    CONSTRAINT chk_messages_media_type CHECK (((media_type IS NULL) OR (media_type = ANY (ARRAY['image'::text, 'video'::text, 'video_note'::text, 'audio'::text, 'voice'::text, 'sticker'::text, 'document'::text])))),
    CONSTRAINT messages_direction_check CHECK ((direction = ANY (ARRAY['in'::text, 'out'::text]))),
    CONSTRAINT messages_status_check CHECK (((status IS NULL) OR (status = ANY (ARRAY['sent'::text, 'delivered'::text, 'read'::text, 'failed'::text]))))
);


--
-- Name: messenger_clicks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.messenger_clicks (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    channel_id uuid,
    messenger text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT messenger_clicks_messenger_check CHECK ((messenger = ANY (ARRAY['telegram'::text, 'whatsapp'::text])))
);


--
-- Name: migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.migrations (
    id integer NOT NULL,
    name text NOT NULL,
    executed_at timestamp with time zone DEFAULT now()
);


--
-- Name: migrations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.migrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: migrations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.migrations_id_seq OWNED BY public.migrations.id;


--
-- Name: offhours_counters; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.offhours_counters (
    name text NOT NULL,
    n bigint DEFAULT 0 NOT NULL
);


--
-- Name: outreach_accounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.outreach_accounts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    label text DEFAULT ''::text NOT NULL,
    phone text,
    api_key_id uuid,
    channel_id uuid,
    session_enc text,
    proxy_enc text,
    device_model text,
    system_version text,
    app_version text,
    status text DEFAULT 'new'::text NOT NULL,
    spamblock_status text DEFAULT 'unknown'::text NOT NULL,
    spamblock_checked_at timestamp with time zone,
    spamblock_until timestamp with time zone,
    warmup_stage text DEFAULT 'cold'::text NOT NULL,
    warmup_day integer DEFAULT 0 NOT NULL,
    warmup_started_at timestamp with time zone,
    daily_sent integer DEFAULT 0 NOT NULL,
    daily_joins integer DEFAULT 0 NOT NULL,
    hourly_sent integer DEFAULT 0 NOT NULL,
    counters_reset_at timestamp with time zone,
    assigned_manager_id uuid,
    not_before timestamp with time zone,
    last_action_at timestamp with time zone,
    last_error text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT outreach_accounts_spamblock_check CHECK ((spamblock_status = ANY (ARRAY['unknown'::text, 'clean'::text, 'limited'::text, 'blocked'::text]))),
    CONSTRAINT outreach_accounts_status_check CHECK ((status = ANY (ARRAY['new'::text, 'connecting'::text, 'code_pending'::text, 'password_pending'::text, 'online'::text, 'offline'::text, 'error'::text, 'banned'::text, 'quarantined'::text, 'logged_out'::text]))),
    CONSTRAINT outreach_accounts_warmup_check CHECK ((warmup_stage = ANY (ARRAY['cold'::text, 'warming'::text, 'ready'::text])))
);


--
-- Name: outreach_api_keys; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.outreach_api_keys (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    label text DEFAULT ''::text NOT NULL,
    api_id integer NOT NULL,
    api_hash_enc text NOT NULL,
    max_accounts integer DEFAULT 20 NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT outreach_api_keys_max_accounts_check CHECK ((max_accounts > 0)),
    CONSTRAINT outreach_api_keys_status_check CHECK ((status = ANY (ARRAY['active'::text, 'disabled'::text])))
);


--
-- Name: outreach_leads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.outreach_leads (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    source text DEFAULT 'telegram_bot'::text NOT NULL,
    tg_user_id text,
    username text,
    phone text,
    display_name text,
    raw_text text,
    forwarded_from text,
    status text DEFAULT 'pending'::text NOT NULL,
    assigned_manager_id uuid,
    account_id uuid,
    contacted_at timestamp with time zone,
    replied_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT outreach_leads_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'assigned'::text, 'contacted'::text, 'replied'::text, 'won'::text, 'lost'::text])))
);


--
-- Name: outreach_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.outreach_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    lead_id uuid NOT NULL,
    account_id uuid,
    direction text NOT NULL,
    body text DEFAULT ''::text NOT NULL,
    provider_msg_id text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT outreach_messages_direction_check CHECK ((direction = ANY (ARRAY['out'::text, 'in'::text])))
);


--
-- Name: proxies; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.proxies (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    manager_id uuid,
    label text NOT NULL,
    kind text DEFAULT 'socks5'::text NOT NULL,
    host text NOT NULL,
    port integer NOT NULL,
    username_enc text,
    password_enc text,
    secret_enc text,
    status text DEFAULT 'unknown'::text NOT NULL,
    last_error text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by_role text DEFAULT 'admin'::text NOT NULL,
    created_by_manager_id uuid,
    latency_ms integer,
    last_checked_at timestamp with time zone,
    CONSTRAINT proxies_created_by_role_chk CHECK ((created_by_role = ANY (ARRAY['admin'::text, 'manager'::text])))
);


--
-- Name: push_subscriptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.push_subscriptions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    manager_id uuid NOT NULL,
    endpoint text NOT NULL,
    p256dh text NOT NULL,
    auth text NOT NULL,
    user_agent text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_used_at timestamp with time zone
);


--
-- Name: quick_replies; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.quick_replies (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    manager_id uuid NOT NULL,
    title text DEFAULT ''::text NOT NULL,
    body text NOT NULL,
    sort_order integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: regions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.regions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    name_norm text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    aliases text[] DEFAULT '{}'::text[] NOT NULL
);


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_migrations (
    filename text NOT NULL,
    checksum text NOT NULL,
    applied_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: site_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.site_settings (
    id smallint DEFAULT 1 NOT NULL,
    data jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: source_channels; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.source_channels (
    resource_id uuid NOT NULL,
    channel_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: source_deposits; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.source_deposits (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    source_id uuid NOT NULL,
    buyer_id uuid,
    created_by uuid,
    created_by_kind text DEFAULT 'admin'::text NOT NULL,
    amount numeric(14,2) DEFAULT 0 NOT NULL,
    orig_amount numeric(14,2) DEFAULT 0 NOT NULL,
    orig_currency text DEFAULT 'RUB'::text NOT NULL,
    fx_rate numeric(18,8) DEFAULT 1 NOT NULL,
    purpose text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    buyer_note text DEFAULT ''::text NOT NULL,
    decided_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT source_deposits_kind_check CHECK ((created_by_kind = ANY (ARRAY['admin'::text, 'head'::text]))),
    CONSTRAINT source_deposits_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'confirmed'::text, 'rejected'::text])))
);


--
-- Name: source_group_channels; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.source_group_channels (
    group_id uuid NOT NULL,
    channel_id uuid NOT NULL
);


--
-- Name: source_groups; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.source_groups (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: source_spend_daily; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.source_spend_daily (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    source_id uuid NOT NULL,
    buyer_id uuid,
    spend_date date DEFAULT CURRENT_DATE NOT NULL,
    spend numeric(14,2) DEFAULT 0 NOT NULL,
    impressions bigint DEFAULT 0 NOT NULL,
    clicks bigint DEFAULT 0 NOT NULL,
    leads bigint DEFAULT 0 NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: support_tickets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.support_tickets (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    kind text NOT NULL,
    author_sub text NOT NULL,
    author_name text NOT NULL,
    author_email text NOT NULL,
    author_role text NOT NULL,
    description text NOT NULL,
    attachments jsonb DEFAULT '[]'::jsonb NOT NULL,
    delivery text DEFAULT 'not_configured'::text NOT NULL,
    CONSTRAINT support_tickets_kind_check CHECK ((kind = ANY (ARRAY['problem'::text, 'suggestion'::text])))
);


--
-- Name: teams; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.teams (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    head_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: telegram_backfill_watermarks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.telegram_backfill_watermarks (
    channel_id uuid NOT NULL,
    contact_handle text NOT NULL,
    newest_synced_id bigint DEFAULT 0 NOT NULL,
    oldest_synced_id bigint DEFAULT 0 NOT NULL,
    complete boolean DEFAULT false NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: TABLE telegram_backfill_watermarks; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.telegram_backfill_watermarks IS 'Per-chat history sync progress: reconnects fetch only the offline gap instead of re-paging the entire chat history.';


--
-- Name: telegram_peers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.telegram_peers (
    channel_id uuid NOT NULL,
    handle text NOT NULL,
    kind text NOT NULL,
    peer_id text NOT NULL,
    access_hash text,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT telegram_peers_kind_check CHECK ((kind = ANY (ARRAY['user'::text, 'channel'::text, 'chat'::text])))
);


--
-- Name: telemost_meetings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.telemost_meetings (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    manager_id uuid NOT NULL,
    conversation_id uuid,
    conference_id text DEFAULT ''::text NOT NULL,
    join_url text NOT NULL,
    delivered boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: traffic_sources; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.traffic_sources (
    id uuid NOT NULL,
    name text NOT NULL,
    buyer_id uuid,
    day_start smallint DEFAULT 540 NOT NULL,
    day_end smallint DEFAULT 1080 NOT NULL,
    notes text,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    platform_key text DEFAULT 'custom'::text NOT NULL,
    currency text DEFAULT 'RUB'::text NOT NULL,
    external_account text DEFAULT ''::text NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    setup_completed boolean DEFAULT false NOT NULL,
    CONSTRAINT traffic_sources_day_end_check CHECK (((day_end > 0) AND (day_end <= 1440))),
    CONSTRAINT traffic_sources_day_start_check CHECK (((day_start >= 0) AND (day_start < 1440))),
    CONSTRAINT traffic_sources_window_check CHECK ((day_start < day_end))
);


--
-- Name: trusted_devices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.trusted_devices (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    manager_id uuid NOT NULL,
    token_hash text NOT NULL,
    session_version integer DEFAULT 0 NOT NULL,
    user_agent text,
    ip text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_used_at timestamp with time zone,
    expires_at timestamp with time zone NOT NULL
);


--
-- Name: twofa_challenges; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.twofa_challenges (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    manager_id uuid NOT NULL,
    method text NOT NULL,
    code_hash text,
    attempts integer DEFAULT 0 NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: vacancies; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.vacancies (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    name_norm text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: visitor_push_subscriptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.visitor_push_subscriptions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    channel_id uuid NOT NULL,
    contact_handle text NOT NULL,
    endpoint text NOT NULL,
    p256dh text NOT NULL,
    auth text NOT NULL,
    user_agent text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_used_at timestamp with time zone
);


--
-- Name: webhook_dead_letter; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.webhook_dead_letter (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    channel_type text NOT NULL,
    channel_id uuid NOT NULL,
    contact_handle text NOT NULL,
    provider_message_id text,
    payload jsonb NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    attempts integer DEFAULT 0 NOT NULL,
    max_attempts integer DEFAULT 12 NOT NULL,
    last_error text,
    next_retry_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    resolved_at timestamp with time zone,
    CONSTRAINT webhook_dead_letter_channel_type_check CHECK ((channel_type = ANY (ARRAY['vk'::text, 'max'::text]))),
    CONSTRAINT webhook_dead_letter_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'resolved'::text, 'failed'::text])))
);


--
-- Name: worker_heartbeat; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.worker_heartbeat (
    id boolean DEFAULT true NOT NULL,
    beaten_at timestamp with time zone DEFAULT now() NOT NULL,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    pid integer,
    hostname text,
    CONSTRAINT worker_heartbeat_id_check CHECK (id)
);


--
-- Name: admin_audit_log id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admin_audit_log ALTER COLUMN id SET DEFAULT nextval('public.admin_audit_log_id_seq'::regclass);


--
-- Name: ai_generation_metrics id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_generation_metrics ALTER COLUMN id SET DEFAULT nextval('public.ai_generation_metrics_id_seq'::regclass);


--
-- Name: ai_logs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_logs ALTER COLUMN id SET DEFAULT nextval('public.ai_logs_id_seq'::regclass);


--
-- Name: audit_log id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audit_log ALTER COLUMN id SET DEFAULT nextval('public.audit_log_id_seq'::regclass);


--
-- Name: cron_runs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cron_runs ALTER COLUMN id SET DEFAULT nextval('public.cron_runs_id_seq'::regclass);


--
-- Name: hosting_deploy_logs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hosting_deploy_logs ALTER COLUMN id SET DEFAULT nextval('public.hosting_deploy_logs_id_seq'::regclass);


--
-- Name: migrations id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.migrations ALTER COLUMN id SET DEFAULT nextval('public.migrations_id_seq'::regclass);


--
-- Name: admin_audit_log admin_audit_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admin_audit_log
    ADD CONSTRAINT admin_audit_log_pkey PRIMARY KEY (id);


--
-- Name: ai_assist_lessons ai_assist_lessons_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_assist_lessons
    ADD CONSTRAINT ai_assist_lessons_pkey PRIMARY KEY (id);


--
-- Name: ai_assist_settings ai_assist_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_assist_settings
    ADD CONSTRAINT ai_assist_settings_pkey PRIMARY KEY (id);


--
-- Name: ai_check_cases ai_check_cases_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_check_cases
    ADD CONSTRAINT ai_check_cases_pkey PRIMARY KEY (id);


--
-- Name: ai_copilot_notes ai_copilot_notes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_copilot_notes
    ADD CONSTRAINT ai_copilot_notes_pkey PRIMARY KEY (id);


--
-- Name: ai_directives ai_directives_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_directives
    ADD CONSTRAINT ai_directives_pkey PRIMARY KEY (id);


--
-- Name: ai_experiment_assignments ai_experiment_assignments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_experiment_assignments
    ADD CONSTRAINT ai_experiment_assignments_pkey PRIMARY KEY (experiment_id, conversation_id);


--
-- Name: ai_experiments ai_experiments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_experiments
    ADD CONSTRAINT ai_experiments_pkey PRIMARY KEY (id);


--
-- Name: ai_followup_settings ai_followup_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_followup_settings
    ADD CONSTRAINT ai_followup_settings_pkey PRIMARY KEY (id);


--
-- Name: ai_followup_touches ai_followup_touches_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_followup_touches
    ADD CONSTRAINT ai_followup_touches_pkey PRIMARY KEY (id);


--
-- Name: ai_generation_metrics ai_generation_metrics_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_generation_metrics
    ADD CONSTRAINT ai_generation_metrics_pkey PRIMARY KEY (id);


--
-- Name: ai_knowledge ai_knowledge_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_knowledge
    ADD CONSTRAINT ai_knowledge_pkey PRIMARY KEY (id);


--
-- Name: ai_logs ai_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_logs
    ADD CONSTRAINT ai_logs_pkey PRIMARY KEY (id);


--
-- Name: ai_manual_corrections ai_manual_corrections_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_manual_corrections
    ADD CONSTRAINT ai_manual_corrections_pkey PRIMARY KEY (id);


--
-- Name: app_settings app_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_settings
    ADD CONSTRAINT app_settings_pkey PRIMARY KEY (key);


--
-- Name: audit_log audit_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT audit_log_pkey PRIMARY KEY (id);


--
-- Name: autopilot_fires autopilot_fires_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.autopilot_fires
    ADD CONSTRAINT autopilot_fires_pkey PRIMARY KEY (id);


--
-- Name: autopilot_fires autopilot_fires_rule_id_conversation_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.autopilot_fires
    ADD CONSTRAINT autopilot_fires_rule_id_conversation_id_key UNIQUE (rule_id, conversation_id);


--
-- Name: autopilot_rules autopilot_rules_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.autopilot_rules
    ADD CONSTRAINT autopilot_rules_pkey PRIMARY KEY (id);


--
-- Name: autopilot_settings autopilot_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.autopilot_settings
    ADD CONSTRAINT autopilot_settings_pkey PRIMARY KEY (manager_id);


--
-- Name: broadcast_campaigns broadcast_campaigns_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.broadcast_campaigns
    ADD CONSTRAINT broadcast_campaigns_pkey PRIMARY KEY (id);


--
-- Name: broadcast_targets broadcast_targets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.broadcast_targets
    ADD CONSTRAINT broadcast_targets_pkey PRIMARY KEY (id);


--
-- Name: channel_jobs channel_jobs_action_check; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.channel_jobs
    ADD CONSTRAINT channel_jobs_action_check CHECK ((action = ANY (ARRAY['start'::text, 'start_qr'::text, 'stop'::text, 'restart'::text, 'request_qr'::text, 'logout'::text, 'pause'::text, 'resume'::text, 'send_code'::text, 'send_password'::text, 'send_message'::text, 'forward_message'::text, 'send_sticker'::text, 'send_voice'::text, 'send_file'::text, 'mark_read'::text, 'set_typing'::text, 'react_message'::text, 'delete_message'::text, 'edit_message'::text, 'kick_foreign_sessions'::text]))) NOT VALID;


--
-- Name: channel_jobs channel_jobs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.channel_jobs
    ADD CONSTRAINT channel_jobs_pkey PRIMARY KEY (id);


--
-- Name: channel_jobs channel_jobs_status_check; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.channel_jobs
    ADD CONSTRAINT channel_jobs_status_check CHECK ((status = ANY (ARRAY['queued'::text, 'running'::text, 'done'::text, 'error'::text]))) NOT VALID;


--
-- Name: channel_secrets channel_secrets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.channel_secrets
    ADD CONSTRAINT channel_secrets_pkey PRIMARY KEY (channel_id);


--
-- Name: channels channels_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.channels
    ADD CONSTRAINT channels_pkey PRIMARY KEY (id);


--
-- Name: channels channels_session_status_check; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.channels
    ADD CONSTRAINT channels_session_status_check CHECK ((session_status = ANY (ARRAY['idle'::text, 'starting'::text, 'qr_pending'::text, 'code_pending'::text, 'password_pending'::text, 'online'::text, 'offline'::text, 'error'::text, 'logged_out'::text]))) NOT VALID;


--
-- Name: cities cities_name_norm_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cities
    ADD CONSTRAINT cities_name_norm_key UNIQUE (name_norm);


--
-- Name: cities cities_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cities
    ADD CONSTRAINT cities_pkey PRIMARY KEY (id);


--
-- Name: console_schedules console_schedules_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.console_schedules
    ADD CONSTRAINT console_schedules_pkey PRIMARY KEY (id);


--
-- Name: console_session_archive console_session_archive_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.console_session_archive
    ADD CONSTRAINT console_session_archive_pkey PRIMARY KEY (id);


--
-- Name: console_sessions console_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.console_sessions
    ADD CONSTRAINT console_sessions_pkey PRIMARY KEY (user_id);


--
-- Name: contact_avatars contact_avatars_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.contact_avatars
    ADD CONSTRAINT contact_avatars_pkey PRIMARY KEY (channel_id, contact_handle);


--
-- Name: conversation_ai_memory conversation_ai_memory_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversation_ai_memory
    ADD CONSTRAINT conversation_ai_memory_pkey PRIMARY KEY (conversation_id);


--
-- Name: conversation_transfers conversation_transfers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversation_transfers
    ADD CONSTRAINT conversation_transfers_pkey PRIMARY KEY (id);


--
-- Name: conversations conversations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversations
    ADD CONSTRAINT conversations_pkey PRIMARY KEY (id);


--
-- Name: conversations conversations_unread_nonnegative; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.conversations
    ADD CONSTRAINT conversations_unread_nonnegative CHECK ((unread >= 0)) NOT VALID;


--
-- Name: cron_runs cron_runs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cron_runs
    ADD CONSTRAINT cron_runs_pkey PRIMARY KEY (id);


--
-- Name: curator_cities curator_cities_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.curator_cities
    ADD CONSTRAINT curator_cities_pkey PRIMARY KEY (curator_id, city_norm);


--
-- Name: deploy_jobs deploy_jobs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deploy_jobs
    ADD CONSTRAINT deploy_jobs_pkey PRIMARY KEY (id);


--
-- Name: device_push_tokens device_push_tokens_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.device_push_tokens
    ADD CONSTRAINT device_push_tokens_pkey PRIMARY KEY (id);


--
-- Name: device_push_tokens device_push_tokens_token_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.device_push_tokens
    ADD CONSTRAINT device_push_tokens_token_key UNIQUE (token);


--
-- Name: finance_ad_accounts finance_ad_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_ad_accounts
    ADD CONSTRAINT finance_ad_accounts_pkey PRIMARY KEY (id);


--
-- Name: finance_ad_overrides finance_ad_overrides_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_ad_overrides
    ADD CONSTRAINT finance_ad_overrides_pkey PRIMARY KEY (account_id, metric);


--
-- Name: finance_ad_stats finance_ad_stats_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_ad_stats
    ADD CONSTRAINT finance_ad_stats_pkey PRIMARY KEY (id);


--
-- Name: finance_ad_sync_stats finance_ad_sync_stats_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_ad_sync_stats
    ADD CONSTRAINT finance_ad_sync_stats_pkey PRIMARY KEY (account_id);


--
-- Name: finance_ad_topups finance_ad_topups_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_ad_topups
    ADD CONSTRAINT finance_ad_topups_pkey PRIMARY KEY (id);


--
-- Name: finance_entries finance_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_entries
    ADD CONSTRAINT finance_entries_pkey PRIMARY KEY (id);


--
-- Name: finance_entry_tasks finance_entry_tasks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_entry_tasks
    ADD CONSTRAINT finance_entry_tasks_pkey PRIMARY KEY (id);


--
-- Name: finance_resources finance_resources_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_resources
    ADD CONSTRAINT finance_resources_pkey PRIMARY KEY (id);


--
-- Name: finance_sections finance_sections_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_sections
    ADD CONSTRAINT finance_sections_pkey PRIMARY KEY (id);


--
-- Name: finance_vault_items finance_vault_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_vault_items
    ADD CONSTRAINT finance_vault_items_pkey PRIMARY KEY (id);


--
-- Name: god_push_subscriptions god_push_subscriptions_endpoint_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.god_push_subscriptions
    ADD CONSTRAINT god_push_subscriptions_endpoint_key UNIQUE (endpoint);


--
-- Name: god_push_subscriptions god_push_subscriptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.god_push_subscriptions
    ADD CONSTRAINT god_push_subscriptions_pkey PRIMARY KEY (id);


--
-- Name: god_settings god_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.god_settings
    ADD CONSTRAINT god_settings_pkey PRIMARY KEY (key);


--
-- Name: god_sites god_sites_api_key_hash_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.god_sites
    ADD CONSTRAINT god_sites_api_key_hash_key UNIQUE (api_key_hash);


--
-- Name: god_sites god_sites_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.god_sites
    ADD CONSTRAINT god_sites_pkey PRIMARY KEY (id);


--
-- Name: god_sites god_sites_slug_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.god_sites
    ADD CONSTRAINT god_sites_slug_key UNIQUE (slug);


--
-- Name: hosting_apps hosting_apps_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hosting_apps
    ADD CONSTRAINT hosting_apps_pkey PRIMARY KEY (id);


--
-- Name: hosting_deploy_logs hosting_deploy_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hosting_deploy_logs
    ADD CONSTRAINT hosting_deploy_logs_pkey PRIMARY KEY (id);


--
-- Name: hosting_deployments hosting_deployments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hosting_deployments
    ADD CONSTRAINT hosting_deployments_pkey PRIMARY KEY (id);


--
-- Name: hosting_servers hosting_servers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hosting_servers
    ADD CONSTRAINT hosting_servers_pkey PRIMARY KEY (id);


--
-- Name: lead_card_attachments lead_card_attachments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_card_attachments
    ADD CONSTRAINT lead_card_attachments_pkey PRIMARY KEY (id);


--
-- Name: lead_card_comment_revisions lead_card_comment_revisions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_card_comment_revisions
    ADD CONSTRAINT lead_card_comment_revisions_pkey PRIMARY KEY (id);


--
-- Name: lead_card_comments lead_card_comments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_card_comments
    ADD CONSTRAINT lead_card_comments_pkey PRIMARY KEY (id);


--
-- Name: lead_cards lead_cards_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_cards
    ADD CONSTRAINT lead_cards_pkey PRIMARY KEY (id);


--
-- Name: lead_notifications lead_notifications_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_notifications
    ADD CONSTRAINT lead_notifications_pkey PRIMARY KEY (id);


--
-- Name: lead_sla_settings lead_sla_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_sla_settings
    ADD CONSTRAINT lead_sla_settings_pkey PRIMARY KEY (id);


--
-- Name: lead_status_history lead_status_history_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_status_history
    ADD CONSTRAINT lead_status_history_pkey PRIMARY KEY (id);


--
-- Name: lead_transfers lead_transfers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_transfers
    ADD CONSTRAINT lead_transfers_pkey PRIMARY KEY (id);


--
-- Name: livechat_pending_leads livechat_pending_leads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.livechat_pending_leads
    ADD CONSTRAINT livechat_pending_leads_pkey PRIMARY KEY (id);


--
-- Name: livechat_visitor_seq livechat_visitor_seq_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.livechat_visitor_seq
    ADD CONSTRAINT livechat_visitor_seq_pkey PRIMARY KEY (channel_id);


--
-- Name: login_bans login_bans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_bans
    ADD CONSTRAINT login_bans_pkey PRIMARY KEY (key);


--
-- Name: login_devices login_devices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_devices
    ADD CONSTRAINT login_devices_pkey PRIMARY KEY (manager_id, device_key, ip);


--
-- Name: maintenance_settings maintenance_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.maintenance_settings
    ADD CONSTRAINT maintenance_settings_pkey PRIMARY KEY (id);


--
-- Name: manager_scorecards manager_scorecards_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.manager_scorecards
    ADD CONSTRAINT manager_scorecards_pkey PRIMARY KEY (conversation_id);


--
-- Name: managers managers_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.managers
    ADD CONSTRAINT managers_email_key UNIQUE (email);


--
-- Name: managers managers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.managers
    ADD CONSTRAINT managers_pkey PRIMARY KEY (id);


--
-- Name: media_blobs media_blobs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.media_blobs
    ADD CONSTRAINT media_blobs_pkey PRIMARY KEY (id);


--
-- Name: message_edits message_edits_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.message_edits
    ADD CONSTRAINT message_edits_pkey PRIMARY KEY (id);


--
-- Name: messages messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_pkey PRIMARY KEY (id);


--
-- Name: messenger_clicks messenger_clicks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messenger_clicks
    ADD CONSTRAINT messenger_clicks_pkey PRIMARY KEY (id);


--
-- Name: migrations migrations_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.migrations
    ADD CONSTRAINT migrations_name_key UNIQUE (name);


--
-- Name: migrations migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.migrations
    ADD CONSTRAINT migrations_pkey PRIMARY KEY (id);


--
-- Name: offhours_counters offhours_counters_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.offhours_counters
    ADD CONSTRAINT offhours_counters_pkey PRIMARY KEY (name);


--
-- Name: outreach_accounts outreach_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outreach_accounts
    ADD CONSTRAINT outreach_accounts_pkey PRIMARY KEY (id);


--
-- Name: outreach_api_keys outreach_api_keys_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outreach_api_keys
    ADD CONSTRAINT outreach_api_keys_pkey PRIMARY KEY (id);


--
-- Name: outreach_leads outreach_leads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outreach_leads
    ADD CONSTRAINT outreach_leads_pkey PRIMARY KEY (id);


--
-- Name: outreach_messages outreach_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outreach_messages
    ADD CONSTRAINT outreach_messages_pkey PRIMARY KEY (id);


--
-- Name: proxies proxies_kind_check; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.proxies
    ADD CONSTRAINT proxies_kind_check CHECK ((kind = ANY (ARRAY['socks5'::text, 'http'::text, 'mtproto'::text]))) NOT VALID;


--
-- Name: proxies proxies_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proxies
    ADD CONSTRAINT proxies_pkey PRIMARY KEY (id);


--
-- Name: proxies proxies_port_range; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.proxies
    ADD CONSTRAINT proxies_port_range CHECK (((port >= 1) AND (port <= 65535))) NOT VALID;


--
-- Name: proxies proxies_status_check; Type: CHECK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE public.proxies
    ADD CONSTRAINT proxies_status_check CHECK ((status = ANY (ARRAY['unknown'::text, 'ok'::text, 'error'::text]))) NOT VALID;


--
-- Name: push_subscriptions push_subscriptions_endpoint_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.push_subscriptions
    ADD CONSTRAINT push_subscriptions_endpoint_key UNIQUE (endpoint);


--
-- Name: push_subscriptions push_subscriptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.push_subscriptions
    ADD CONSTRAINT push_subscriptions_pkey PRIMARY KEY (id);


--
-- Name: quick_replies quick_replies_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quick_replies
    ADD CONSTRAINT quick_replies_pkey PRIMARY KEY (id);


--
-- Name: regions regions_name_norm_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.regions
    ADD CONSTRAINT regions_name_norm_key UNIQUE (name_norm);


--
-- Name: regions regions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.regions
    ADD CONSTRAINT regions_pkey PRIMARY KEY (id);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (filename);


--
-- Name: site_settings site_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.site_settings
    ADD CONSTRAINT site_settings_pkey PRIMARY KEY (id);


--
-- Name: source_channels source_channels_channel_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_channels
    ADD CONSTRAINT source_channels_channel_id_key UNIQUE (channel_id);


--
-- Name: source_channels source_channels_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_channels
    ADD CONSTRAINT source_channels_pkey PRIMARY KEY (resource_id, channel_id);


--
-- Name: source_deposits source_deposits_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_deposits
    ADD CONSTRAINT source_deposits_pkey PRIMARY KEY (id);


--
-- Name: source_group_channels source_group_channels_channel_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_group_channels
    ADD CONSTRAINT source_group_channels_channel_id_key UNIQUE (channel_id);


--
-- Name: source_group_channels source_group_channels_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_group_channels
    ADD CONSTRAINT source_group_channels_pkey PRIMARY KEY (group_id, channel_id);


--
-- Name: source_groups source_groups_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_groups
    ADD CONSTRAINT source_groups_pkey PRIMARY KEY (id);


--
-- Name: source_spend_daily source_spend_daily_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_spend_daily
    ADD CONSTRAINT source_spend_daily_pkey PRIMARY KEY (id);


--
-- Name: source_spend_daily source_spend_daily_uniq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_spend_daily
    ADD CONSTRAINT source_spend_daily_uniq UNIQUE (source_id, spend_date);


--
-- Name: support_tickets support_tickets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.support_tickets
    ADD CONSTRAINT support_tickets_pkey PRIMARY KEY (id);


--
-- Name: teams teams_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.teams
    ADD CONSTRAINT teams_pkey PRIMARY KEY (id);


--
-- Name: telegram_backfill_watermarks telegram_backfill_watermarks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telegram_backfill_watermarks
    ADD CONSTRAINT telegram_backfill_watermarks_pkey PRIMARY KEY (channel_id, contact_handle);


--
-- Name: telegram_peers telegram_peers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telegram_peers
    ADD CONSTRAINT telegram_peers_pkey PRIMARY KEY (channel_id, handle);


--
-- Name: telemost_meetings telemost_meetings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telemost_meetings
    ADD CONSTRAINT telemost_meetings_pkey PRIMARY KEY (id);


--
-- Name: traffic_sources traffic_sources_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traffic_sources
    ADD CONSTRAINT traffic_sources_pkey PRIMARY KEY (id);


--
-- Name: trusted_devices trusted_devices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trusted_devices
    ADD CONSTRAINT trusted_devices_pkey PRIMARY KEY (id);


--
-- Name: trusted_devices trusted_devices_token_hash_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trusted_devices
    ADD CONSTRAINT trusted_devices_token_hash_key UNIQUE (token_hash);


--
-- Name: twofa_challenges twofa_challenges_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.twofa_challenges
    ADD CONSTRAINT twofa_challenges_pkey PRIMARY KEY (id);


--
-- Name: message_edits uq_message_edits_version; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.message_edits
    ADD CONSTRAINT uq_message_edits_version UNIQUE (message_id, version);


--
-- Name: vacancies vacancies_name_norm_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.vacancies
    ADD CONSTRAINT vacancies_name_norm_key UNIQUE (name_norm);


--
-- Name: vacancies vacancies_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.vacancies
    ADD CONSTRAINT vacancies_pkey PRIMARY KEY (id);


--
-- Name: visitor_push_subscriptions visitor_push_subscriptions_endpoint_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.visitor_push_subscriptions
    ADD CONSTRAINT visitor_push_subscriptions_endpoint_key UNIQUE (endpoint);


--
-- Name: visitor_push_subscriptions visitor_push_subscriptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.visitor_push_subscriptions
    ADD CONSTRAINT visitor_push_subscriptions_pkey PRIMARY KEY (id);


--
-- Name: webhook_dead_letter webhook_dead_letter_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.webhook_dead_letter
    ADD CONSTRAINT webhook_dead_letter_pkey PRIMARY KEY (id);


--
-- Name: worker_heartbeat worker_heartbeat_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.worker_heartbeat
    ADD CONSTRAINT worker_heartbeat_pkey PRIMARY KEY (id);


--
-- Name: ai_directives_order_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_directives_order_idx ON public.ai_directives USING btree (enabled, sort_order, created_at);


--
-- Name: ai_experiment_assignments_exp_branch; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_experiment_assignments_exp_branch ON public.ai_experiment_assignments USING btree (experiment_id, branch);


--
-- Name: ai_experiments_one_active; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ai_experiments_one_active ON public.ai_experiments USING btree (status) WHERE (status = 'active'::text);


--
-- Name: ai_followup_touches_conv_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_followup_touches_conv_idx ON public.ai_followup_touches USING btree (conversation_id, sent_at DESC);


--
-- Name: ai_knowledge_embedding_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_knowledge_embedding_idx ON public.ai_knowledge USING hnsw (embedding public.vector_cosine_ops);


--
-- Name: ai_knowledge_enabled_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_knowledge_enabled_idx ON public.ai_knowledge USING btree (enabled) WHERE (enabled = true);


--
-- Name: broadcast_campaigns_batch_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX broadcast_campaigns_batch_idx ON public.broadcast_campaigns USING btree (batch_id) WHERE (batch_id IS NOT NULL);


--
-- Name: broadcast_campaigns_channel_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX broadcast_campaigns_channel_idx ON public.broadcast_campaigns USING btree (channel_id);


--
-- Name: broadcast_campaigns_status_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX broadcast_campaigns_status_idx ON public.broadcast_campaigns USING btree (status, not_before);


--
-- Name: broadcast_targets_campaign_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX broadcast_targets_campaign_idx ON public.broadcast_targets USING btree (campaign_id);


--
-- Name: broadcast_targets_queue_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX broadcast_targets_queue_idx ON public.broadcast_targets USING btree (campaign_id, status, not_before, created_at);


--
-- Name: channel_jobs_manager_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX channel_jobs_manager_id_idx ON public.channel_jobs USING btree (manager_id);


--
-- Name: contact_avatars_fetched_at_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX contact_avatars_fetched_at_idx ON public.contact_avatars USING btree (fetched_at);


--
-- Name: conversation_transfers_conv_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX conversation_transfers_conv_idx ON public.conversation_transfers USING btree (conversation_id, created_at DESC);


--
-- Name: conversation_transfers_from_manager_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX conversation_transfers_from_manager_id_idx ON public.conversation_transfers USING btree (from_manager_id) WHERE (from_manager_id IS NOT NULL);


--
-- Name: conversation_transfers_to_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX conversation_transfers_to_idx ON public.conversation_transfers USING btree (to_manager_id, created_at DESC);


--
-- Name: conversation_transfers_to_manager_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX conversation_transfers_to_manager_id_idx ON public.conversation_transfers USING btree (to_manager_id) WHERE (to_manager_id IS NOT NULL);


--
-- Name: conversations_livechat_visitor_uniq; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX conversations_livechat_visitor_uniq ON public.conversations USING btree (channel_id, contact_handle) WHERE (channel_type = 'livechat'::text);


--
-- Name: conversations_muted_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX conversations_muted_idx ON public.conversations USING btree (manager_id) WHERE muted;


--
-- Name: finance_ad_accounts_resource_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX finance_ad_accounts_resource_idx ON public.finance_ad_accounts USING btree (resource_id, created_at);


--
-- Name: finance_ad_stats_account_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX finance_ad_stats_account_idx ON public.finance_ad_stats USING btree (account_id, period_start DESC, created_at DESC);


--
-- Name: finance_ad_topups_account_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX finance_ad_topups_account_idx ON public.finance_ad_topups USING btree (account_id, topup_date DESC, created_at DESC);


--
-- Name: finance_entries_resource_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX finance_entries_resource_idx ON public.finance_entries USING btree (resource_id, entry_date DESC);


--
-- Name: finance_entries_section_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX finance_entries_section_idx ON public.finance_entries USING btree (section_id, entry_date DESC, created_at DESC);


--
-- Name: finance_entry_tasks_entry_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX finance_entry_tasks_entry_idx ON public.finance_entry_tasks USING btree (entry_id, sort_order, created_at);


--
-- Name: finance_sections_resource_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX finance_sections_resource_idx ON public.finance_sections USING btree (resource_id, sort_order, created_at);


--
-- Name: finance_vault_items_category_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX finance_vault_items_category_idx ON public.finance_vault_items USING btree (resource_id, category);


--
-- Name: finance_vault_items_resource_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX finance_vault_items_resource_idx ON public.finance_vault_items USING btree (resource_id, favorite DESC, sort_order, created_at);


--
-- Name: hosting_apps_server_port_uidx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX hosting_apps_server_port_uidx ON public.hosting_apps USING btree (server_id, port) WHERE (port IS NOT NULL);


--
-- Name: hosting_deploy_logs_deployment_seq_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX hosting_deploy_logs_deployment_seq_idx ON public.hosting_deploy_logs USING btree (deployment_id, seq);


--
-- Name: idx_admin_audit_action; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_admin_audit_action ON public.admin_audit_log USING btree (action, id DESC);


--
-- Name: idx_admin_audit_recent; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_admin_audit_recent ON public.admin_audit_log USING btree (id DESC);


--
-- Name: idx_ai_assist_lessons_recent; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ai_assist_lessons_recent ON public.ai_assist_lessons USING btree (created_at DESC);


--
-- Name: idx_ai_gen_metrics_model; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ai_gen_metrics_model ON public.ai_generation_metrics USING btree (model, created_at DESC);


--
-- Name: idx_ai_gen_metrics_recent; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ai_gen_metrics_recent ON public.ai_generation_metrics USING btree (created_at DESC);


--
-- Name: idx_ai_logs_level; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ai_logs_level ON public.ai_logs USING btree (level, id DESC);


--
-- Name: idx_ai_manual_corrections_recent; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ai_manual_corrections_recent ON public.ai_manual_corrections USING btree (created_at DESC);


--
-- Name: idx_audit_log_action; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_audit_log_action ON public.audit_log USING btree (action, created_at DESC);


--
-- Name: idx_audit_log_actor; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_audit_log_actor ON public.audit_log USING btree (actor_role, actor_id, created_at DESC);


--
-- Name: idx_audit_log_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_audit_log_created ON public.audit_log USING btree (created_at DESC);


--
-- Name: idx_audit_log_logins_by_actor; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_audit_log_logins_by_actor ON public.audit_log USING btree (actor_id, created_at DESC) WHERE (action = 'auth.login'::text);


--
-- Name: idx_autopilot_fires_conversation; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_autopilot_fires_conversation ON public.autopilot_fires USING btree (conversation_id);


--
-- Name: idx_autopilot_rules_manager; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_autopilot_rules_manager ON public.autopilot_rules USING btree (manager_id, sort_order, created_at);


--
-- Name: idx_channel_jobs_finished_age; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_channel_jobs_finished_age ON public.channel_jobs USING btree (updated_at) WHERE (status = ANY (ARRAY['done'::text, 'error'::text]));


--
-- Name: idx_channel_jobs_media_message; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_channel_jobs_media_message ON public.channel_jobs USING btree (((payload ->> 'messageId'::text))) WHERE (action = ANY (ARRAY['send_file'::text, 'send_voice'::text]));


--
-- Name: idx_channel_secrets_max_session; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_channel_secrets_max_session ON public.channel_secrets USING btree (channel_id) WHERE (max_session_enc IS NOT NULL);


--
-- Name: idx_channels_livechat_apikey; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_channels_livechat_apikey ON public.channels USING btree (((config ->> 'apiKey'::text))) WHERE (type = 'livechat'::text);


--
-- Name: idx_channels_manager; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_channels_manager ON public.channels USING btree (manager_id);


--
-- Name: idx_check_cases_enabled; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_check_cases_enabled ON public.ai_check_cases USING btree (enabled, created_at DESC);


--
-- Name: idx_cities_name_trgm; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_cities_name_trgm ON public.cities USING gin (name_norm public.gin_trgm_ops);


--
-- Name: idx_cities_region; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_cities_region ON public.cities USING btree (region_id) WHERE (region_id IS NOT NULL);


--
-- Name: idx_console_schedules_due; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_console_schedules_due ON public.console_schedules USING btree (next_run_at) WHERE enabled;


--
-- Name: idx_console_session_archive_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_console_session_archive_user ON public.console_session_archive USING btree (user_id, created_at DESC);


--
-- Name: idx_conversations_ai_autopilot; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_ai_autopilot ON public.conversations USING btree (id) WHERE (ai_autopilot_enabled = true);


--
-- Name: idx_conversations_ai_enrolled; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_ai_enrolled ON public.conversations USING btree (ai_enrolled_at DESC) WHERE (ai_enrolled = true);


--
-- Name: idx_conversations_ai_handoff_pending; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_ai_handoff_pending ON public.conversations USING btree (manager_id, ai_handoff_at DESC) WHERE (ai_handoff_pending = true);


--
-- Name: idx_conversations_ai_paused; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_ai_paused ON public.conversations USING btree (id) WHERE (ai_paused = true);


--
-- Name: idx_conversations_channel_handle; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_channel_handle ON public.conversations USING btree (channel_id, contact_handle);


--
-- Name: idx_conversations_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_created ON public.conversations USING btree (manager_id, created_at DESC);


--
-- Name: idx_conversations_curator; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_curator ON public.conversations USING btree (curator_id) WHERE (curator_id IS NOT NULL);


--
-- Name: idx_conversations_first_message_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_first_message_at ON public.conversations USING btree (first_message_at) WHERE (first_message_at IS NOT NULL);


--
-- Name: idx_conversations_handle_digits; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_handle_digits ON public.conversations USING btree (regexp_replace(contact_handle, '\D'::text, ''::text, 'g'::text)) WHERE (contact_handle IS NOT NULL);


--
-- Name: idx_conversations_manager; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_manager ON public.conversations USING btree (manager_id, last_message_at DESC);


--
-- Name: idx_conversations_mgr_first_message_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_mgr_first_message_at ON public.conversations USING btree (manager_id, first_message_at) WHERE (first_message_at IS NOT NULL);


--
-- Name: idx_conversations_traffic_source; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_traffic_source ON public.conversations USING btree (traffic_source_id) WHERE (traffic_source_id IS NOT NULL);


--
-- Name: idx_conversations_username_norm; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_conversations_username_norm ON public.conversations USING btree (lower(regexp_replace(COALESCE(contact_username, ''::text), '^@'::text, ''::text)));


--
-- Name: idx_copilot_notes_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_copilot_notes_created ON public.ai_copilot_notes USING btree (created_at DESC);


--
-- Name: idx_cron_runs_job_started; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_cron_runs_job_started ON public.cron_runs USING btree (job, started_at DESC);


--
-- Name: idx_cron_runs_started; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_cron_runs_started ON public.cron_runs USING btree (started_at);


--
-- Name: idx_curator_cities_norm; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_curator_cities_norm ON public.curator_cities USING btree (city_norm);


--
-- Name: idx_curator_cities_trgm; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_curator_cities_trgm ON public.curator_cities USING gin (city_norm public.gin_trgm_ops);


--
-- Name: idx_deploy_jobs_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_deploy_jobs_status ON public.deploy_jobs USING btree (status) WHERE (status = 'queued'::text);


--
-- Name: idx_device_push_tokens_manager; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_device_push_tokens_manager ON public.device_push_tokens USING btree (manager_id);


--
-- Name: idx_god_sites_ext_label_seq; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_god_sites_ext_label_seq ON public.god_sites USING btree (ext_label_seq) WHERE (ext_label_seq IS NOT NULL);


--
-- Name: idx_god_sites_slug; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_god_sites_slug ON public.god_sites USING btree (slug);


--
-- Name: idx_hosting_apps_server; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_hosting_apps_server ON public.hosting_apps USING btree (server_id);


--
-- Name: idx_hosting_deploy_logs_seq; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_hosting_deploy_logs_seq ON public.hosting_deploy_logs USING btree (deployment_id, seq);


--
-- Name: idx_hosting_deployments_app; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_hosting_deployments_app ON public.hosting_deployments USING btree (app_id);


--
-- Name: idx_jobs_channel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_jobs_channel ON public.channel_jobs USING btree (channel_id);


--
-- Name: idx_jobs_queued_claim; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_jobs_queued_claim ON public.channel_jobs USING btree (created_at) WHERE (status = 'queued'::text);


--
-- Name: idx_lead_card_attachments_card; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_card_attachments_card ON public.lead_card_attachments USING btree (lead_card_id, created_at DESC);


--
-- Name: idx_lead_card_comment_revisions_comment; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_card_comment_revisions_comment ON public.lead_card_comment_revisions USING btree (comment_id, edited_at DESC);


--
-- Name: idx_lead_card_comments_card; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_card_comments_card ON public.lead_card_comments USING btree (lead_card_id, created_at DESC);


--
-- Name: idx_lead_cards_archived; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_archived ON public.lead_cards USING btree (curator_id, archived_at) WHERE (archived_at IS NOT NULL);


--
-- Name: idx_lead_cards_city_trgm; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_city_trgm ON public.lead_cards USING gin (lower(city) public.gin_trgm_ops);


--
-- Name: idx_lead_cards_conversation; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_lead_cards_conversation ON public.lead_cards USING btree (conversation_id) WHERE (conversation_id IS NOT NULL);


--
-- Name: idx_lead_cards_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_created ON public.lead_cards USING btree (created_at DESC);


--
-- Name: idx_lead_cards_curator; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_curator ON public.lead_cards USING btree (curator_id, transferred_at DESC NULLS LAST) WHERE (curator_id IS NOT NULL);


--
-- Name: idx_lead_cards_curator_transferred; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_curator_transferred ON public.lead_cards USING btree (curator_id, transferred_at DESC) WHERE (transferred_at IS NOT NULL);


--
-- Name: idx_lead_cards_deleted; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_deleted ON public.lead_cards USING btree (deleted_at DESC) WHERE (deleted_at IS NOT NULL);


--
-- Name: idx_lead_cards_fullname_trgm; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_fullname_trgm ON public.lead_cards USING gin (lower(full_name) public.gin_trgm_ops);


--
-- Name: idx_lead_cards_manager; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_manager ON public.lead_cards USING btree (manager_id, updated_at DESC);


--
-- Name: idx_lead_cards_manager_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_manager_created ON public.lead_cards USING btree (manager_id, created_at DESC);


--
-- Name: idx_lead_cards_phone_digits; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_phone_digits ON public.lead_cards USING btree (regexp_replace(phone, '\D'::text, ''::text, 'g'::text)) WHERE (phone IS NOT NULL);


--
-- Name: idx_lead_cards_phone_trgm; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_phone_trgm ON public.lead_cards USING gin (phone public.gin_trgm_ops);


--
-- Name: idx_lead_cards_pool; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_pool ON public.lead_cards USING btree (team_id) WHERE ((curator_id IS NULL) AND (archived_at IS NULL));


--
-- Name: idx_lead_cards_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_status ON public.lead_cards USING btree (curator_id, status_confirmed_date) WHERE (curator_id IS NOT NULL);


--
-- Name: idx_lead_cards_team; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_team ON public.lead_cards USING btree (team_id);


--
-- Name: idx_lead_cards_tg_username_norm; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_tg_username_norm ON public.lead_cards USING btree (lower(regexp_replace(telegram_username, '^@'::text, ''::text))) WHERE (telegram_username IS NOT NULL);


--
-- Name: idx_lead_cards_traffic_source; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_traffic_source ON public.lead_cards USING btree (traffic_source_id) WHERE (traffic_source_id IS NOT NULL);


--
-- Name: idx_lead_cards_transferred; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_transferred ON public.lead_cards USING btree (transferred_at DESC) WHERE (transferred_at IS NOT NULL);


--
-- Name: idx_lead_cards_username_trgm; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_cards_username_trgm ON public.lead_cards USING gin (lower(telegram_username) public.gin_trgm_ops);


--
-- Name: idx_lead_status_history_card; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_status_history_card ON public.lead_status_history USING btree (lead_card_id, created_at DESC);


--
-- Name: idx_lead_status_history_card_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_status_history_card_created ON public.lead_status_history USING btree (lead_card_id, created_at DESC);


--
-- Name: idx_lead_transfers_card; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_transfers_card ON public.lead_transfers USING btree (lead_card_id, created_at DESC);


--
-- Name: idx_lead_transfers_to_curator; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_lead_transfers_to_curator ON public.lead_transfers USING btree (to_curator_id, created_at DESC) WHERE (to_curator_id IS NOT NULL);


--
-- Name: idx_livechat_pending_leads_channel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_livechat_pending_leads_channel ON public.livechat_pending_leads USING btree (channel_id, created_at DESC);


--
-- Name: idx_manager_scorecards_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_manager_scorecards_created ON public.manager_scorecards USING btree (created_at DESC);


--
-- Name: idx_managers_available; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_managers_available ON public.managers USING btree (id) WHERE ((status = 'active'::text) AND (on_lunch = false));


--
-- Name: idx_managers_city; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_managers_city ON public.managers USING btree (lower(city)) WHERE (role = 'curator'::text);


--
-- Name: idx_managers_city_trgm; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_managers_city_trgm ON public.managers USING gin (lower(city) public.gin_trgm_ops);


--
-- Name: idx_managers_email; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_managers_email ON public.managers USING btree (lower(email));


--
-- Name: idx_managers_role; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_managers_role ON public.managers USING btree (role);


--
-- Name: idx_managers_team; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_managers_team ON public.managers USING btree (team_id);


--
-- Name: idx_managers_traffic_source; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_managers_traffic_source ON public.managers USING btree (traffic_source_id) WHERE (traffic_source_id IS NOT NULL);


--
-- Name: idx_managers_username; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_managers_username ON public.managers USING btree (lower(username));


--
-- Name: idx_media_blobs_pending_offload; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_media_blobs_pending_offload ON public.media_blobs USING btree (created_at) WHERE (bytes IS NOT NULL);


--
-- Name: idx_message_edits_message; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_message_edits_message ON public.message_edits USING btree (message_id, version);


--
-- Name: idx_messages_autopilot_recent; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_messages_autopilot_recent ON public.messages USING btree (conversation_id, created_at) WHERE (is_autopilot = true);


--
-- Name: idx_messages_conv_dir_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_messages_conv_dir_created ON public.messages USING btree (conversation_id, direction, created_at);


--
-- Name: idx_messages_conversation; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_messages_conversation ON public.messages USING btree (conversation_id, created_at);


--
-- Name: idx_messages_error_reason; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_messages_error_reason ON public.messages USING btree (error_reason) WHERE (error_reason IS NOT NULL);


--
-- Name: idx_messages_inbound_conv_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_messages_inbound_conv_created ON public.messages USING btree (conversation_id, created_at) WHERE (direction = 'in'::text);


--
-- Name: idx_messages_media_blob; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_messages_media_blob ON public.messages USING btree (media_blob_id) WHERE (media_blob_id IS NOT NULL);


--
-- Name: idx_messages_media_understanding_pending; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_messages_media_understanding_pending ON public.messages USING btree (id) WHERE ((media_type IS NOT NULL) AND (media_understanding IS NULL));


--
-- Name: idx_messages_reply_to; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_messages_reply_to ON public.messages USING btree (reply_to_message_id) WHERE (reply_to_message_id IS NOT NULL);


--
-- Name: idx_messages_unread_inbound; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_messages_unread_inbound ON public.messages USING btree (conversation_id) WHERE ((direction = 'in'::text) AND (read_at IS NULL));


--
-- Name: idx_messenger_clicks_channel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_messenger_clicks_channel ON public.messenger_clicks USING btree (channel_id);


--
-- Name: idx_messenger_clicks_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_messenger_clicks_created ON public.messenger_clicks USING btree (created_at DESC);


--
-- Name: idx_proxies_created_by_manager; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_proxies_created_by_manager ON public.proxies USING btree (created_by_manager_id);


--
-- Name: idx_proxies_manager; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_proxies_manager ON public.proxies USING btree (manager_id);


--
-- Name: idx_proxies_manager_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_proxies_manager_status ON public.proxies USING btree (manager_id, status);


--
-- Name: idx_push_subscriptions_manager; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_push_subscriptions_manager ON public.push_subscriptions USING btree (manager_id);


--
-- Name: idx_quick_replies_manager; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_quick_replies_manager ON public.quick_replies USING btree (manager_id, sort_order, created_at);


--
-- Name: idx_sgc_group; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_sgc_group ON public.source_group_channels USING btree (group_id);


--
-- Name: idx_teams_head; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_teams_head ON public.teams USING btree (head_id);


--
-- Name: idx_traffic_sources_buyer; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_traffic_sources_buyer ON public.traffic_sources USING btree (buyer_id);


--
-- Name: idx_twofa_challenges_expires; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_twofa_challenges_expires ON public.twofa_challenges USING btree (expires_at);


--
-- Name: idx_twofa_challenges_manager; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_twofa_challenges_manager ON public.twofa_challenges USING btree (manager_id, created_at DESC);


--
-- Name: idx_visitor_push_channel_handle; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_visitor_push_channel_handle ON public.visitor_push_subscriptions USING btree (channel_id, contact_handle);


--
-- Name: idx_webhook_dead_letter_channel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_webhook_dead_letter_channel ON public.webhook_dead_letter USING btree (channel_id, status, created_at DESC);


--
-- Name: idx_webhook_dead_letter_due; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_webhook_dead_letter_due ON public.webhook_dead_letter USING btree (next_retry_at) WHERE (status = 'pending'::text);


--
-- Name: lead_notifications_recipient_unseen_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lead_notifications_recipient_unseen_idx ON public.lead_notifications USING btree (recipient_id, created_at DESC) WHERE (seen_at IS NULL);


--
-- Name: login_bans_blocked_until_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX login_bans_blocked_until_idx ON public.login_bans USING btree (blocked_until);


--
-- Name: managers_buyer_team_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX managers_buyer_team_idx ON public.managers USING btree (team_id) WHERE (role = 'buyer'::text);


--
-- Name: message_edits_media_blob_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX message_edits_media_blob_id_idx ON public.message_edits USING btree (media_blob_id) WHERE (media_blob_id IS NOT NULL);


--
-- Name: outreach_accounts_api_key_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX outreach_accounts_api_key_idx ON public.outreach_accounts USING btree (api_key_id);


--
-- Name: outreach_accounts_manager_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX outreach_accounts_manager_idx ON public.outreach_accounts USING btree (assigned_manager_id);


--
-- Name: outreach_accounts_scheduler_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX outreach_accounts_scheduler_idx ON public.outreach_accounts USING btree (status, warmup_stage, not_before);


--
-- Name: outreach_leads_manager_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX outreach_leads_manager_idx ON public.outreach_leads USING btree (assigned_manager_id, status, created_at DESC);


--
-- Name: outreach_leads_tg_user_uniq; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX outreach_leads_tg_user_uniq ON public.outreach_leads USING btree (tg_user_id) WHERE (tg_user_id IS NOT NULL);


--
-- Name: outreach_messages_lead_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX outreach_messages_lead_idx ON public.outreach_messages USING btree (lead_id, created_at);


--
-- Name: outreach_messages_provider_uniq; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX outreach_messages_provider_uniq ON public.outreach_messages USING btree (lead_id, provider_msg_id) WHERE (provider_msg_id IS NOT NULL);


--
-- Name: source_channels_resource_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX source_channels_resource_idx ON public.source_channels USING btree (resource_id);


--
-- Name: source_deposits_buyer_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX source_deposits_buyer_idx ON public.source_deposits USING btree (buyer_id, status, created_at DESC);


--
-- Name: source_deposits_source_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX source_deposits_source_idx ON public.source_deposits USING btree (source_id, created_at DESC);


--
-- Name: source_spend_daily_source_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX source_spend_daily_source_idx ON public.source_spend_daily USING btree (source_id, spend_date DESC);


--
-- Name: support_tickets_author_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX support_tickets_author_idx ON public.support_tickets USING btree (author_sub);


--
-- Name: support_tickets_created_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX support_tickets_created_idx ON public.support_tickets USING btree (created_at DESC);


--
-- Name: telemost_meetings_conversation_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX telemost_meetings_conversation_id_idx ON public.telemost_meetings USING btree (conversation_id) WHERE (conversation_id IS NOT NULL);


--
-- Name: telemost_meetings_manager_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX telemost_meetings_manager_idx ON public.telemost_meetings USING btree (manager_id, created_at DESC);


--
-- Name: trusted_devices_manager_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX trusted_devices_manager_idx ON public.trusted_devices USING btree (manager_id, expires_at DESC);


--
-- Name: uq_channel_jobs_live_send_per_message; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_channel_jobs_live_send_per_message ON public.channel_jobs USING btree (((payload ->> 'messageId'::text))) WHERE ((action = 'send_message'::text) AND (status = ANY (ARRAY['queued'::text, 'running'::text])) AND ((payload ->> 'messageId'::text) IS NOT NULL));


--
-- Name: uq_channels_proxy_type; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_channels_proxy_type ON public.channels USING btree (proxy_id, type) WHERE (proxy_id IS NOT NULL);


--
-- Name: uq_lead_card_attachments_msg; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_lead_card_attachments_msg ON public.lead_card_attachments USING btree (lead_card_id, message_id) WHERE (message_id IS NOT NULL);


--
-- Name: uq_messages_client_message_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_messages_client_message_id ON public.messages USING btree (conversation_id, client_message_id) WHERE (client_message_id IS NOT NULL);


--
-- Name: uq_messages_provider_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_messages_provider_id ON public.messages USING btree (conversation_id, provider_message_id) WHERE (provider_message_id IS NOT NULL);


--
-- Name: uq_webhook_dead_letter_pending; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_webhook_dead_letter_pending ON public.webhook_dead_letter USING btree (channel_id, provider_message_id) WHERE ((status = 'pending'::text) AND (provider_message_id IS NOT NULL));


--
-- Name: messages trg_conversation_first_message_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_conversation_first_message_at AFTER INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION public.set_conversation_first_message_at();


--
-- Name: conversations trg_conversations_stamp_traffic_source; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_conversations_stamp_traffic_source BEFORE INSERT ON public.conversations FOR EACH ROW EXECUTE FUNCTION public.conversations_stamp_traffic_source();


--
-- Name: lead_cards trg_lead_cards_notify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_lead_cards_notify AFTER INSERT OR DELETE OR UPDATE ON public.lead_cards FOR EACH ROW EXECUTE FUNCTION public.notify_lead_card_change();


--
-- Name: channel_jobs trg_notify_channel_jobs; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_notify_channel_jobs AFTER INSERT ON public.channel_jobs FOR EACH ROW EXECUTE FUNCTION public.notify_channel_jobs();


--
-- Name: deploy_jobs trg_notify_deploy_jobs; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_notify_deploy_jobs AFTER INSERT ON public.deploy_jobs FOR EACH ROW EXECUTE FUNCTION public.notify_deploy_jobs();


--
-- Name: channels trg_realtime_channels; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_realtime_channels AFTER UPDATE ON public.channels FOR EACH ROW EXECUTE FUNCTION public.notify_realtime();


--
-- Name: conversations trg_realtime_conversations; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_realtime_conversations AFTER INSERT OR UPDATE ON public.conversations FOR EACH ROW EXECUTE FUNCTION public.notify_realtime();


--
-- Name: messages trg_realtime_messages; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_realtime_messages AFTER INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION public.notify_realtime();


--
-- Name: messages trg_realtime_messages_upd; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_realtime_messages_upd AFTER UPDATE ON public.messages FOR EACH ROW WHEN (((old.reactions IS DISTINCT FROM new.reactions) OR (old.deleted_at IS DISTINCT FROM new.deleted_at) OR (old.deleted_origin IS DISTINCT FROM new.deleted_origin) OR (old.body IS DISTINCT FROM new.body) OR (old.status IS DISTINCT FROM new.status) OR (old.error_reason IS DISTINCT FROM new.error_reason))) EXECUTE FUNCTION public.notify_realtime();


--
-- Name: source_deposits trg_source_deposits_notify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_source_deposits_notify AFTER INSERT OR DELETE OR UPDATE ON public.source_deposits FOR EACH ROW EXECUTE FUNCTION public.notify_source_change();


--
-- Name: source_spend_daily trg_source_spend_daily_notify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_source_spend_daily_notify AFTER INSERT OR DELETE OR UPDATE ON public.source_spend_daily FOR EACH ROW EXECUTE FUNCTION public.notify_source_change();


--
-- Name: channels trg_touch_session_status_changed_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_touch_session_status_changed_at BEFORE UPDATE OF session_status ON public.channels FOR EACH ROW EXECUTE FUNCTION public.touch_session_status_changed_at();


--
-- Name: traffic_sources trg_traffic_sources_notify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_traffic_sources_notify AFTER INSERT OR DELETE OR UPDATE ON public.traffic_sources FOR EACH ROW EXECUTE FUNCTION public.notify_source_change();


--
-- Name: ai_experiment_assignments ai_experiment_assignments_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_experiment_assignments
    ADD CONSTRAINT ai_experiment_assignments_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id) ON DELETE CASCADE;


--
-- Name: ai_experiment_assignments ai_experiment_assignments_experiment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_experiment_assignments
    ADD CONSTRAINT ai_experiment_assignments_experiment_id_fkey FOREIGN KEY (experiment_id) REFERENCES public.ai_experiments(id) ON DELETE CASCADE;


--
-- Name: ai_followup_touches ai_followup_touches_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_followup_touches
    ADD CONSTRAINT ai_followup_touches_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id) ON DELETE CASCADE;


--
-- Name: autopilot_fires autopilot_fires_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.autopilot_fires
    ADD CONSTRAINT autopilot_fires_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id) ON DELETE CASCADE;


--
-- Name: autopilot_fires autopilot_fires_rule_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.autopilot_fires
    ADD CONSTRAINT autopilot_fires_rule_id_fkey FOREIGN KEY (rule_id) REFERENCES public.autopilot_rules(id) ON DELETE CASCADE;


--
-- Name: autopilot_rules autopilot_rules_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.autopilot_rules
    ADD CONSTRAINT autopilot_rules_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: autopilot_settings autopilot_settings_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.autopilot_settings
    ADD CONSTRAINT autopilot_settings_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: broadcast_campaigns broadcast_campaigns_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.broadcast_campaigns
    ADD CONSTRAINT broadcast_campaigns_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- Name: broadcast_targets broadcast_targets_campaign_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.broadcast_targets
    ADD CONSTRAINT broadcast_targets_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.broadcast_campaigns(id) ON DELETE CASCADE;


--
-- Name: channel_jobs channel_jobs_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.channel_jobs
    ADD CONSTRAINT channel_jobs_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- Name: channel_jobs channel_jobs_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.channel_jobs
    ADD CONSTRAINT channel_jobs_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: channel_secrets channel_secrets_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.channel_secrets
    ADD CONSTRAINT channel_secrets_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- Name: channels channels_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.channels
    ADD CONSTRAINT channels_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: channels channels_proxy_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.channels
    ADD CONSTRAINT channels_proxy_fk FOREIGN KEY (proxy_id) REFERENCES public.proxies(id) ON DELETE SET NULL;


--
-- Name: cities cities_region_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cities
    ADD CONSTRAINT cities_region_id_fkey FOREIGN KEY (region_id) REFERENCES public.regions(id) ON DELETE SET NULL;


--
-- Name: contact_avatars contact_avatars_media_blob_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.contact_avatars
    ADD CONSTRAINT contact_avatars_media_blob_id_fkey FOREIGN KEY (media_blob_id) REFERENCES public.media_blobs(id) ON DELETE SET NULL;


--
-- Name: conversation_ai_memory conversation_ai_memory_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversation_ai_memory
    ADD CONSTRAINT conversation_ai_memory_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id) ON DELETE CASCADE;


--
-- Name: conversation_transfers conversation_transfers_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversation_transfers
    ADD CONSTRAINT conversation_transfers_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id) ON DELETE CASCADE;


--
-- Name: conversation_transfers conversation_transfers_from_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversation_transfers
    ADD CONSTRAINT conversation_transfers_from_manager_id_fkey FOREIGN KEY (from_manager_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: conversation_transfers conversation_transfers_to_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversation_transfers
    ADD CONSTRAINT conversation_transfers_to_manager_id_fkey FOREIGN KEY (to_manager_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: conversations conversations_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversations
    ADD CONSTRAINT conversations_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- Name: conversations conversations_curator_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversations
    ADD CONSTRAINT conversations_curator_id_fkey FOREIGN KEY (curator_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: conversations conversations_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversations
    ADD CONSTRAINT conversations_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: conversations conversations_traffic_source_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversations
    ADD CONSTRAINT conversations_traffic_source_id_fkey FOREIGN KEY (traffic_source_id) REFERENCES public.traffic_sources(id) ON DELETE SET NULL;


--
-- Name: curator_cities curator_cities_curator_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.curator_cities
    ADD CONSTRAINT curator_cities_curator_id_fkey FOREIGN KEY (curator_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: deploy_jobs deploy_jobs_app_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deploy_jobs
    ADD CONSTRAINT deploy_jobs_app_id_fkey FOREIGN KEY (app_id) REFERENCES public.hosting_apps(id) ON DELETE CASCADE;


--
-- Name: deploy_jobs deploy_jobs_deployment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deploy_jobs
    ADD CONSTRAINT deploy_jobs_deployment_id_fkey FOREIGN KEY (deployment_id) REFERENCES public.hosting_deployments(id) ON DELETE CASCADE;


--
-- Name: deploy_jobs deploy_jobs_server_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.deploy_jobs
    ADD CONSTRAINT deploy_jobs_server_id_fkey FOREIGN KEY (server_id) REFERENCES public.hosting_servers(id) ON DELETE CASCADE;


--
-- Name: device_push_tokens device_push_tokens_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.device_push_tokens
    ADD CONSTRAINT device_push_tokens_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: finance_ad_accounts finance_ad_accounts_resource_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_ad_accounts
    ADD CONSTRAINT finance_ad_accounts_resource_id_fkey FOREIGN KEY (resource_id) REFERENCES public.finance_resources(id) ON DELETE CASCADE;


--
-- Name: finance_ad_overrides finance_ad_overrides_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_ad_overrides
    ADD CONSTRAINT finance_ad_overrides_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.finance_ad_accounts(id) ON DELETE CASCADE;


--
-- Name: finance_ad_stats finance_ad_stats_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_ad_stats
    ADD CONSTRAINT finance_ad_stats_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.finance_ad_accounts(id) ON DELETE CASCADE;


--
-- Name: finance_ad_sync_stats finance_ad_sync_stats_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_ad_sync_stats
    ADD CONSTRAINT finance_ad_sync_stats_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.finance_ad_accounts(id) ON DELETE CASCADE;


--
-- Name: finance_ad_topups finance_ad_topups_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_ad_topups
    ADD CONSTRAINT finance_ad_topups_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.finance_ad_accounts(id) ON DELETE CASCADE;


--
-- Name: finance_entries finance_entries_resource_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_entries
    ADD CONSTRAINT finance_entries_resource_id_fkey FOREIGN KEY (resource_id) REFERENCES public.finance_resources(id) ON DELETE CASCADE;


--
-- Name: finance_entries finance_entries_section_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_entries
    ADD CONSTRAINT finance_entries_section_id_fkey FOREIGN KEY (section_id) REFERENCES public.finance_sections(id) ON DELETE CASCADE;


--
-- Name: finance_entry_tasks finance_entry_tasks_entry_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_entry_tasks
    ADD CONSTRAINT finance_entry_tasks_entry_id_fkey FOREIGN KEY (entry_id) REFERENCES public.finance_entries(id) ON DELETE CASCADE;


--
-- Name: finance_sections finance_sections_resource_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_sections
    ADD CONSTRAINT finance_sections_resource_id_fkey FOREIGN KEY (resource_id) REFERENCES public.finance_resources(id) ON DELETE CASCADE;


--
-- Name: finance_vault_items finance_vault_items_resource_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.finance_vault_items
    ADD CONSTRAINT finance_vault_items_resource_id_fkey FOREIGN KEY (resource_id) REFERENCES public.finance_resources(id) ON DELETE CASCADE;


--
-- Name: hosting_apps hosting_apps_server_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hosting_apps
    ADD CONSTRAINT hosting_apps_server_id_fkey FOREIGN KEY (server_id) REFERENCES public.hosting_servers(id) ON DELETE CASCADE;


--
-- Name: hosting_deploy_logs hosting_deploy_logs_deployment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hosting_deploy_logs
    ADD CONSTRAINT hosting_deploy_logs_deployment_id_fkey FOREIGN KEY (deployment_id) REFERENCES public.hosting_deployments(id) ON DELETE CASCADE;


--
-- Name: hosting_deployments hosting_deployments_app_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hosting_deployments
    ADD CONSTRAINT hosting_deployments_app_id_fkey FOREIGN KEY (app_id) REFERENCES public.hosting_apps(id) ON DELETE CASCADE;


--
-- Name: lead_card_attachments lead_card_attachments_author_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_card_attachments
    ADD CONSTRAINT lead_card_attachments_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: lead_card_attachments lead_card_attachments_lead_card_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_card_attachments
    ADD CONSTRAINT lead_card_attachments_lead_card_id_fkey FOREIGN KEY (lead_card_id) REFERENCES public.lead_cards(id) ON DELETE CASCADE;


--
-- Name: lead_card_attachments lead_card_attachments_media_blob_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_card_attachments
    ADD CONSTRAINT lead_card_attachments_media_blob_id_fkey FOREIGN KEY (media_blob_id) REFERENCES public.media_blobs(id) ON DELETE CASCADE;


--
-- Name: lead_card_attachments lead_card_attachments_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_card_attachments
    ADD CONSTRAINT lead_card_attachments_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(id) ON DELETE CASCADE;


--
-- Name: lead_card_comment_revisions lead_card_comment_revisions_comment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_card_comment_revisions
    ADD CONSTRAINT lead_card_comment_revisions_comment_id_fkey FOREIGN KEY (comment_id) REFERENCES public.lead_card_comments(id) ON DELETE CASCADE;


--
-- Name: lead_card_comment_revisions lead_card_comment_revisions_edited_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_card_comment_revisions
    ADD CONSTRAINT lead_card_comment_revisions_edited_by_fkey FOREIGN KEY (edited_by) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: lead_card_comments lead_card_comments_author_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_card_comments
    ADD CONSTRAINT lead_card_comments_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: lead_card_comments lead_card_comments_lead_card_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_card_comments
    ADD CONSTRAINT lead_card_comments_lead_card_id_fkey FOREIGN KEY (lead_card_id) REFERENCES public.lead_cards(id) ON DELETE CASCADE;


--
-- Name: lead_cards lead_cards_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_cards
    ADD CONSTRAINT lead_cards_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id) ON DELETE SET NULL;


--
-- Name: lead_cards lead_cards_curator_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_cards
    ADD CONSTRAINT lead_cards_curator_id_fkey FOREIGN KEY (curator_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: lead_cards lead_cards_deleted_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_cards
    ADD CONSTRAINT lead_cards_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: lead_cards lead_cards_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_cards
    ADD CONSTRAINT lead_cards_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: lead_cards lead_cards_team_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_cards
    ADD CONSTRAINT lead_cards_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.teams(id) ON DELETE SET NULL;


--
-- Name: lead_cards lead_cards_traffic_source_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_cards
    ADD CONSTRAINT lead_cards_traffic_source_id_fkey FOREIGN KEY (traffic_source_id) REFERENCES public.traffic_sources(id) ON DELETE SET NULL;


--
-- Name: lead_notifications lead_notifications_lead_card_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_notifications
    ADD CONSTRAINT lead_notifications_lead_card_id_fkey FOREIGN KEY (lead_card_id) REFERENCES public.lead_cards(id) ON DELETE CASCADE;


--
-- Name: lead_notifications lead_notifications_recipient_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_notifications
    ADD CONSTRAINT lead_notifications_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: lead_status_history lead_status_history_curator_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_status_history
    ADD CONSTRAINT lead_status_history_curator_id_fkey FOREIGN KEY (curator_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: lead_status_history lead_status_history_lead_card_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_status_history
    ADD CONSTRAINT lead_status_history_lead_card_id_fkey FOREIGN KEY (lead_card_id) REFERENCES public.lead_cards(id) ON DELETE CASCADE;


--
-- Name: lead_transfers lead_transfers_from_curator_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_transfers
    ADD CONSTRAINT lead_transfers_from_curator_id_fkey FOREIGN KEY (from_curator_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: lead_transfers lead_transfers_initiated_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_transfers
    ADD CONSTRAINT lead_transfers_initiated_by_fkey FOREIGN KEY (initiated_by) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: lead_transfers lead_transfers_lead_card_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_transfers
    ADD CONSTRAINT lead_transfers_lead_card_id_fkey FOREIGN KEY (lead_card_id) REFERENCES public.lead_cards(id) ON DELETE CASCADE;


--
-- Name: lead_transfers lead_transfers_to_curator_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lead_transfers
    ADD CONSTRAINT lead_transfers_to_curator_id_fkey FOREIGN KEY (to_curator_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: livechat_pending_leads livechat_pending_leads_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.livechat_pending_leads
    ADD CONSTRAINT livechat_pending_leads_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- Name: livechat_visitor_seq livechat_visitor_seq_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.livechat_visitor_seq
    ADD CONSTRAINT livechat_visitor_seq_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- Name: login_devices login_devices_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_devices
    ADD CONSTRAINT login_devices_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: manager_scorecards manager_scorecards_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.manager_scorecards
    ADD CONSTRAINT manager_scorecards_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id) ON DELETE CASCADE;


--
-- Name: managers managers_team_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.managers
    ADD CONSTRAINT managers_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.teams(id) ON DELETE SET NULL;


--
-- Name: managers managers_traffic_source_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.managers
    ADD CONSTRAINT managers_traffic_source_id_fkey FOREIGN KEY (traffic_source_id) REFERENCES public.traffic_sources(id) ON DELETE SET NULL;


--
-- Name: message_edits message_edits_media_blob_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.message_edits
    ADD CONSTRAINT message_edits_media_blob_id_fkey FOREIGN KEY (media_blob_id) REFERENCES public.media_blobs(id) ON DELETE SET NULL;


--
-- Name: message_edits message_edits_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.message_edits
    ADD CONSTRAINT message_edits_message_id_fkey FOREIGN KEY (message_id) REFERENCES public.messages(id) ON DELETE CASCADE;


--
-- Name: messages messages_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id) ON DELETE CASCADE;


--
-- Name: messages messages_media_blob_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_media_blob_id_fkey FOREIGN KEY (media_blob_id) REFERENCES public.media_blobs(id) ON DELETE SET NULL;


--
-- Name: messages messages_reply_to_message_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messages
    ADD CONSTRAINT messages_reply_to_message_id_fkey FOREIGN KEY (reply_to_message_id) REFERENCES public.messages(id) ON DELETE SET NULL;


--
-- Name: messenger_clicks messenger_clicks_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.messenger_clicks
    ADD CONSTRAINT messenger_clicks_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE SET NULL;


--
-- Name: outreach_accounts outreach_accounts_api_key_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outreach_accounts
    ADD CONSTRAINT outreach_accounts_api_key_id_fkey FOREIGN KEY (api_key_id) REFERENCES public.outreach_api_keys(id) ON DELETE SET NULL;


--
-- Name: outreach_accounts outreach_accounts_assigned_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outreach_accounts
    ADD CONSTRAINT outreach_accounts_assigned_manager_id_fkey FOREIGN KEY (assigned_manager_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: outreach_accounts outreach_accounts_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outreach_accounts
    ADD CONSTRAINT outreach_accounts_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE SET NULL;


--
-- Name: outreach_leads outreach_leads_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outreach_leads
    ADD CONSTRAINT outreach_leads_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.outreach_accounts(id) ON DELETE SET NULL;


--
-- Name: outreach_leads outreach_leads_assigned_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outreach_leads
    ADD CONSTRAINT outreach_leads_assigned_manager_id_fkey FOREIGN KEY (assigned_manager_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: outreach_messages outreach_messages_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outreach_messages
    ADD CONSTRAINT outreach_messages_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.outreach_accounts(id) ON DELETE SET NULL;


--
-- Name: outreach_messages outreach_messages_lead_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outreach_messages
    ADD CONSTRAINT outreach_messages_lead_id_fkey FOREIGN KEY (lead_id) REFERENCES public.outreach_leads(id) ON DELETE CASCADE;


--
-- Name: proxies proxies_created_by_manager_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proxies
    ADD CONSTRAINT proxies_created_by_manager_fk FOREIGN KEY (created_by_manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: proxies proxies_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.proxies
    ADD CONSTRAINT proxies_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: push_subscriptions push_subscriptions_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.push_subscriptions
    ADD CONSTRAINT push_subscriptions_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: quick_replies quick_replies_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quick_replies
    ADD CONSTRAINT quick_replies_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: source_channels source_channels_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_channels
    ADD CONSTRAINT source_channels_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- Name: source_channels source_channels_resource_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_channels
    ADD CONSTRAINT source_channels_resource_id_fkey FOREIGN KEY (resource_id) REFERENCES public.finance_resources(id) ON DELETE CASCADE;


--
-- Name: source_deposits source_deposits_buyer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_deposits
    ADD CONSTRAINT source_deposits_buyer_id_fkey FOREIGN KEY (buyer_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: source_deposits source_deposits_created_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_deposits
    ADD CONSTRAINT source_deposits_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: source_deposits source_deposits_source_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_deposits
    ADD CONSTRAINT source_deposits_source_id_fkey FOREIGN KEY (source_id) REFERENCES public.traffic_sources(id) ON DELETE CASCADE;


--
-- Name: source_group_channels source_group_channels_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_group_channels
    ADD CONSTRAINT source_group_channels_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- Name: source_group_channels source_group_channels_group_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_group_channels
    ADD CONSTRAINT source_group_channels_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.source_groups(id) ON DELETE CASCADE;


--
-- Name: source_spend_daily source_spend_daily_buyer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_spend_daily
    ADD CONSTRAINT source_spend_daily_buyer_id_fkey FOREIGN KEY (buyer_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: source_spend_daily source_spend_daily_source_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.source_spend_daily
    ADD CONSTRAINT source_spend_daily_source_id_fkey FOREIGN KEY (source_id) REFERENCES public.traffic_sources(id) ON DELETE CASCADE;


--
-- Name: teams teams_head_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.teams
    ADD CONSTRAINT teams_head_id_fkey FOREIGN KEY (head_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: telegram_backfill_watermarks telegram_backfill_watermarks_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telegram_backfill_watermarks
    ADD CONSTRAINT telegram_backfill_watermarks_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- Name: telegram_peers telegram_peers_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telegram_peers
    ADD CONSTRAINT telegram_peers_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- Name: telemost_meetings telemost_meetings_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telemost_meetings
    ADD CONSTRAINT telemost_meetings_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id) ON DELETE SET NULL;


--
-- Name: telemost_meetings telemost_meetings_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.telemost_meetings
    ADD CONSTRAINT telemost_meetings_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: traffic_sources traffic_sources_buyer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.traffic_sources
    ADD CONSTRAINT traffic_sources_buyer_id_fkey FOREIGN KEY (buyer_id) REFERENCES public.managers(id) ON DELETE SET NULL;


--
-- Name: trusted_devices trusted_devices_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trusted_devices
    ADD CONSTRAINT trusted_devices_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: twofa_challenges twofa_challenges_manager_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.twofa_challenges
    ADD CONSTRAINT twofa_challenges_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.managers(id) ON DELETE CASCADE;


--
-- Name: visitor_push_subscriptions visitor_push_subscriptions_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.visitor_push_subscriptions
    ADD CONSTRAINT visitor_push_subscriptions_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- Name: webhook_dead_letter webhook_dead_letter_channel_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.webhook_dead_letter
    ADD CONSTRAINT webhook_dead_letter_channel_id_fkey FOREIGN KEY (channel_id) REFERENCES public.channels(id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--

\unrestrict WiAlOekFPePNvmIl2fk6DqCZ9to8O23E7rOkVr4jU6lDvf6svdmbNABqCijH2Gv

