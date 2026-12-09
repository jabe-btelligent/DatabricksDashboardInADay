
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
        auto_liquid_cluster=true,
        on_schema_change='fail'
    )
}}

WITH pos_transactions AS (
    SELECT *
    FROM {{ ref('pos_transactions') }}
),
web_orders AS (
    SELECT *
    FROM {{ ref('web_orders') }}
),
pos AS (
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
    FROM pos_transactions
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
    FROM web_orders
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
{% if is_incremental() %}
-- incremental runs: only the orders of the last 3 days (see the comment above)
WHERE CAST(order_ts AS DATE) >= DATE_SUB(CURRENT_DATE(), 3)
{% endif %}
