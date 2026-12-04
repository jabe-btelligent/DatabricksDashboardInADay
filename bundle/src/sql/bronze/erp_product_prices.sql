-- Bronze: ERP – erp_product_prices
-- Ingests the raw files from the Volume as-is.
-- Only lineage columns are added; all cleaning happens in the silver layer.
--
-- Plain SQL variant – materialization: TABLE, full snapshot (CREATE OR REPLACE TABLE … AS).
--   The source system delivers a complete extract on every run, so the table is simply
--   replaced. (The pipeline uses a streaming table that the setup job fully refreshes.)
--   For an append-only feed you would load only the new files with COPY INTO instead.
--   :raw_path is the folder with the raw files, e.g. /Volumes/sunny_bay_germany/bronze/raw/

USE CATALOG IDENTIFIER(:catalog);   -- :catalog is a parameter of the job

CREATE OR REPLACE TABLE bronze.erp_product_prices_sql
COMMENT 'Raw product price history: each row is valid from valid_from until the next price change.'
AS
SELECT
    *,
    _metadata.file_path AS _source_file,
    current_timestamp() AS _ingested_at
FROM read_files(
    :raw_path || 'erp_product_prices/',
    format => 'csv',
    header => true
);
