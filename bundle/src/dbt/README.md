# Sunny Bay – dbt variant

The Sunny Bay model as a **dbt Core 2** project. It builds the same tables as the pipeline in `../transformations/`, with the suffix `_dbt` (e.g. `silver.sales_order_dbt`), and uses the same materializations as the plain SQL variant in `../sql/`. One table exists only here: `gold.fact_coffee_sales_daily_dbt`, the daily sales per store and product category – a dense periodic snapshot (Kimball): every day has a row for every category a store offers, with zeros on days without sales. Which rows exist follows Kimball's factless coverage table: every sale that might happen (store × category × day the store is open) – cafés are closed on public holidays and get no rows then.

| File / folder | What it does |
|---|---|
| `models/{bronze,silver,gold}/*.sql` | One model per object, with the same file names as the pipeline. Each model is just the `SELECT`. It starts with *import CTEs* (dbt best practice): one CTE per model it reads, named after that model (`product AS (SELECT * FROM {{ ref('product') }})`), so you see all inputs at a glance. The rest of the query is the pipeline's query and reads these CTEs instead of the tables. |
| `models/*/_<model>.yml` | One YAML file per model, next to it (`_sales_order.yml` belongs to `sales_order.sql`): the description (written as table comment), data tests, the contract of an incremental model. A data test returns the violating rows. Checks across several columns use the tests of the `dbt_utils` package (`expression_is_true`, `unique_combination_of_columns`). |
| `models/*/_<model>_unit_tests.yml` | The unit tests of a model, if it has any (e.g. `_sales_order_line_unit_tests.yml`): hand-made input rows and the rows the model must return for them (see below). |
| `dbt_project.yml` | The default materialization and schema of each folder. |
| `macros/` | Two naming rules: the folder name is the schema, and every object gets the suffix `_dbt`. |
| `packages.yml`, `package-lock.yml` | The packages the project uses (`dbt_utils`) and their pinned version. `dbt deps` installs them into `dbt_packages/`. |
| `deployment/profiles.yml` | The connection used by the job (`profiles_directory: deployment`): host and token come from environment variables, catalog and SQL warehouse from `--vars`. |
| `profiles.yml` | Your own local connection (optional, not in git – see below). |

## How it runs

The job *Sunny Bay Germany - dbt Variant* (`../../resources/dbt_job.yml`) runs two commands: `dbt deps` installs the packages, then `dbt build --exclude-resource-type unit_test` builds the models. dbt works out the order from the `ref()` calls, builds each model and runs its data tests right after it. A failing test stops everything downstream. The unit tests are left out – they check the logic, not the data, so you run them while developing (see below).

| Materialization | Models | Where it is set |
|---|---|---|
| `table` | bronze, `silver/customer`, gold dimensions | `dbt_project.yml`; config block in `customer.sql` |
| `view` | silver master data | `dbt_project.yml` |
| `incremental` (`merge`) | `sales_order`, `sales_order_line`, `fact_coffee_sales` | config block in the model, contract in `_<model>.yml` |
| `incremental` (`replace_where`) | `fact_coffee_sales_daily` | config block in the model, contract in `_<model>.yml` |

## Incremental runs

The first run of an incremental model (and every run with `--full-refresh`) reads all orders and creates the table. Later runs only read the orders of the last 3 days – the `{% if is_incremental() %}` filter in the model, from `DATE_SUB(CURRENT_DATE(), 3)` on. To reprocess a longer period, run `dbt build --full-refresh`.

