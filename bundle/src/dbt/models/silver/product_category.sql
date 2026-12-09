-- Silver: product_category (business object)
-- The product category tree (root -> category -> subcategory), still in parent/child form.
--
-- dbt variant – materialization: view (default of the silver folder in dbt_project.yml).
--   Small master data: a view stores nothing and is always up to date.

WITH erp_product_categories AS (
    SELECT *
    FROM {{ ref('erp_product_categories') }}
)
SELECT
    CAST(category_id AS INT)        AS category_id,
    CAST(parent_category_id AS INT) AS parent_category_id,
    category_name
FROM erp_product_categories
