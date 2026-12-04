-- Gold: fact_coffee_sales
-- One row per order line. Brings together lines, orders, products, customers and prices:
--   * customer: café orders are linked through the loyalty card, online orders through the
--     web account. Orders without a known customer get the "Guest" member -1 (COALESCE).
--   * cost of goods: taken from the price row that was valid on the order date (range join).
--   * VAT: depends on the product (19 % standard, 7 % reduced for coffee beans).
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
CREATE TABLE IF NOT EXISTS gold.fact_coffee_sales_sql (
    date_key           INT,
    store_key          INT,
    product_key        INT,
    customer_key       INT,
    order_id           STRING        NOT NULL,
    order_line_no      INT           NOT NULL,
    sales_channel      STRING,
    payment_method     STRING,
    quantity_sold      INT,
    gross_revenue_eur  DECIMAL(23,2),
    net_revenue_eur    DECIMAL(26,2),
    vat_eur            DECIMAL(27,2),
    discount_eur       DECIMAL(12,2),
    cost_of_goods_eur  DECIMAL(22,2),
    CONSTRAINT fact_coffee_sales_sql_pk PRIMARY KEY (order_id, order_line_no)
)
COMMENT 'Sales fact: one row per order line (café receipts and online orders), amounts in EUR.'
CLUSTER BY AUTO;    -- automatic liquid clustering; manual alternative: CLUSTER BY (store_key, date_key)

-- 2. The new result: the same query as in the pipeline
CREATE OR REPLACE TEMPORARY VIEW fact_coffee_sales_new
AS
WITH web_customer AS (
    SELECT web_account_id, customer_id
    FROM silver.customer_sql
    WHERE web_account_id IS NOT NULL
),
lines AS (
    SELECT
        o.order_date,
        o.store_id,
        l.product_id,
        COALESCE(lc.customer_id, wc.customer_id, -1)              AS customer_key,
        o.order_id,
        l.line_no,
        o.sales_channel,
        o.payment_method,
        l.quantity,
        l.discount_eur,
        p.vat_rate,
        pp.cost_of_goods_eur                                      AS unit_cost_eur,
        ROUND(l.quantity * l.unit_price_eur - l.discount_eur, 2) AS gross_revenue_eur
    FROM silver.sales_order_line_sql AS l
    INNER JOIN silver.sales_order_sql AS o
        ON l.order_id = o.order_id
    INNER JOIN silver.product_sql AS p
        ON l.product_id = p.product_id
    LEFT JOIN silver.loyalty_card_sql AS lc
        ON o.loyalty_card_no = lc.card_no
    LEFT JOIN web_customer AS wc
        ON o.web_account_id = wc.web_account_id
    LEFT JOIN silver.product_price_sql AS pp
        ON  l.product_id = pp.product_id
        AND o.order_date BETWEEN pp.valid_from AND COALESCE(pp.valid_to, DATE'9999-12-31')
)
SELECT
    CAST(DATE_FORMAT(order_date, 'yyyyMMdd') AS INT)              AS date_key,
    store_id                                                      AS store_key,
    product_id                                                    AS product_key,
    customer_key,
    order_id,
    line_no                                                       AS order_line_no,
    sales_channel,
    payment_method,
    quantity                                                      AS quantity_sold,
    gross_revenue_eur,
    ROUND(gross_revenue_eur / (1 + vat_rate), 2)                  AS net_revenue_eur,
    gross_revenue_eur - ROUND(gross_revenue_eur / (1 + vat_rate), 2) AS vat_eur,
    discount_eur,
    ROUND(quantity * unit_cost_eur, 2)                            AS cost_of_goods_eur
FROM lines;

-- 3. Apply only the differences to the table
MERGE INTO gold.fact_coffee_sales_sql AS t
USING fact_coffee_sales_new AS s
    ON  t.order_id = s.order_id
    AND t.order_line_no = s.order_line_no
WHEN MATCHED AND (
        t.date_key IS DISTINCT FROM s.date_key
     OR t.store_key IS DISTINCT FROM s.store_key
     OR t.product_key IS DISTINCT FROM s.product_key
     OR t.customer_key IS DISTINCT FROM s.customer_key
     OR t.sales_channel IS DISTINCT FROM s.sales_channel
     OR t.payment_method IS DISTINCT FROM s.payment_method
     OR t.quantity_sold IS DISTINCT FROM s.quantity_sold
     OR t.gross_revenue_eur IS DISTINCT FROM s.gross_revenue_eur
     OR t.net_revenue_eur IS DISTINCT FROM s.net_revenue_eur
     OR t.vat_eur IS DISTINCT FROM s.vat_eur
     OR t.discount_eur IS DISTINCT FROM s.discount_eur
     OR t.cost_of_goods_eur IS DISTINCT FROM s.cost_of_goods_eur
) THEN UPDATE SET *
WHEN NOT MATCHED THEN INSERT *
WHEN NOT MATCHED BY SOURCE THEN DELETE;
