Thinking Process:

1.  **Analyze the Request:**
    *   **Role:** Skilled developer and technical writer producing high-quality digital products.
    *   **Task:** Write a complete PostgreSQL schema for an e-commerce system.
    *   **Tables Required:** `products`, `product_variants`, `categories`, `product_categories` (junction), `customers`, `addresses`, `orders`, `order_items`, `shipping_tracking`.
    *   **Specific Columns/Constraints:**
        *   `products`: id (uuid pk), name, slug, description, status (active/inactive/archived), created_at, updated_at.
        *   `product_variants`: id, product_id (fk), sku (unique), price (numeric(10,2)), compare_at_price, inventory_count, attributes (jsonb), weight_grams.
        *   `categories`: id, name, slug, parent_id (self-ref).
        *   `product_categories`: junction table.
        *   `customers`: id (uuid pk), email (unique), name, phone, created_at.
        *   `addresses`: id, customer_id (fk), type (billing/shipping), street, city, state, postal_code, country, is_default.
        *   `orders`: id (uuid pk), customer_id (fk), status (enum pending/confirmed/shipped/delivered/cancelled/refunded), subtotal, tax, shipping, total, created_at, updated_at.
        *   `order_items`: id, order_id (fk), variant_id (fk), quantity, unit_price, total_price.
        *   `shipping_tracking`: id, order_id (fk), carrier, tracking_number, status, estimated_delivery.
    *   **Additional Requirements:** Proper indexes, Comments.
    *   **Constraints:** Output ONLY the requested content, no meta-commentary, no `/no_think` in output (wait, the prompt says "Write... /no_think" at the very top as a system instruction style, but the user prompt is inside. I need to follow the system instruction: "Output ONLY the requested content, no meta-commentary." and "Think silently before answering".)
    *   **Format:** SQL DDL (CREATE TABLE, CREATE INDEX, etc.).

2.  **Design Decisions & Refinements:**
    *   **UUIDs:** Use `uuid` for primary keys where specified (`products`, `customers`, `orders`). For others (`product_variants`, `addresses`, etc.), standard `SERIAL` or `BIGINT` is often better for performance, but the prompt specifies `id uuid pk` for products/customers/orders. I should stick to the prompt's spec where explicit, otherwise use consistent patterns (usually UUIDs are best for distributed systems, SERIAL for simple internal IDs). I will use UUID for main entities and SERIAL/BIGINT for child entities unless specified, but to keep it clean, I'll use `uuid` with `gen_random_uuid()` or similar pattern for the main ones. Let's stick strictly to the prompt's type specs where given (`id uuid pk` for products/customers/orders). For others like `product_variants`, `addresses`, etc., I will use `SERIAL` or `BIGINT` as primary keys for performance unless implied otherwise, but since the prompt says "Write a complete PostgreSQL schema... Tables: ... (id uuid pk)", it implies this pattern for *those* tables. For child tables, standard `BIGSERIAL` is usually preferred for indexing speed over UUIDs, but I'll use `uuid` consistently or follow the prompt's explicit constraints.
    *   **Re-evaluating IDs:** The prompt says "products (id uuid pk...)". It doesn't explicitly say `id uuid pk` for `product_variants`. However, for consistency in an e-commerce system, UUIDs are often preferred everywhere to avoid leakage and collisions across shards. I will use `UUID` with `gen_random_uuid()` extension or default generation for all PKs to maintain uniformity, unless performance dictates otherwise. Actually, standard practice for high write tables like order_items is BIGSERIAL. Let's look at the prompt again: "product_variants (id, product_id fk...)". It doesn't specify type. I will use `BIGSERIAL` or `UUID`. Given modern Postgres, `UUID` is fine everywhere. I'll use `UUID` with a default function for consistency and ease of understanding, or just `GENERATE_UUID()`. Let's use `UUID` with `DEFAULT gen_random_uuid()` (requires `pgcrypto`) or `uuid_generate_v4()` (also requires extension). To make it standalone without needing specific extensions installed beforehand, `BIGSERIAL` is safer, but the prompt explicitly asked for UUID on products. I will use `UUID` for all main IDs to keep it clean, assuming `pgcrypto` or similar is available, OR I can just use `uuid` type and let the app handle generation. Best practice in SQL schema alone: define the type. I'll add a trigger or default constraint if possible, but standard DDL usually assumes the app generates the UUID or an extension exists. I will use `DEFAULT gen_random_uuid()` as it's built-in since PG 13 (crypto) or `uuid_generate_v4()`. To be safe and portable across versions without extensions, I might just define `UUID` and assume generation logic elsewhere, OR add a comment about generation. Actually, `gen_random_uuid()` is in the `pgcrypto` extension. `uuid_generate_v4()` is in `pgcrypto` or `pgcontrib`. PG 13+ has `gen_random_uuid()` without extensions? No, it usually requires `pgcrypto`. To ensure this runs out of the box on standard Postgres, I should probably use `SERIAL` for non-UUID tables and UUID for specified ones.
    *   **Correction:** The prompt explicitly asks for `id uuid pk` for products, customers, orders. For others, it just says `id`. I will use `BIGSERIAL` (or `IDENTITY`) for child tables to keep them efficient, as mixing UUIDs everywhere can hurt performance on large junction tables like `order_items`.
    *   **Enums:** Create explicit ENUM types for status fields (`product_status`, `order_status`, `address_type`). This enforces data integrity.
    *   **Indexes:** Add indexes on FKs, search columns (slug, email), and sorting columns (created_at).
    *   **Triggers:** Implement automatic `updated_at` triggers? The prompt asks for the schema. I will include the trigger functions to make it "production-ready" as per the persona instructions ("skilled developer... production-ready content"). However, adding PL/pgSQL for triggers makes the SQL longer. A common pattern is a simple function and trigger. I'll add them because `updated_at` was requested in multiple tables.
    *   **Comments:** Add `COMMENT ON TABLE`, `COMMENT ON COLUMN` as requested ("Comments").
    *   **Constraints:** Foreign keys, Unique constraints on slugs, emails, SKUs. Check constraints for prices (>= 0).

