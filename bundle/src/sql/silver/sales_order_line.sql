-- Silver: sales_order_line (business object)
-- One row per product on an order, from BOTH sales channels:
--   * POS receipt lines are already one row per product
--   * web orders store their items as an ARRAY inside the order -> POSEXPLODE turns every
--     array element into its own row (and gives us the position for the line number)
-- Lines are only kept when the order is a completed order (LEFT SEMI JOIN) and the SKU is a
-- known product (INNER JOIN). Missing discounts are set to 0 (COALESCE).
--
-- Plain SQL variant – materialization: TABLE, updated incrementally with MERGE.
--   1. CREATE TABLE IF NOT EXISTS defines the table once: column types, NOT NULL, an
--      (informational) primary key and automatic liquid clustering (CLUSTER BY AUTO).
--   2. A temporary view holds the new result – the same query as in the pipeline.
--   3. MERGE compares the new result with the table on the primary key and only inserts new
--      rows, updates changed rows and deletes rows that disappeared from the source.
--      A second run on the same data changes nothing – check DESCRIBE HISTORY.

USE CATALOG IDENTIFIER(:catalog);   -- :catalog is a parameter of the job

-- 1. Define the table (only the first run creates it)
CREATE TABLE IF NOT EXISTS silver.sales_order_line_sql (
    order_id        STRING        NOT NULL,
    line_no         INT           NOT NULL,
    product_id      INT,
    sku             STRING,
    quantity        INT,
    unit_price_eur  DECIMAL(10,2),
    discount_eur    DECIMAL(12,2),
    CONSTRAINT sales_order_line_sql_pk PRIMARY KEY (order_id, line_no)
)
COMMENT 'Order lines of all channels (café receipt lines and exploded web order items), one row per product and order.'
CLUSTER BY AUTO;    -- automatic liquid clustering: Databricks picks the clustering keys

-- 2. The new result: the same query as in the pipeline
CREATE OR REPLACE TEMPORARY VIEW sales_order_line_new
AS
WITH pos_lines AS (
    SELECT
        transaction_id                       AS order_id,
        CAST(line_no AS INT)                 AS line_no,
        sku,
        CAST(quantity AS INT)                AS quantity,
        CAST(unit_price AS DECIMAL(10, 2))   AS unit_price_eur,
        CAST(discount_amount AS DECIMAL(10, 2)) AS discount_eur
    FROM bronze.pos_transaction_lines_sql
),
web_items AS (
    SELECT
        order_id,
        POSEXPLODE(items) AS (item_pos, item)
    FROM bronze.web_orders_sql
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
LEFT SEMI JOIN silver.sales_order_sql AS o
    ON l.order_id = o.order_id
INNER JOIN silver.product_sql AS p
    ON l.sku = p.sku;

-- 3. Apply only the differences to the table
MERGE INTO silver.sales_order_line_sql AS t
USING sales_order_line_new AS s
    ON  t.order_id = s.order_id
    AND t.line_no = s.line_no
WHEN MATCHED AND (
        t.product_id IS DISTINCT FROM s.product_id
     OR t.sku IS DISTINCT FROM s.sku
     OR t.quantity IS DISTINCT FROM s.quantity
     OR t.unit_price_eur IS DISTINCT FROM s.unit_price_eur
     OR t.discount_eur IS DISTINCT FROM s.discount_eur
) THEN UPDATE SET *
WHEN NOT MATCHED THEN INSERT *
WHEN NOT MATCHED BY SOURCE THEN DELETE;
