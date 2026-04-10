-- =============================================================================
-- Schema 01: User Authentication
-- =============================================================================
-- Tables: users, sessions, password_resets, oauth_accounts, email_verifications
--
-- Design notes:
--   - Passwords are stored as hashes only (bcrypt/argon2 — never plaintext)
--   - Sessions use opaque tokens; store only the hash server-side (like cookies)
--   - OAuth accounts are linked to users, not standalone — one user, many providers
--   - Email verification and password reset tokens expire and are single-use
-- =============================================================================

-- Enable UUID generation (PostgreSQL 13+: gen_random_uuid() is built-in)
-- For older PostgreSQL: CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- -----------------------------------------------------------------------------
-- auto-update updated_at helper (reused across all schemas)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- -----------------------------------------------------------------------------
-- users
-- -----------------------------------------------------------------------------
CREATE TABLE users (
  id                UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  email             TEXT        NOT NULL UNIQUE,
  email_verified_at TIMESTAMPTZ,                    -- NULL = not yet verified
  password_hash     TEXT,                           -- NULL for OAuth-only accounts
  display_name      TEXT,
  avatar_url        TEXT,
  timezone          TEXT        NOT NULL DEFAULT 'UTC',
  locale            TEXT        NOT NULL DEFAULT 'en',
  is_active         BOOLEAN     NOT NULL DEFAULT TRUE,  -- soft disable without delete
  is_admin          BOOLEAN     NOT NULL DEFAULT FALSE,
  metadata          JSONB       NOT NULL DEFAULT '{}',  -- app-specific extras
  last_login_at     TIMESTAMPTZ,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_users_email ON users (email);
CREATE INDEX idx_users_is_active ON users (is_active) WHERE is_active = TRUE;

CREATE TRIGGER trg_users_updated_at
  BEFORE UPDATE ON users
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- sessions
-- Core idea: store a hash of the session token, never the raw token.
-- On login, generate a random token, send it to the client, store only hash.
-- -----------------------------------------------------------------------------
CREATE TABLE sessions (
  id            UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  token_hash    TEXT        NOT NULL UNIQUE,   -- SHA-256 of the bearer token
  ip_address    INET,
  user_agent    TEXT,
  expires_at    TIMESTAMPTZ NOT NULL,
  last_seen_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
  -- No updated_at: sessions are immutable; only last_seen_at changes
);

CREATE INDEX idx_sessions_user_id  ON sessions (user_id);
CREATE INDEX idx_sessions_expires_at ON sessions (expires_at);  -- for cleanup jobs

-- -----------------------------------------------------------------------------
-- password_resets
-- Tokens are single-use and expire. used_at marks consumption (don't delete —
-- keep for audit trail of reset attempts).
-- -----------------------------------------------------------------------------
CREATE TABLE password_resets (
  id          UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  token_hash  TEXT        NOT NULL UNIQUE,
  expires_at  TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '1 hour'),
  used_at     TIMESTAMPTZ,                    -- NULL = not yet used
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_password_resets_user_id ON password_resets (user_id);
CREATE INDEX idx_password_resets_expires_at ON password_resets (expires_at);

-- -----------------------------------------------------------------------------
-- oauth_accounts
-- One user can have multiple OAuth providers (Google + GitHub + etc.)
-- provider_user_id is the ID from the external provider.
-- -----------------------------------------------------------------------------
CREATE TABLE oauth_accounts (
  id               UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id          UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  provider         TEXT        NOT NULL,  -- 'google', 'github', 'microsoft', etc.
  provider_user_id TEXT        NOT NULL,
  access_token     TEXT,                  -- store encrypted in production
  refresh_token    TEXT,                  -- store encrypted in production
  token_expires_at TIMESTAMPTZ,
  profile_data     JSONB       NOT NULL DEFAULT '{}',  -- raw provider profile
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  UNIQUE (provider, provider_user_id)   -- one account per provider per external ID
);

CREATE INDEX idx_oauth_accounts_user_id ON oauth_accounts (user_id);

CREATE TRIGGER trg_oauth_accounts_updated_at
  BEFORE UPDATE ON oauth_accounts
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- email_verifications
-- Sent when user registers or changes email. token_hash = hash of emailed token.
-- -----------------------------------------------------------------------------
CREATE TABLE email_verifications (
  id          UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  email       TEXT        NOT NULL,   -- the email being verified (may differ from current)
  token_hash  TEXT        NOT NULL UNIQUE,
  expires_at  TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '24 hours'),
  verified_at TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_email_verifications_user_id ON email_verifications (user_id);

-- =============================================================================
-- Example queries
-- =============================================================================

-- Look up a session by raw token (hash in application layer first):
--   SELECT s.*, u.* FROM sessions s
--   JOIN users u ON u.id = s.user_id
--   WHERE s.token_hash = $1 AND s.expires_at > NOW();

-- Find all active OAuth providers for a user:
--   SELECT provider FROM oauth_accounts WHERE user_id = $1;

-- Expire old sessions (run as a cron job):
--   DELETE FROM sessions WHERE expires_at < NOW() - INTERVAL '7 days';

-- MySQL differences:
--   - Replace UUID DEFAULT gen_random_uuid() with CHAR(36) + application-level UUID
--   - Replace TIMESTAMPTZ with DATETIME
--   - Replace JSONB with JSON
--   - Replace INET with VARCHAR(45)
