-- Silver: product_category (business object)
-- The product category tree (root -> category -> subcategory), still in parent/child form.
--
-- Plain SQL variant – materialization: VIEW.
--   Small master data: a view stores nothing and is always up to date. Its query runs every
--   time the view is read, which is cheap for a few hundred rows.

USE CATALOG IDENTIFIER(:catalog);   -- :catalog is a parameter of the job

CREATE OR REPLACE VIEW silver.product_category_sql
COMMENT 'Product category tree in parent/child form (root -> category -> subcategory).'
AS
SELECT
    CAST(category_id AS INT)        AS category_id,
    CAST(parent_category_id AS INT) AS parent_category_id,
    category_name
FROM bronze.erp_product_categories_sql;
