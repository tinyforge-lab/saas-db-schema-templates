```sql
-- Enable UUID generation support if not already loaded in the environment
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- Table: flags
-- Core configuration for feature flags. Controls visibility and global rollout percentages.
CREATE TABLE flags (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    key text UNIQUE NOT NULL,
    name text NOT NULL,
    description text,
    enabled boolean NOT NULL DEFAULT false,
    rollout_percentage integer CHECK (rollout_percentage >= 0 AND rollout_percentage <= 100) DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Table: segments
-- Defines user groups based on attributes for