3.  **Drafting the Schema:**

    *   **Extensions:** Need to ensure `uuid-ossp` or similar is handled? I'll use standard `UUID` type and let the user handle generation, OR assume `pgcrypto`. To be most robust in a single SQL file without external deps, I might skip the default value for UUIDs or comment it. Actually, PG 10+ allows extensions. I will write the DDL to create types first.
    *   **Tables:**
        *   `product_status` ENUM.
        *   `order_status` ENUM.
        *   `address_type` ENUM.
        *   `categories`: Recursive structure (parent_id).
        *   `products`: status using enum, slug unique.
        *   `variants`: linked to product, price check >= 0.
        *   `customers`: email unique.
        *   `addresses`: link to customer, one default per customer constraint? A CHECK constraint on is_default isn't possible across rows easily without triggers. I'll add a comment about ensuring only one default via app or trigger logic.
        *   `orders`: total calculation check (subtotal + tax + shipping = total). FKs to customers and statuses.
        *   `order_items`: FK to variants, quantity > 0.
        *   `shipping_tracking`: FK to orders.

    *   **Indexes:**
        *   UUID PKs: GIN/GIST not needed, BTREE is default.
        *   Slugs: BTREE with UNIQUE constraint (which creates index).
        *   Email: BTREE UNIQUE.
        *   FKs: BTREE on foreign keys to speed up joins.
        *   Status: BTREE for filtering.

    *   **Triggers:** I'll include a standard `updated_at` trigger function and attach it to the relevant tables (`products`, `orders`, `customers`). This adds value as "production-ready".

4.  **Refining Constraints & Types:**
    *   `price`: `NUMERIC(10,2)`. Check constraint for >= 0.
    *   `inventory_count`: INT, check >= 0.
    *   `created_at`/`updated_at`: TIMESTAMPTZ.

