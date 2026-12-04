-- Silver: one row per order line (the primary key order_id + line_no is unique).
SELECT order_id, line_no, COUNT(*) AS row_count
FROM {{ ref('sales_order_line') }}
GROUP BY order_id, line_no
HAVING COUNT(*) > 1
