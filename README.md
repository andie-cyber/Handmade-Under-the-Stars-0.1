# Handmade Under the Stars Business Manager — Database v1

This is the first proposed Supabase/PostgreSQL schema migration for the account-based, multi-business application.

## Decisions represented
- One authenticated user can own multiple businesses.
- A business can have multiple members with roles: owner, admin, manager, staff, viewer.
- Business records are scoped by `business_id` and protected by Row Level Security (RLS).
- Workspace invitations are stored with a hashed token; invitation creation and acceptance must be implemented as trusted server-side functions (Edge Functions), never with a service-role key in browser code.
- Existing data is to be migrated, not discarded.
- Purchase taxes are stored separately from pre-tax costs.
- Inventory is represented by movements, not only by a manually overwritten quantity.

## Important implementation notes
1. Create a NEW Supabase project before applying this migration. Do not run against a database containing valuable existing data.
2. Review the SQL and test it in a development project first. This file is a schema foundation, not a production security certification.
3. Configure Supabase Auth for email/password, email confirmation, password recovery, CAPTCHA/rate limiting, and the correct redirect URLs.
4. Implement invitation send/accept/revoke and membership-role changes through server-side Edge Functions using secrets held only in Supabase's server environment.
5. Add automated pgTAP tests proving that account A cannot read, insert, update, or delete account B's records; test each workspace role and unauthenticated access.
6. Add database triggers/RPCs for stock movements and derived balances before connecting the current UI. Do not let the browser directly invent stock balances.
7. The existing app currently stores data locally. Export a backup and inspect its exact JSON shape before writing a migration/import script. Never assume a schema mapping or overwrite local records during migration.
8. The app's public GitHub repository may contain only the Supabase project URL and publishable key. Never commit a Supabase secret/service-role key, database password, invitation signing secret, or PIN verifier.

## Roles (initial proposal)
- owner: full control; manage ownership, billing/settings, members, and data.
- admin: manage workspace settings and members except ownership transfer.
- manager: manage products, materials, purchases, production, inventory and sales.
- staff: operational entry permitted by table policy; no workspace administration or destructive deletion.
- viewer: read-only access.

The initial migration currently gives viewer read-only access through the shared select policies, and restricts writes by role. Further per-table role refinements and permission tests are required before production.
