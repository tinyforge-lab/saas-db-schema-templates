-- =============================================================================
-- Schema 04: Audit Log / Activity Log
-- =============================================================================
-- Tables: audit_events
--
-- Design notes:
--   - Single-table design: one row per auditable event
--   - actor = who did it (user, system, api_key)
--   - resource = what was acted on (table + row ID)
--   - before_state / after_state = JSONB snapshots of the row
--   - This table is append-only — never UPDATE or DELETE audit rows
--   - For high-volume apps, partition by month:
--       PARTITION BY RANGE (created_at)
--   - Indexes kept minimal to keep INSERT fast; add more for query patterns
--   - Optional: reference org_id from 03-multi-tenant.sql for tenant scoping
-- =============================================================================

-- -----------------------------------------------------------------------------
-- audit_events
-- -----------------------------------------------------------------------------
CREATE TABLE audit_events (
  id              UUID        PRIMARY KEY DEFAULT gen_random_uuid(),

  -- Actor: who performed the action
  actor_type      TEXT        NOT NULL CHECK (actor_type IN ('user','system','api_key','webhook')),
  actor_id        UUID,                    -- user ID, api_key ID, etc. (NULL for system)
  actor_email     TEXT,                    -- denormalized snapshot; user may be deleted later
  actor_ip        INET,
  actor_user_agent TEXT,

  -- Resource: what was acted on
  resource_type   TEXT        NOT NULL,    -- table name, e.g. 'organizations', 'invoices'
  resource_id     TEXT        NOT NULL,    -- row ID (TEXT to support any PK type)
  resource_label  TEXT,                    -- human-readable, e.g. "Acme Corp" (denormalized)

  -- Action: what happened
  action          TEXT        NOT NULL,    -- 'created', 'updated', 'deleted', 'login', etc.
  event_name      TEXT        NOT NULL,    -- namespaced: 'user.password_reset', 'org.member_invited'

  -- Diff: state change
  before_state    JSONB,                   -- NULL for create events
  after_state     JSONB,                   -- NULL for delete events
  diff            JSONB,                   -- key-value of only changed fields (optional)

  -- Context
  org_id          UUID,                    -- tenant scope (NULL for global events)
  request_id      TEXT,                    -- trace/correlation ID from HTTP request
  metadata        JSONB       NOT NULL DEFAULT '{}',  -- any extra structured context
  severity        TEXT        NOT NULL DEFAULT 'info'
                    CHECK (severity IN ('debug','info','warning','error','critical')),

  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
  -- No updated_at — this table is strictly append-only
);

-- Index for the most common query pattern: "all events for this resource"
CREATE INDEX idx_audit_events_resource ON audit_events (resource_type, resource_id);

-- Index for "all actions by this actor"
CREATE INDEX idx_audit_events_actor ON audit_events (actor_type, actor_id);

-- Index for org-scoped activity feeds
CREATE INDEX idx_audit_events_org_id ON audit_events (org_id, created_at DESC);

-- Index for time-based queries (compliance reports, dashboards)
CREATE INDEX idx_audit_events_created_at ON audit_events (created_at DESC);

-- Index for filtering by event type
CREATE INDEX idx_audit_events_event_name ON audit_events (event_name);

-- =============================================================================
-- Partitioning (recommended for production)
-- =============================================================================
-- For > 1M rows/month, use range partitioning by created_at.
-- Example DDL (create instead of the table above):
--
-- CREATE TABLE audit_events (...) PARTITION BY RANGE (created_at);
--
-- CREATE TABLE audit_events_2024_01
--   PARTITION OF audit_events
--   FOR VALUES FROM ('2024-01-01') TO ('2024-02-01');
--
-- A cron job (pg_partman) can auto-create monthly partitions.

-- =============================================================================
-- Trigger helper: auto-log changes from other tables
-- =============================================================================
-- Drop this trigger on any table you want auto-audited.
-- It logs actor_type='system' with before/after JSON snapshots.
--
-- CREATE OR REPLACE FUNCTION audit_trigger_fn()
-- RETURNS TRIGGER AS $$
-- BEGIN
--   INSERT INTO audit_events (
--     actor_type, resource_type, resource_id,
--     action, event_name, before_state, after_state
--   ) VALUES (
--     'system',
--     TG_TABLE_NAME,
--     COALESCE(NEW.id::TEXT, OLD.id::TEXT),
--     LOWER(TG_OP),
--     TG_TABLE_NAME || '.' || LOWER(TG_OP) || 'd',
--     CASE WHEN TG_OP != 'INSERT' THEN to_jsonb(OLD) END,
--     CASE WHEN TG_OP != 'DELETE' THEN to_jsonb(NEW) END
--   );
--   RETURN COALESCE(NEW, OLD);
-- END;
-- $$ LANGUAGE plpgsql;
--
-- CREATE TRIGGER audit_organizations
--   AFTER INSERT OR UPDATE OR DELETE ON organizations
--   FOR EACH ROW EXECUTE FUNCTION audit_trigger_fn();

-- =============================================================================
-- Example queries
-- =============================================================================

-- Full activity feed for an org (newest first):
--   SELECT event_name, actor_email, resource_type, resource_id,
--          resource_label, created_at
--   FROM audit_events
--   WHERE org_id = $1
--   ORDER BY created_at DESC
--   LIMIT 50;

-- All changes to a specific record:
--   SELECT event_name, actor_email, before_state, after_state, created_at
--   FROM audit_events
--   WHERE resource_type = 'subscriptions' AND resource_id = $1
--   ORDER BY created_at DESC;

-- Security: all login events for a user in the past 30 days:
--   SELECT actor_ip, actor_user_agent, created_at
--   FROM audit_events
--   WHERE event_name = 'user.login' AND actor_id = $1
--     AND created_at > NOW() - INTERVAL '30 days'
--   ORDER BY created_at DESC;
