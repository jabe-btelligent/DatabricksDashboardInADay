This folder contains all source code of the Sunny Bay Roastery bundle:

- `data/`: Python modules that generate the raw source-system files (POS, webshop, CRM, ERP, HR, reference data) for a rolling 24-month sales window.
- `notebooks/`: Setup notebooks run by the job (generate data, deploy metadata, metric view and Genie agent).
- `transformations/`: The Spark Declarative Pipeline (SQL), one dataset per file:
  - `bronze/`: streaming tables that ingest the raw files from the Volume as-is
  - `silver/`: materialized views that clean and integrate the sources into business objects
  - `gold/`: materialized views that build the star schema (`fact_coffee_sales` + `dim_*`)
- `sql/`: the same model as plain SQL files (objects end in `_sql`), run by the job *Sunny Bay Germany - SQL Variant*.
- `notebook_pipeline/`: the same model as Python notebooks (objects end in `_notebook`), run by the job *Sunny Bay Germany - Notebook Variant*.
- `dbt/`: the same model as a dbt Core 2 project (objects end in `_dbt`), run by the job *Sunny Bay Germany - dbt Variant*.
- `dashboards/`: AI/BI dashboard definitions.

## Getting Started

* By convention, every dataset under `transformations` is in a separate file.
  Read more about the syntax at https://docs.databricks.com/aws/en/ldp/developer/sql-ref.
* Use `Run file` to run and preview a single transformation.
* Use `Run pipeline` to run _all_ transformations in the entire pipeline.
* Use `+ Add` in the file browser to add a new data set definition.

For more tutorials and reference material, see https://docs.databricks.com/aws/en/ldp/.

## Four implementations of the same model

The bronze → silver → gold model is built four times. All four read the same raw files and produce **identical tables** – only the way they are built differs. Open the same object in all four folders to compare, e.g. `silver/sales_order`. The dbt variant also builds one extra table, `gold.fact_coffee_sales_daily_dbt` (daily sales per store and product category, with zero rows for days without sales), to show a periodic snapshot fact table and a second incremental strategy.

| | Spark Declarative Pipeline | Plain SQL | Notebooks | dbt |
|---|---|---|---|---|
| Code | `transformations/` – one file per dataset | `sql/` – one file per object, same file names | `notebook_pipeline/` – four notebooks + `helpers.py` | `dbt/models/` – one `SELECT` per object, same file names, plus YAML |
| Runs as | Pipeline, started by the setup job | Job *Sunny Bay Germany - SQL Variant* (one SQL file task per object, on a SQL warehouse) | Job *Sunny Bay Germany - Notebook Variant* (four notebook tasks, serverless) | Job *Sunny Bay Germany - dbt Variant* (one dbt task: `dbt build`, on a SQL warehouse) |
| Objects | `silver.sales_order` | `silver.sales_order_sql` | `silver.sales_order_notebook` | `silver.sales_order_dbt` |
| Bronze | Streaming tables (`read_files`, full refresh) | Tables, replaced with each snapshot (`CREATE OR REPLACE TABLE … AS SELECT … FROM read_files(…)`) | One loop over a list of sources (`spark.read`) | `table` models (`SELECT … FROM read_files(…)`) |
| Silver | Materialized views | Views (small master data), a table (`customer`), `MERGE` (`sales_order`, `sales_order_line`) | DataFrame functions; `merge_into` for the order tables | Same as plain SQL, as `view`, `table` and `incremental` (`merge`) models |
| Gold | Materialized views | Tables; `MERGE` for `fact_coffee_sales` | `%sql` cells for the dimensions, PySpark + `merge_into` for the fact and `dim_customer` | `table` models; `incremental` (`merge`) for `fact_coffee_sales`; extra daily aggregate `fact_coffee_sales_daily` (`incremental`, `replace_where`) |

Run the three variant jobs **on demand**, after the setup job has generated the raw files. They do not use the `prefix` (an object name taken from a parameter would need `IDENTIFIER(…)` in every SQL statement), so run them once per catalog – e.g. as an instructor demo. The second run of a variant is a good test: its `MERGE` statements change no rows (`DESCRIBE HISTORY gold.fact_coffee_sales_sql`).

To prove that two variants are identical, compare them in both directions – both queries return no rows:

```sql
SELECT * FROM gold.fact_coffee_sales EXCEPT ALL SELECT * FROM gold.fact_coffee_sales_sql;
SELECT * FROM gold.fact_coffee_sales_sql EXCEPT ALL SELECT * FROM gold.fact_coffee_sales;
```

(Bronze tables differ only in the lineage columns `_source_file` and `_ingested_at` – leave them out with `SELECT * EXCEPT (_source_file, _ingested_at)`.)

### Pros and cons

| | Spark Declarative Pipeline | Plain SQL + job | Notebooks + job | dbt + job |
|---|---|---|---|---|
| Style | Declarative: describe *what* each table contains | Declarative per statement, but *you* decide how each object is stored and updated | Imperative: Python code says *how* to build each table | Declarative: a `SELECT` per model, the materialization is a config setting |
| Dependencies | Inferred from the queries – the pipeline graph is always right | Maintained by hand in the job (`depends_on`) – easy to forget one | Order of the notebooks and cells | Inferred from `ref()` – one `dbt build` runs everything in the right order |
| Incremental processing | Built in (streaming tables, incremental refresh of materialized views) | Written by hand (`MERGE`, idempotent re-runs) | Written by hand (`merge_into` helper) | `incremental` models: dbt generates the `MERGE` from the config (`unique_key`, `matched_condition`, …); later runs only read the last 3 days (`is_incremental()` date filter) |
| Data quality | Expectations per row, with metrics in the pipeline UI | No built-in checks | Any check in Python, e.g. `04_quality_checks` fails the job | Data tests in YAML (built-in ones and those of the `dbt_utils` package), run right after each model; contracts check column types |
| Reuse and testing | Each file stands alone | Each file stands alone; repeated patterns (`DECODE`, `QUALIFY`) are copied | Functions in `helpers.py`, unit tests in `tests/` | Macros for shared logic; unit tests on hand-made input rows for the models with tricky logic (`customer`, `fact_coffee_sales`, `dim_customer`, …) |
| Compute | Pipeline (serverless), start-up per update | SQL warehouse – fast start, cheap for SQL | Serverless notebooks, any Python library | SQL warehouse; the dbt task needs a small serverless environment to run the dbt CLI |
| Portability | Databricks pipeline syntax | Standard SQL – closest to other SQL engines | PySpark – runs on any Spark | dbt runs on many warehouses; Databricks-specific SQL and configs stay specific |
| Code review | Small `.sql` diffs | Small `.sql` diffs | `.ipynb` files are JSON – diffs are harder to read | Small `.sql` and `.yml` diffs; `dbt compile` shows the generated SQL |
| Learning curve | Pipeline concepts (streaming tables, materialized views) | Only SQL | Python and PySpark | Jinja, YAML and dbt conventions; one more tool and version to manage |
| Best for | Most data pipelines: least code, lineage and data quality for free | SQL teams that want full control over each object | Complex logic, metadata-driven ingestion, reusable and tested code, exploration | SQL teams that want software-engineering practices (tests, CI, documentation) and may run on several platforms |
