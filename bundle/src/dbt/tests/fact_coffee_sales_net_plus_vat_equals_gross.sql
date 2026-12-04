-- Fact: net revenue + VAT = gross revenue on every order line.
SELECT order_id, order_line_no, gross_revenue_eur, net_revenue_eur, vat_eur
FROM {{ ref('fact_coffee_sales') }}
WHERE net_revenue_eur + vat_eur <> gross_revenue_eur