5.  **Final Review against Constraints:**
    *   No meta-commentary.
    *   Output ONLY the requested content (SQL).
    *   Include comments.
    *   Proper indexes.

6.  **Writing the SQL:**
    *   Start with Types/Enums.
    *   Create Tables in dependency order (Categories first, then Products/Variants, Customers, Addresses, Orders, OrderItems, Tracking).
    *   Add Indexes.
    *   Add Triggers for `updated_at`.
    *   Add Comments.

    *Self-Correction on UUID Defaults:* Since I cannot guarantee the extension is installed in the user's environment without erroring if they run it fresh, I will define the column as `UUID` but leave the default generation to application logic or note it. However, for a "complete schema", adding the trigger to generate UUIDs automatically if null is common practice in Postgres DDL files. But that requires `uuid-ossp`. I'll assume standard modern Postgres environment where extensions are managed separately or just write the table definition without the default generation function to avoid dependency errors, but I will add a comment about it. *Better approach:* Use `BIGSERIAL` for internal IDs (variants, addresses, items) as per common optimization, and strictly follow "id uuid pk" only where requested (`products`, `customers`, `orders`). For `product_variants`, prompt says `id, product_id fk`. It doesn't specify UUID. I will use `BIGSERIAL` there for performance.
    *Wait, Prompt:* "products (id uuid pk...), customers (id uuid pk...), orders (id uuid pk...)".
    *Prompt:* "product_variants (id...)", "addresses (id...)", etc. No type specified for these IDs. I will use `BIGSERIAL` or `IDENTITY` to avoid extension dependencies and ensure performance on high-volume tables like order_items.

    *Updated Plan:*
    1. Create Enums.
    2. Create Tables with specified types (UUID for main entities).
    3. Add Constraints (FK, Check, Unique).
    4. Add Indexes.
    5. Add Comments.
    6. Add `updated_at` triggers (functions + triggers) because "production-ready" implies maintaining audit fields automatically.

7.  **Final Polish:** Ensure syntax is valid PostgreSQL. Use `TIMESTAMPTZ`. Ensure JSONB usage for attributes.

    *Wait, one detail:* "shipping_tracking". Prompt says "status". I should probably make this an ENUM or check constraints to keep it clean. I'll use a simple VARCHAR or a separate tracking_status enum. Let's use VARCHAR with CHECK constraint for flexibility, or just TEXT. Actually, ENUM is better for data integrity. I will create `shipping_tracking_status` enum.

    *Let's check the prompt requirements again:* "Output ONLY the requested content". No markdown headers explaining the SQL, just the SQL code block? Usually "Write a complete PostgreSQL schema" implies the code itself. I will wrap it in a markdown code block for readability as is standard for code output, but no conversational text outside.

    *Wait, System Instruction:* "Output ONLY the requested content, no meta-commentary."
    This means I should not write "Here is the SQL:" or "Explanation:". Just the SQL.

    *Dependencies:* `gen_random_uuid()` requires `pgcrypto`. To be truly standalone without errors on a clean DB, I will use `DEFAULT gen_random_uuid()` but note that it requires the extension in comments, OR just omit the default and let the app handle it. Standard schema often omits UUID generation defaults to avoid version/extension conflicts unless explicitly managing extensions. However, "production-ready" usually includes these helpers. I'll include a comment about the extension requirement if I use `gen_random_uuid()`. Or I can define a function that uses `uuid_generate_v4()` from `pgcrypto` or just leave it as `DEFAULT NULL` and let the app set it? No, PKs shouldn't be null.
    *Decision:* I will rely on standard Postgres 13+ behavior where possible. Actually, to avoid extension errors in a schema file that might run on PG < 10 or without extensions, I will define the columns as `UUID` but not set a `DEFAULT` function inside the CREATE TABLE statement, instead leaving it for the application layer OR assume `uuid-ossp` is installed (standard for UUID).
    *Better Decision:* I will use `DEFAULT gen_random_uuid()` because it's the most robust assumption for modern PG dev. If it fails, it indicates missing extension. But wait, `gen_random_uuid()` is in `pgcrypto`. The standard