-- Warning only: the POS system delivers a few receipt lines with a negative quantity. They are
-- reported but do not fail the build (the [SDP] deep dive drops them with an expectation).
{{ config(severity='warn') }}

SELECT order_id, order_line_no, product_key, quantity_sold, gross_revenue_eur
FROM {{ ref('fact_coffee_sales') }}
WHERE quantity_sold <= 0
