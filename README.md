# SaaS Database Schema Templates

**10 production-ready database schemas for common SaaS patterns.**

Stop spending days designing database schemas from scratch. These templates give you battle-tested, production-quality PostgreSQL schemas that cover the most common SaaS building blocks — ready to drop into your project.

---

## What's Included

| # | File | Pattern | Tables |
|---|------|---------|--------|
| 1 | `schemas/01-auth-users.sql` | User Authentication | users, sessions, password_resets, oauth_accounts, email_verifications |
| 2 | `schemas/02-billing-subscriptions.sql` | Billing & Subscriptions | plans, subscriptions, invoices, payment_methods |
| 3 | `schemas/03-multi-tenant.sql` | Multi-Tenancy | organizations, org_members, roles, permissions, invitations |
| 4 | `schemas/04-audit-log.sql` | Audit Logging | audit_events, with actor/resource/diff tracking |
| 5 | `schemas/05-blog-cms.sql` | Blog / CMS | posts, categories, tags, authors, comments, media |
| 6 | `schemas/06-ecommerce.sql` | E-Commerce | products, variants, inventory, orders, order_items, shipping |
| 7 | `schemas/07-notifications.sql` | Notifications | templates, preferences, queue, delivery tracking |
| 8 | `schemas/08-feature-flags.sql` | Feature Flags | flags, rules, segments, user overrides |
| 9 | `schemas/09-file-storage.sql` | File Storage | files, folders, sharing, access control, versions |
| 10 | `schemas/10-analytics-events.sql` | Analytics & Events | events, sessions, page_views, user_properties |

Also includes **Prisma schema versions** for schemas 1–3 in the `prisma/` directory.

---

## Who This Is For

- **Indie hackers** building a SaaS MVP who need a solid foundation fast
- **Developers** tired of reinventing the same auth/billing/tenant patterns
- **Teams** who want a reviewed, opinionated starting point before customizing

---

## Design Principles

Every schema follows the same conventions:

- **UUIDs** as primary keys (using `gen_random_uuid()`) — safe for distributed systems, no ID enumeration
- **`created_at` / `updated_at`** on every table, `updated_at` auto-maintained via trigger
- **Foreign keys** with explicit `ON DELETE` behavior (documented per relationship)
- **Indexes** on every foreign key, every column used in `WHERE`/`ORDER BY`
- **`JSONB` columns** for extensible metadata without schema migrations
- **Row-level comments** explaining non-obvious design decisions
- **PostgreSQL syntax** with notes where MySQL differs

---

## Tech Stack Compatibility

- PostgreSQL 14+ (primary target)
- MySQL 8.0+ (notes included in each file)
- Prisma ORM (schemas 1–3 provided)
- Works with Supabase, Neon, PlanetScale (with noted caveats), Railway

---

## Price

**$19** — one-time purchase, yours forever.

---

See `USAGE.md` for how to apply these schemas, combine them, and adapt them to your stack.
