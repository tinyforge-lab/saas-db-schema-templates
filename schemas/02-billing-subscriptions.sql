-- =============================================================================
-- Schema 02: Billing & Subscriptions (Stripe-compatible)
-- =============================================================================
-- Tables: plans, subscriptions, invoices, invoice_line_items, payment_methods
--
-- Design notes:
--   - stripe_* columns store the Stripe IDs for reconciliation
--   - Amounts are stored in the smallest currency unit (cents for USD)
--   - invoices are immutable once finalized — never update, only add credit notes
--   - payment_methods belong to a user (or org in multi-tenant setup)
--   - This schema references users(id) — run 01-auth-users.sql first
-- =============================================================================

-- -----------------------------------------------------------------------------
-- plans
-- Defines what you sell. Prices are in cents (e.g. 2900 = $29.00).
-- interval_count + billing_interval = "every 3 months", etc.
-- -----------------------------------------------------------------------------
CREATE TABLE plans (
  id               UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  stripe_price_id  TEXT        UNIQUE,           -- Stripe Price object ID
  name             TEXT        NOT NULL,         -- 'Starter', 'Pro', 'Enterprise'
  description      TEXT,
  amount           INTEGER     NOT NULL,         -- in cents
  currency         CHAR(3)     NOT NULL DEFAULT 'usd',
  billing_interval TEXT        NOT NULL DEFAULT 'month' CHECK (billing_interval IN ('day','week','month','year')),
  interval_count   INTEGER     NOT NULL DEFAULT 1,
  trial_days       INTEGER     NOT NULL DEFAULT 0,
  is_active        BOOLEAN     NOT NULL DEFAULT TRUE,
  features         JSONB       NOT NULL DEFAULT '[]',  -- ['Unlimited projects', '10 seats']
  metadata         JSONB       NOT NULL DEFAULT '{}',
  sort_order       INTEGER     NOT NULL DEFAULT 0,     -- for display ordering
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_plans_is_active ON plans (is_active) WHERE is_active = TRUE;

CREATE TRIGGER trg_plans_updated_at
  BEFORE UPDATE ON plans
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- subscriptions
-- One active subscription per user (or per org in multi-tenant).
-- status mirrors Stripe: trialing | active | past_due | canceled | unpaid
-- cancel_at_period_end = scheduled for cancellation, not yet canceled
-- -----------------------------------------------------------------------------
CREATE TABLE subscriptions (
  id                      UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id                 UUID        NOT NULL REFERENCES users (id) ON DELETE RESTRICT,
  plan_id                 UUID        NOT NULL REFERENCES plans (id) ON DELETE RESTRICT,
  stripe_subscription_id  TEXT        UNIQUE,
  stripe_customer_id      TEXT,
  status                  TEXT        NOT NULL DEFAULT 'active'
                            CHECK (status IN ('trialing','active','past_due','canceled','unpaid','incomplete')),
  trial_starts_at         TIMESTAMPTZ,
  trial_ends_at           TIMESTAMPTZ,
  current_period_start    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  current_period_end      TIMESTAMPTZ NOT NULL,
  cancel_at_period_end    BOOLEAN     NOT NULL DEFAULT FALSE,
  canceled_at             TIMESTAMPTZ,
  ended_at                TIMESTAMPTZ,   -- when subscription fully terminated
  metadata                JSONB       NOT NULL DEFAULT '{}',
  created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at              TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_subscriptions_user_id   ON subscriptions (user_id);
CREATE INDEX idx_subscriptions_status    ON subscriptions (status);
CREATE INDEX idx_subscriptions_stripe_id ON subscriptions (stripe_subscription_id);
CREATE INDEX idx_subscriptions_period_end ON subscriptions (current_period_end);

CREATE TRIGGER trg_subscriptions_updated_at
  BEFORE UPDATE ON subscriptions
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- invoices
-- Created when a billing cycle closes or manually. Immutable once finalized.
-- status: draft | open | paid | void | uncollectible
-- -----------------------------------------------------------------------------
CREATE TABLE invoices (
  id                  UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id             UUID        NOT NULL REFERENCES users (id) ON DELETE RESTRICT,
  subscription_id     UUID        REFERENCES subscriptions (id) ON DELETE SET NULL,
  stripe_invoice_id   TEXT        UNIQUE,
  number              TEXT        UNIQUE,            -- human-readable: INV-2024-001
  status              TEXT        NOT NULL DEFAULT 'draft'
                        CHECK (status IN ('draft','open','paid','void','uncollectible')),
  subtotal            INTEGER     NOT NULL DEFAULT 0, -- cents, before tax/discount
  tax_amount          INTEGER     NOT NULL DEFAULT 0,
  discount_amount     INTEGER     NOT NULL DEFAULT 0,
  total               INTEGER     NOT NULL DEFAULT 0, -- subtotal + tax - discount
  currency            CHAR(3)     NOT NULL DEFAULT 'usd',
  due_date            DATE,
  paid_at             TIMESTAMPTZ,
  voided_at           TIMESTAMPTZ,
  hosted_invoice_url  TEXT,                          -- Stripe-hosted PDF link
  metadata            JSONB       NOT NULL DEFAULT '{}',
  created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_invoices_user_id         ON invoices (user_id);
CREATE INDEX idx_invoices_subscription_id ON invoices (subscription_id);
CREATE INDEX idx_invoices_status          ON invoices (status);
CREATE INDEX idx_invoices_stripe_id       ON invoices (stripe_invoice_id);

CREATE TRIGGER trg_invoices_updated_at
  BEFORE UPDATE ON invoices
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- invoice_line_items
-- Each charge on an invoice broken out individually.
-- -----------------------------------------------------------------------------
CREATE TABLE invoice_line_items (
  id          UUID    PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_id  UUID    NOT NULL REFERENCES invoices (id) ON DELETE CASCADE,
  description TEXT    NOT NULL,
  quantity    INTEGER NOT NULL DEFAULT 1,
  unit_amount INTEGER NOT NULL,   -- cents per unit
  amount      INTEGER NOT NULL,   -- quantity * unit_amount (after any proration)
  proration   BOOLEAN NOT NULL DEFAULT FALSE,
  period_start TIMESTAMPTZ,
  period_end   TIMESTAMPTZ,
  metadata    JSONB   NOT NULL DEFAULT '{}'
);

CREATE INDEX idx_invoice_line_items_invoice_id ON invoice_line_items (invoice_id);

-- -----------------------------------------------------------------------------
-- payment_methods
-- Stores tokenized card info from Stripe — never raw card numbers.
-- is_default = the card charged on next renewal
-- -----------------------------------------------------------------------------
CREATE TABLE payment_methods (
  id                        UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id                   UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  stripe_payment_method_id  TEXT        NOT NULL UNIQUE,
  type                      TEXT        NOT NULL DEFAULT 'card',  -- 'card','sepa_debit', etc.
  card_brand                TEXT,        -- 'visa','mastercard','amex'
  card_last4                CHAR(4),
  card_exp_month            SMALLINT,
  card_exp_year             SMALLINT,
  billing_name              TEXT,
  billing_email             TEXT,
  is_default                BOOLEAN     NOT NULL DEFAULT FALSE,
  created_at                TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at                TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_payment_methods_user_id ON payment_methods (user_id);

CREATE TRIGGER trg_payment_methods_updated_at
  BEFORE UPDATE ON payment_methods
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- =============================================================================
-- Example queries
-- =============================================================================

-- Get active subscription with plan details for a user:
--   SELECT s.*, p.name AS plan_name, p.amount, p.billing_interval
--   FROM subscriptions s JOIN plans p ON p.id = s.plan_id
--   WHERE s.user_id = $1 AND s.status IN ('active','trialing')
--   ORDER BY s.created_at DESC LIMIT 1;

-- Get unpaid invoices older than 7 days:
--   SELECT * FROM invoices
--   WHERE status = 'open' AND due_date < NOW() - INTERVAL '7 days';

-- MySQL differences:
--   - CHAR(3) for currency works the same
--   - Replace CHECK constraints with ENUM types
--   - No native UUID functions — use UUID() or application layer
