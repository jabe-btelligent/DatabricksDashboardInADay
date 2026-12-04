# Sunny Bay – dbt variant

The Sunny Bay model as a **dbt Core 2** project. It builds the same tables as the pipeline in `../transformations/`, with the suffix `_dbt` (e.g. `silver.sales_order_dbt`), and uses the same materializations as the plain SQL variant in `../sql/`.

| File / folder | What it does |
|---|---|
| `models/{bronze,silver,gold}/*.sql` | One model per object, with the same file names as the pipeline. Each model is just the `SELECT`; table names are replaced by `{{ ref('…') }}`. |
| `models/*/_<layer>.yml` | Descriptions (written as table comments), data tests, the contracts of the incremental models and a unit test. |
| `dbt_project.yml` | The default materialization and schema of each folder. |
| `macros/` | Two naming rules: the folder name is the schema, and every object gets the suffix `_dbt`. |
| `tests/` | Data tests written as SQL. A test returns the violating rows. |
| `profiles.yml` | The connection used by the job. |

## How it runs

The job *Sunny Bay Germany - dbt Variant* (`../../resources/dbt_job.yml`) runs a single command, `dbt build`. dbt works out the order from the `ref()` calls, builds each model and runs its tests right after it. A failing test stops everything downstream.

| Materialization | Models | Where it is set |
|---|---|---|
| `table` | bronze, `silver/customer`, gold dimensions | `dbt_project.yml`; config block in `customer.sql` |
| `view` | silver master data | `dbt_project.yml` |
| `incremental` (`merge`) | `sales_order`, `sales_order_line`, `fact_coffee_sales` | config block in the model, contract in `_<layer>.yml` |

## Run it from your laptop (optional)

```bash
pip install dbt-oss==2.0.15
export DBT_HOST=<your-workspace>.cloud.databricks.com
export DBT_ACCESS_TOKEN=<personal access token>
dbt build --profiles-dir . --vars '{warehouse_id: <SQL warehouse id>}'
```

Useful commands:

- `dbt compile` shows the SQL that dbt sends.
- `dbt test --select fact_coffee_sales` runs the tests of one model.
- `dbt docs generate` builds the lineage documentation.
