-- Silver: employee (business object)
-- Employees with their manager (manager_id). Together they form the org chart.
--
-- dbt variant – materialization: view (default of the silver folder in dbt_project.yml).
--   Small master data: a view stores nothing and is always up to date.

WITH hr_employees AS (
    SELECT *
    FROM {{ ref('hr_employees') }}
)
SELECT
    CAST(employee_id AS INT)            AS employee_id,
    first_name,
    last_name,
    CONCAT_WS(' ', first_name, last_name) AS full_name,
    job_title,
    CAST(store_id AS INT)               AS store_id,
    CAST(manager_id AS INT)             AS manager_id,
    CAST(hired_on AS DATE)              AS hired_on
FROM hr_employees
