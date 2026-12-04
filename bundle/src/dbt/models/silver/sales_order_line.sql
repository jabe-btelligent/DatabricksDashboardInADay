-- Silver: sales_order_line (business object)
-- One row per product on an order, from BOTH sales channels:
--   * POS receipt lines are already one row per product
--   * web orders store their items as an ARRAY inside the order -> POSEXPLODE turns every
--     array element into its own row (and gives us the position for the line number)
-- Lines are only kept when the order is a completed order (LEFT SEMI JOIN) and the SKU is a
-- known product (INNER JOIN). Missing discounts are set to 0 (COALESCE).
--
-- dbt variant – materialization: incremental (MERGE), the same three steps as the plain SQL file:
--   1. The model contract in _silver.yml defines the table: column types, NOT NULL and the
--      (informational) primary key; the config below adds automatic liquid clustering.
--   2. dbt runs the SELECT below into a temporary view – the same query as in the pipeline.
--   3. dbt generates the MERGE from the config: unique_key is the ON condition, matched_condition
--      updates only changed rows, not_matched_by_source_action deletes rows that disappeared.
--   There is no is_incremental() filter: the source is a full extract, so the query always
--   returns the complete result and MERGE works out the differences.

{{
    config(
        materialized='incremental',
        incremental_strategy='merge',
        unique_key=['order_id', 'line_no'],
        target_alias='t',
        source_alias='s',
        matched_condition=[
            't.product_id     IS DISTINCT FROM s.product_id',
            't.sku            IS DISTINCT FROM s.sku',
            't.quantity       IS DISTINCT FROM s.quantity',
            't.unit_price_eur IS DISTINCT FROM s.unit_price_eur',
            't.discount_eur   IS DISTINCT FROM s.discount_eur'
        ] | join(' OR '),
        not_matched_by_source_action='delete',
        auto_liquid_cluster=true,
        on_schema_change='fail'
    )
}}

WITH pos_lines AS (
    SELECT
        transaction_id                       AS order_id,
        CAST(line_no AS INT)                 AS line_no,
        sku,
        CAST(quantity AS INT)                AS quantity,
        CAST(unit_price AS DECIMAL(10, 2))   AS unit_price_eur,
        CAST(discount_amount AS DECIMAL(10, 2)) AS discount_eur
    FROM {{ ref('pos_transaction_lines') }}
),
web_items AS (
    SELECT
        order_id,
        POSEXPLODE(items) AS (item_pos, item)
    FROM {{ ref('web_orders') }}
),
web_lines AS (
    SELECT
        order_id,
        item_pos + 1                         AS line_no,
        item.sku                             AS sku,
        CAST(item.qty AS INT)                AS quantity,
        CAST(item.unit_price AS DECIMAL(10, 2)) AS unit_price_eur,
        CAST(item.discount AS DECIMAL(10, 2)) AS discount_eur
    FROM web_items
),
all_lines AS (
    SELECT * FROM pos_lines
    UNION ALL
    SELECT * FROM web_lines
)
SELECT
    l.order_id,
    l.line_no,
    p.product_id,
    l.sku,
    l.quantity,
    l.unit_price_eur,
    COALESCE(l.discount_eur, 0)              AS discount_eur
FROM all_lines AS l
LEFT SEMI JOIN {{ ref('sales_order') }} AS o
    ON l.order_id = o.order_id
INNER JOIN {{ ref('product') }} AS p
    ON l.sku = p.sku
