-- Silver: public_holiday (reference data)
-- German public holidays that apply in all federal states. The cafés are closed on these days.
--
-- dbt variant – materialization: view (default of the silver folder in dbt_project.yml).
--   Small master data: a view stores nothing and is always up to date.

WITH ref_public_holidays AS (
    SELECT *
    FROM {{ ref('ref_public_holidays') }}
)
SELECT
    CAST(holiday_date AS DATE) AS holiday_date,
    holiday_name
FROM ref_public_holidays
