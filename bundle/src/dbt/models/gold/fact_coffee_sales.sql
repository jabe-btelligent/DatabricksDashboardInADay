{{
    config(
        materialized='incremental',
        incremental_strategy='merge',
        unique_key=['order_id', 'order_line_no'],
        target_alias='t',
        source_alias='s',
        auto_liquid_cluster=true,
        on_schema_change='fail'
    )
}}

WITH orders AS (
    SELECT *
    FROM {{ ref('sales_order') }}
    {% if is_incremental() %}
    -- incremental runs: only the orders of the last 3 days
    WHERE order_date >= DATE_SUB(CURRENT_DATE(), 3)
    {% endif %}
),
customer AS (
    SELECT *
    FROM {{ ref('customer') }}
),
sales_order_line AS (
    SELECT *
    FROM {{ ref('sales_order_line') }}
),
product AS (
    SELECT *
    FROM {{ ref('product') }}
),
loyalty_card AS (
    SELECT *
    FROM {{ ref('loyalty_card') }}
),
product_price AS (
    SELECT *
    FROM {{ ref('product_price') }}
),
web_customer AS (
    SELECT web_account_id, customer_id
    FROM customer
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
    FROM sales_order_line AS l
    INNER JOIN orders AS o
        ON l.order_id = o.order_id
    INNER JOIN product AS p
        ON l.product_id = p.product_id
    LEFT JOIN loyalty_card AS lc
        ON o.loyalty_card_no = lc.card_no
    LEFT JOIN web_customer AS wc
        ON o.web_account_id = wc.web_account_id
    LEFT JOIN product_price AS pp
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
FROM lines
