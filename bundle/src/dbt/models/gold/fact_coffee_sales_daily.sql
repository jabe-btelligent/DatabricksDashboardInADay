
{{
    config(
        materialized='incremental',
        incremental_strategy='replace_where',
        incremental_predicates=["date_key >= CAST(DATE_FORMAT(DATE_SUB(CURRENT_DATE(), 3), 'yyyyMMdd') AS INT)"],
        auto_liquid_cluster=true,
        on_schema_change='fail'
    )
}}

WITH fact_coffee_sales AS (
    SELECT *
    FROM {{ ref('fact_coffee_sales') }}
),
dim_date AS (
    SELECT *
    FROM {{ ref('dim_date') }}
),
dim_store AS (
    SELECT *
    FROM {{ ref('dim_store') }}
),
dim_product AS (
    SELECT *
    FROM {{ ref('dim_product') }}
),
sales_period AS (
    -- first and last day with sales (always over all sales, also in incremental runs)
    SELECT MIN(date_key) AS first_date_key, MAX(date_key) AS last_date_key
    FROM fact_coffee_sales
),
days AS (
    SELECT d.date_key, d.date, d.is_public_holiday
    FROM dim_date AS d
    INNER JOIN sales_period AS sp
        ON d.date_key BETWEEN sp.first_date_key AND sp.last_date_key
    {% if is_incremental() %}
    -- incremental runs: only the last 3 days (see the comment above)
    WHERE d.date_key >= CAST(DATE_FORMAT(DATE_SUB(CURRENT_DATE(), 3), 'yyyyMMdd') AS INT)
    {% endif %}
),
store_categories AS (
    -- the range of every store: cafés sell the in-store products, the online shop the online
    -- ones; a category is offered from the launch of its first product in the range
    SELECT
        s.store_key,
        s.opened_on,
        s.is_online,
        CASE WHEN s.is_online THEN 'Online' ELSE 'In-store' END AS sales_channel,
        p.product_category,
        MIN(p.launched_on)                                      AS first_launched_on
    FROM dim_store AS s
    INNER JOIN dim_product AS p
        ON (s.is_online AND p.available_online)
        OR (NOT s.is_online AND p.available_in_store)
    WHERE p.product_status = 'Active'
    GROUP BY s.store_key, s.opened_on, s.is_online, p.product_category
),
coverage AS (
    -- every day x every category a store offers on that day (Kimball: factless coverage table)
    SELECT d.date_key, sc.store_key, sc.product_category, sc.sales_channel
    FROM days AS d
    INNER JOIN store_categories AS sc
        ON  d.date >= sc.opened_on
        AND d.date >= sc.first_launched_on
        AND (sc.is_online OR NOT d.is_public_holiday)   -- cafés are closed on public holidays
),
daily_sales AS (
    SELECT
        f.date_key,
        f.store_key,
        p.product_category,
        f.sales_channel,
        COUNT(*)                 AS order_line_count,
        SUM(f.quantity_sold)     AS quantity_sold,
        SUM(f.gross_revenue_eur) AS gross_revenue_eur,
        SUM(f.net_revenue_eur)   AS net_revenue_eur,
        SUM(f.vat_eur)           AS vat_eur,
        SUM(f.discount_eur)      AS discount_eur,
        SUM(f.cost_of_goods_eur) AS cost_of_goods_eur
    FROM fact_coffee_sales AS f
    INNER JOIN dim_product AS p
        ON f.product_key = p.product_key
    {% if is_incremental() %}
    -- incremental runs: only the sales of the last 3 days (see the comment above)
    WHERE f.date_key >= CAST(DATE_FORMAT(DATE_SUB(CURRENT_DATE(), 3), 'yyyyMMdd') AS INT)
    {% endif %}
    GROUP BY f.date_key, f.store_key, p.product_category, f.sales_channel
),
all_rows AS (
    -- the coverage plus every combination with sales (UNION removes the duplicates)
    SELECT date_key, store_key, product_category, sales_channel FROM coverage
    UNION
    SELECT date_key, store_key, product_category, sales_channel FROM daily_sales
)
SELECT
    r.date_key,
    r.store_key,
    r.product_category,
    r.sales_channel,
    COALESCE(ds.order_line_count, 0)  AS order_line_count,
    COALESCE(ds.quantity_sold, 0)     AS quantity_sold,
    COALESCE(ds.gross_revenue_eur, 0) AS gross_revenue_eur,
    COALESCE(ds.net_revenue_eur, 0)   AS net_revenue_eur,
    COALESCE(ds.vat_eur, 0)           AS vat_eur,
    COALESCE(ds.discount_eur, 0)      AS discount_eur,
    COALESCE(ds.cost_of_goods_eur, 0) AS cost_of_goods_eur
FROM all_rows AS r
LEFT JOIN daily_sales AS ds
    ON  r.date_key = ds.date_key
    AND r.store_key = ds.store_key
    AND r.product_category = ds.product_category
    AND r.sales_channel = ds.sales_channel
