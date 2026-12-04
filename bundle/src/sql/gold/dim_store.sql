-- Gold: dim_store
-- Stores enriched with data from the HR system: the name of the store manager and the
-- number of employees (LEFT JOINs, so a store without HR data would still be kept).
--
-- Plain SQL variant – materialization: TABLE, full rebuild (CREATE OR REPLACE TABLE … AS).
--   Dashboards read the dimensions all the time, so they are stored as tables. They are
--   small, so rebuilding them completely is the simplest way to keep them correct.

USE CATALOG IDENTIFIER(:catalog);   -- :catalog is a parameter of the job

CREATE OR REPLACE TABLE gold.dim_store_sql
COMMENT 'Store dimension: five cafés in German cities and the online shop, incl. manager and head count.'
AS
WITH staff AS (
    SELECT store_id, COUNT(*) AS num_employees
    FROM silver.employee_sql
    WHERE store_id IS NOT NULL
    GROUP BY store_id
)
SELECT
    s.store_id                         AS store_key,
    s.store_name,
    s.store_type,
    s.city,
    s.neighborhood_or_channel,
    s.is_online,
    s.opened_on,
    s.store_area_sqm,
    s.seating_capacity,
    COALESCE(st.num_employees, 0)      AS num_employees,
    m.full_name                        AS store_manager,
    s.country_name,
    s.country_iso2,
    s.country_iso3,
    s.state_province,
    s.state_iso2,
    s.county_district,
    s.postal_code,
    s.latitude,
    s.longitude
FROM silver.store_sql AS s
LEFT JOIN silver.employee_sql AS m
    ON s.manager_employee_id = m.employee_id
LEFT JOIN staff AS st
    ON s.store_id = st.store_id;
