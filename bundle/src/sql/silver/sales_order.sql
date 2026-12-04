-- Silver: sales_order (business object)
-- One row per completed order from BOTH sales channels:
--   * café receipts from the POS system   (voided receipts are removed)
--   * online orders from the web shop     (cancelled orders are removed)
-- The two sources have different structures and codes, so we map them to one common
-- shape and stack them with UNION ALL.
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
CREATE TABLE IF NOT EXISTS silver.sales_order_sql (
    order_id         STRING    NOT NULL,
    sales_channel    STRING,
    store_id         INT,
    order_ts         TIMESTAMP,
    order_date       DATE,
    loyalty_card_no  STRING,
    web_account_id   INT,
    payment_method   STRING,
    cashier_id       INT,
    voucher_code     STRING,
    ship_to_city     STRING,
    CONSTRAINT sales_order_sql_pk PRIMARY KEY (order_id)
)
COMMENT 'Completed sales orders of all channels (café receipts and online orders), one row per order.'
CLUSTER BY AUTO;    -- automatic liquid clustering: Databricks picks the clustering keys

-- 2. The new result: the same query as in the pipeline
CREATE OR REPLACE TEMPORARY VIEW sales_order_new
AS
WITH pos AS (
    SELECT
        transaction_id                                  AS order_id,
        'In-store'                                      AS sales_channel,
        CAST(store_id AS INT)                           AS store_id,
        CAST(transaction_ts AS TIMESTAMP)               AS order_ts,
        loyalty_card_no,
        CAST(NULL AS INT)                               AS web_account_id,
        DECODE(payment_code, 'B', 'Cash', 'G', 'Girocard', 'K', 'Credit Card', 'M', 'Mobile Payment', 'Unknown')
                                                        AS payment_method,
        CAST(cashier_id AS INT)                         AS cashier_id,
        CAST(NULL AS STRING)                            AS voucher_code,
        CAST(NULL AS STRING)                            AS ship_to_city
    FROM bronze.pos_transactions_sql
    WHERE status_code = 'C'                 -- C = completed, V = voided
),
web AS (
    SELECT
        order_id,
        'Online'                                        AS sales_channel,
        6                                               AS store_id,      -- the online shop
        CAST(order_ts AS TIMESTAMP)                     AS order_ts,
        CAST(NULL AS STRING)                            AS loyalty_card_no,
        CAST(account_id AS INT)                         AS web_account_id,
        DECODE(payment.method, 'paypal', 'PayPal', 'klarna', 'Klarna', 'credit_card', 'Credit Card', 'Unknown')
                                                        AS payment_method,
        CAST(NULL AS INT)                               AS cashier_id,
        voucher_code,
        shipping.city                                   AS ship_to_city
    FROM bronze.web_orders_sql
    WHERE status <> 'cancelled'
),
all_orders AS (
    SELECT * FROM pos
    UNION ALL
    SELECT * FROM web
)
SELECT
    order_id,
    sales_channel,
    store_id,
    order_ts,
    CAST(order_ts AS DATE) AS order_date,
    loyalty_card_no,
    web_account_id,
    payment_method,
    cashier_id,
    voucher_code,
    ship_to_city
FROM all_orders;

-- 3. Apply only the differences to the table
MERGE INTO silver.sales_order_sql AS t
USING sales_order_new AS s
    ON  t.order_id = s.order_id
WHEN MATCHED AND (
        t.sales_channel IS DISTINCT FROM s.sales_channel
     OR t.store_id IS DISTINCT FROM s.store_id
     OR t.order_ts IS DISTINCT FROM s.order_ts
     OR t.order_date IS DISTINCT FROM s.order_date
     OR t.loyalty_card_no IS DISTINCT FROM s.loyalty_card_no
     OR t.web_account_id IS DISTINCT FROM s.web_account_id
     OR t.payment_method IS DISTINCT FROM s.payment_method
     OR t.cashier_id IS DISTINCT FROM s.cashier_id
     OR t.voucher_code IS DISTINCT FROM s.voucher_code
     OR t.ship_to_city IS DISTINCT FROM s.ship_to_city
) THEN UPDATE SET *
WHEN NOT MATCHED THEN INSERT *
WHEN NOT MATCHED BY SOURCE THEN DELETE;
