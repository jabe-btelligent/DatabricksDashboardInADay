-- Fact: one row per order line (the primary key order_id + order_line_no is unique).
-- A data test returns the violating rows – dbt build fails if there are any.
SELECT order_id, order_line_no, COUNT(*) AS row_count
FROM {{ ref('fact_coffee_sales') }}
GROUP BY order_id, order_line_no
HAVING COUNT(*) > 1