| Model | Date filter | Old rows stay because … |
|---|---|---|
| `sales_order` | `order_ts` of the orders | the `MERGE` does not delete at all. Orders that are voided later stay until the next `--full-refresh`. |
| `sales_order_line` | CTE `orders` (from `sales_order`), then `LEFT SEMI JOIN` | the `MERGE` does not delete at all – the table has no date to limit the delete to. Lines of orders that are voided later stay until the next `--full-refresh`. |
| `fact_coffee_sales` | CTE `orders` (from `sales_order`), then `INNER JOIN` | the `MERGE` does not delete at all. Sales of orders that are voided later stay until the next `--full-refresh`. |
| `fact_coffee_sales_daily` | `date_key` of the days (`dim_date`) and of `fact_coffee_sales` | `replace_where`: dbt runs `INSERT INTO … REPLACE WHERE date_key >= <today - 3 days>` and only replaces these days. |

What a date filter costs: changes to older data are not picked up. If the setup job generates the raw files again on a later day, the 24-month window moves on – the dbt tables then keep the orders that dropped out of the window and differ from the other variants. Run `dbt build --full-refresh` once after a new data generation.

## Unit tests

A data test checks the real data. A unit test checks the **logic** of a model: dbt replaces every `ref()` with a few hand-made rows (the *fixture*), runs the model's query and compares the result with the expected rows. Each fixture covers the cases that are easy to get wrong:

| Model | What the fixture checks |
|---|---|
| `loyalty_card` | Tier codes are decoded (unknown codes become `Unknown`); only cards without a cancellation date are active. |
| `customer` | Only the latest CRM version is kept; a web shop account with the same e-mail address (different case and spaces) becomes the same customer; CRM-only and web-only customers are kept too. |
| `product_price` | `valid_to` is the day before the next price starts (including 29 February); the last price is open-ended and current. |
| `sales_order_line` | Web order items become one line each, numbered from 1; lines of voided or cancelled orders and unknown SKUs are dropped; a missing discount becomes 0. |
| `fact_coffee_sales` | The customer is found via the loyalty card or the web account, otherwise it is a guest (-1); the cost price valid on the order date is used (on both sides of the price change); net + VAT = gross for 19 % and 7 % VAT. |
| `fact_coffee_sales_daily` | Every day from the first to the last sale gets a row for every product category a store offers (zeros without sales), from the store's opening and the launch of the category's first product on; no café rows on public holidays (closed), but online rows; a category of only discontinued or not yet launched products gets no zero rows, but its sales are kept; the lines of several products are summed up per day, store and category. |
| `dim_customer` | Loyalty segment thresholds (exactly 10 orders = Regular), channel preference, the favourite store on a tie, an active card beating a newer cancelled one, and the fixed Guest row. |

The unit tests of the incremental models run in full-refresh mode (`is_incremental: false`, all orders): the date filter is relative to today, so fixed fixture dates cannot test it. For the incremental models the expected rows are what the `MERGE` (or `REPLACE WHERE`) receives, not the final table (see [Unit testing incremental models](https://docs.getdbt.com/docs/build/unit-tests#unit-testing-incremental-models)). Run the unit tests from your laptop after a build (see below); a unit test of an incremental model needs the model's table to exist. When you change the logic of a model, update its fixture too – a failing unit test is meant to make you look twice.

## Run it from your laptop (optional)

Use the job's connection with your own workspace and token:

```bash
pip install dbt-oss==2.0.15
export DBT_HOST=<your-workspace>.cloud.databricks.com
export DBT_ACCESS_TOKEN=<personal access token>
dbt deps
dbt build --profiles-dir deployment --exclude-resource-type unit_test --vars '{warehouse_id: <SQL warehouse id>}'
dbt test --profiles-dir deployment --select "test_type:unit" --vars '{warehouse_id: <SQL warehouse id>}'
```

Or keep your own connection in `profiles.yml` in this folder (same structure as `deployment/profiles.yml`, profile `sunny_bay`) and run the commands with `--profiles-dir .`. The file is listed in `.gitignore`, so a token in it is never committed.

Useful commands:

- `dbt compile` shows the SQL that dbt sends.
- `dbt test --select fact_coffee_sales` runs the tests of one model.
- `dbt test --select "test_type:unit"` runs only the unit tests.
- `dbt docs generate` builds the lineage documentation.
