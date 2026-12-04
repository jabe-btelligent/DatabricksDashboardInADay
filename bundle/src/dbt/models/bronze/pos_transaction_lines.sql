-- Bronze: POS (café cash registers) – pos_transaction_lines
-- Ingests the raw files from the Volume as-is.
-- Only lineage columns are added; all cleaning happens in the silver layer.
--
-- dbt variant – materialization: table, full snapshot (default of the bronze folder in dbt_project.yml).
--   The source system delivers a complete extract on every run, so dbt simply replaces the table.
--   var('raw_path') is the folder with the raw files, e.g. /Volumes/sunny_bay_germany/bronze/raw/

SELECT
    *,
    _metadata.file_path AS _source_file,
    current_timestamp() AS _ingested_at
FROM read_files(
    '{{ var("raw_path") }}pos_transaction_lines/',
    format => 'csv',
    header => true
)
