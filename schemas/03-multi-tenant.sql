-- =============================================================================
-- Schema 03: Multi-Tenancy
-- =============================================================================
-- Tables: organizations, org_members, roles, permissions, role_permissions,
--         invitations
--
-- Design notes:
--   - "Organization" is the tenant unit. One user can belong to many orgs.
--   - Roles are org-scoped: a user can be admin in org A, viewer in org B.
--   - Permissions are strings like 'projects:create', 'billing:read'.
--   - Built-in roles (owner/admin/member) can be seeded; custom roles supported.
--   - slug is a URL-safe org identifier (e.g. "acme-corp").
--   - Requires 01-auth-users.sql (references users table).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- organizations
-- The top-level tenant. Everything in your app belongs to an org.
-- slug must be globally unique and URL-safe.
-- -----------------------------------------------------------------------------
CREATE TABLE organizations (
  id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  name         TEXT        NOT NULL,
  slug         TEXT        NOT NULL UNIQUE,
  logo_url     TEXT,
  website      TEXT,
  billing_email TEXT,
  plan_id      UUID,        -- references plans(id) if using 02-billing-subscriptions.sql
  is_active    BOOLEAN     NOT NULL DEFAULT TRUE,
  metadata     JSONB       NOT NULL DEFAULT '{}',
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_organizations_slug      ON organizations (slug);
CREATE INDEX idx_organizations_is_active ON organizations (is_active) WHERE is_active = TRUE;

CREATE TRIGGER trg_organizations_updated_at
  BEFORE UPDATE ON organizations
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- roles
-- org_id = NULL means a global/system role (owner, admin, member).
-- org_id set = custom role created by that specific organization.
-- -----------------------------------------------------------------------------
CREATE TABLE roles (
  id          UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id      UUID        REFERENCES organizations (id) ON DELETE CASCADE,
  name        TEXT        NOT NULL,         -- 'owner', 'admin', 'member', 'viewer'
  description TEXT,
  is_system   BOOLEAN     NOT NULL DEFAULT FALSE,  -- system roles can't be deleted
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  UNIQUE (org_id, name)   -- role names unique per org (NULL org = global)
);

CREATE INDEX idx_roles_org_id ON roles (org_id);

CREATE TRIGGER trg_roles_updated_at
  BEFORE UPDATE ON roles
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- Seed built-in system roles
INSERT INTO roles (name, description, is_system) VALUES
  ('owner',  'Full control including billing and org deletion', TRUE),
  ('admin',  'Manage members, settings, and all resources',    TRUE),
  ('member', 'Standard access to org resources',               TRUE),
  ('viewer', 'Read-only access to org resources',              TRUE);

-- -----------------------------------------------------------------------------
-- permissions
-- Permissions use dot-notation: 'resource:action'
-- Example: 'projects:create', 'billing:read', 'members:invite'
-- -----------------------------------------------------------------------------
CREATE TABLE permissions (
  id          UUID  PRIMARY KEY DEFAULT gen_random_uuid(),
  name        TEXT  NOT NULL UNIQUE,   -- 'projects:create'
  description TEXT,
  group_name  TEXT                     -- 'Projects', 'Billing' — for UI grouping
);

-- -----------------------------------------------------------------------------
-- role_permissions
-- Many-to-many: which permissions does each role grant?
-- -----------------------------------------------------------------------------
CREATE TABLE role_permissions (
  role_id       UUID NOT NULL REFERENCES roles (id) ON DELETE CASCADE,
  permission_id UUID NOT NULL REFERENCES permissions (id) ON DELETE CASCADE,
  PRIMARY KEY (role_id, permission_id)
);

CREATE INDEX idx_role_permissions_role_id ON role_permissions (role_id);

-- -----------------------------------------------------------------------------
-- org_members
-- Joins a user to an organization with a specific role.
-- A user can only hold one role per org (simplest common model).
-- To allow multiple roles, remove the UNIQUE constraint and handle in app logic.
-- -----------------------------------------------------------------------------
CREATE TABLE org_members (
  id          UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id      UUID        NOT NULL REFERENCES organizations (id) ON DELETE CASCADE,
  user_id     UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  role_id     UUID        NOT NULL REFERENCES roles (id) ON DELETE RESTRICT,
  invited_by  UUID        REFERENCES users (id) ON DELETE SET NULL,
  joined_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  UNIQUE (org_id, user_id)   -- one membership per user per org
);

CREATE INDEX idx_org_members_org_id  ON org_members (org_id);
CREATE INDEX idx_org_members_user_id ON org_members (user_id);
CREATE INDEX idx_org_members_role_id ON org_members (role_id);

CREATE TRIGGER trg_org_members_updated_at
  BEFORE UPDATE ON org_members
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- invitations
-- Email-based invites. token is emailed; on acceptance user is added to org_members.
-- status: pending | accepted | revoked | expired
-- -----------------------------------------------------------------------------
CREATE TABLE invitations (
  id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  org_id       UUID        NOT NULL REFERENCES organizations (id) ON DELETE CASCADE,
  email        TEXT        NOT NULL,
  role_id      UUID        NOT NULL REFERENCES roles (id) ON DELETE RESTRICT,
  invited_by   UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  token_hash   TEXT        NOT NULL UNIQUE,
  status       TEXT        NOT NULL DEFAULT 'pending'
                 CHECK (status IN ('pending','accepted','revoked','expired')),
  expires_at   TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '7 days'),
  accepted_at  TIMESTAMPTZ,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  UNIQUE (org_id, email)  -- only one pending invite per email per org
);

CREATE INDEX idx_invitations_org_id    ON invitations (org_id);
CREATE INDEX idx_invitations_email     ON invitations (email);
CREATE INDEX idx_invitations_expires_at ON invitations (expires_at);

CREATE TRIGGER trg_invitations_updated_at
  BEFORE UPDATE ON invitations
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- =============================================================================
-- Example queries
-- =============================================================================

-- Check if user has a permission in an org:
--   SELECT 1 FROM org_members om
--   JOIN role_permissions rp ON rp.role_id = om.role_id
--   JOIN permissions p ON p.id = rp.permission_id
--   WHERE om.org_id = $1 AND om.user_id = $2 AND p.name = $3
--   LIMIT 1;

-- List all orgs a user belongs to with their role:
--   SELECT o.name, o.slug, r.name AS role
--   FROM org_members om
--   JOIN organizations o ON o.id = om.org_id
--   JOIN roles r ON r.id = om.role_id
--   WHERE om.user_id = $1;

-- Get all members of an org:
--   SELECT u.email, u.display_name, r.name AS role, om.joined_at
--   FROM org_members om
--   JOIN users u ON u.id = om.user_id
--   JOIN roles r ON r.id = om.role_id
--   WHERE om.org_id = $1;
