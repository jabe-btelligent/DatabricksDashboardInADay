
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
        auto_liquid_cluster=true,
        on_schema_change='fail'
    )
}}

WITH orders AS (
    SELECT order_id
    FROM {{ ref('sales_order') }}
    {% if is_incremental() %}
    -- incremental runs: only the orders of the last 3 days (see the comment above)
    WHERE order_date >= DATE_SUB(CURRENT_DATE(), 3)
    {% endif %}
),
pos_transaction_lines AS (
    SELECT *
    FROM {{ ref('pos_transaction_lines') }}
),
web_orders AS (
    SELECT *
    FROM {{ ref('web_orders') }}
),
product AS (
    SELECT *
    FROM {{ ref('product') }}
),
pos_lines AS (
    SELECT
        transaction_id                       AS order_id,
        CAST(line_no AS INT)                 AS line_no,
        sku,
        CAST(quantity AS INT)                AS quantity,
        CAST(unit_price AS DECIMAL(10, 2))   AS unit_price_eur,
        CAST(discount_amount AS DECIMAL(10, 2)) AS discount_eur
    FROM pos_transaction_lines
),
web_items AS (
    SELECT
        order_id,
        POSEXPLODE(items) AS (item_pos, item)
    FROM web_orders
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
LEFT SEMI JOIN orders AS o
    ON l.order_id = o.order_id
INNER JOIN product AS p
    ON l.sku = p.sku
