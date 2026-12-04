-- Gold: fact_coffee_sales
-- One row per order line. Brings together lines, orders, products, customers and prices:
--   * customer: café orders are linked through the loyalty card, online orders through the
--     web account. Orders without a known customer get the "Guest" member -1 (COALESCE).
--   * cost of goods: taken from the price row that was valid on the order date (range join).
--   * VAT: depends on the product (19 % standard, 7 % reduced for coffee beans).
--
-- dbt variant – materialization: incremental (MERGE), the same three steps as the plain SQL file:
--   1. The model contract in _gold.yml defines the table: column types, NOT NULL and the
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
        unique_key=['order_id', 'order_line_no'],
        target_alias='t',
        source_alias='s',
        matched_condition=[
            't.date_key          IS DISTINCT FROM s.date_key',
            't.store_key         IS DISTINCT FROM s.store_key',
            't.product_key       IS DISTINCT FROM s.product_key',
            't.customer_key      IS DISTINCT FROM s.customer_key',
            't.sales_channel     IS DISTINCT FROM s.sales_channel',
            't.payment_method    IS DISTINCT FROM s.payment_method',
            't.quantity_sold     IS DISTINCT FROM s.quantity_sold',
            't.gross_revenue_eur IS DISTINCT FROM s.gross_revenue_eur',
            't.net_revenue_eur   IS DISTINCT FROM s.net_revenue_eur',
            't.vat_eur           IS DISTINCT FROM s.vat_eur',
            't.discount_eur      IS DISTINCT FROM s.discount_eur',
            't.cost_of_goods_eur IS DISTINCT FROM s.cost_of_goods_eur'
        ] | join(' OR '),
        not_matched_by_source_action='delete',
        auto_liquid_cluster=true,
        on_schema_change='fail'
    )
}}

WITH web_customer AS (
    SELECT web_account_id, customer_id
    FROM {{ ref('customer') }}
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
    FROM {{ ref('sales_order_line') }} AS l
    INNER JOIN {{ ref('sales_order') }} AS o
        ON l.order_id = o.order_id
    INNER JOIN {{ ref('product') }} AS p
        ON l.product_id = p.product_id
    LEFT JOIN {{ ref('loyalty_card') }} AS lc
        ON o.loyalty_card_no = lc.card_no
    LEFT JOIN web_customer AS wc
        ON o.web_account_id = wc.web_account_id
    LEFT JOIN {{ ref('product_price') }} AS pp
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
