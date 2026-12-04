-- Silver: sales_order (business object)
-- One row per completed order from BOTH sales channels:
--   * café receipts from the POS system   (voided receipts are removed)
--   * online orders from the web shop     (cancelled orders are removed)
-- The two sources have different structures and codes, so we map them to one common
-- shape and stack them with UNION ALL.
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
        unique_key='order_id',
        target_alias='t',
        source_alias='s',
        matched_condition=[
            't.sales_channel   IS DISTINCT FROM s.sales_channel',
            't.store_id        IS DISTINCT FROM s.store_id',
            't.order_ts        IS DISTINCT FROM s.order_ts',
            't.order_date      IS DISTINCT FROM s.order_date',
            't.loyalty_card_no IS DISTINCT FROM s.loyalty_card_no',
            't.web_account_id  IS DISTINCT FROM s.web_account_id',
            't.payment_method  IS DISTINCT FROM s.payment_method',
            't.cashier_id      IS DISTINCT FROM s.cashier_id',
            't.voucher_code    IS DISTINCT FROM s.voucher_code',
            't.ship_to_city    IS DISTINCT FROM s.ship_to_city'
        ] | join(' OR '),
        not_matched_by_source_action='delete',
        auto_liquid_cluster=true,
        on_schema_change='fail'
    )
}}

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
    FROM {{ ref('pos_transactions') }}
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
    FROM {{ ref('web_orders') }}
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
FROM all_orders
