-- Silver: public_holiday (reference data)
-- German public holidays that apply in all federal states. The cafés are closed on these days.
--
-- Plain SQL variant – materialization: VIEW.
--   Small master data: a view stores nothing and is always up to date. Its query runs every
--   time the view is read, which is cheap for a few hundred rows.

USE CATALOG IDENTIFIER(:catalog);   -- :catalog is a parameter of the job

CREATE OR REPLACE VIEW silver.public_holiday_sql
COMMENT 'German public holidays valid in all federal states (Bundesländer). Cafés are closed on these days.'
AS
SELECT
    CAST(holiday_date AS DATE) AS holiday_date,
    holiday_name
FROM bronze.ref_public_holidays_sql;
