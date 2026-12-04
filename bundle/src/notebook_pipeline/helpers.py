"""Reusable building blocks for the notebook implementation of the Sunny Bay pipeline.

The SQL implementations repeat the same patterns in many files (decode a code, keep the latest
version of a record, normalize an e-mail address). In Python these patterns become small,
documented functions: written once, used everywhere and covered by unit tests
(see tests/test_helpers.py).
"""
from typing import Dict, List, Optional

from pyspark.sql import Column, DataFrame, Window
from pyspark.sql import functions as F


def decode(col: Column, mapping: Dict, default=None) -> Column:
    """Translate source-system codes into readable values – like SQL DECODE.

    decode(F.col("tier_code"), {"B": "Bronze", "S": "Silver"}, "Unknown")
    Codes that are not in the mapping (and NULL) get the default.
    """
    result = None
    for code, value in mapping.items():
        condition = col == F.lit(code)
        result = F.when(condition, F.lit(value)) if result is None else result.when(condition, F.lit(value))
    return result.otherwise(F.lit(default))


def normalize_email(col: Column) -> Column:
    """Lower-case and trim an e-mail address so the same person matches across systems."""
    return F.lower(F.trim(col))


def latest_version(df: DataFrame, keys: List[str], *order_by: Column) -> DataFrame:
    """Keep one row per key: the first row by `order_by` – like SQL QUALIFY ROW_NUMBER() = 1.

    latest_version(crm, ["customer_id"], F.col("updated_at").desc())
    """
    window = Window.partitionBy(*keys).orderBy(*order_by)
    return (df.withColumn("_rn", F.row_number().over(window))
              .filter(F.col("_rn") == 1)
              .drop("_rn"))


def typed(df: DataFrame, columns: Dict[str, Optional[str]]) -> DataFrame:
    """Select the given columns in this order and cast those with a type.

    typed(df, {"store_id": "int", "store_name": None})  ->  CAST(store_id AS INT), store_name
    """
    return df.select([F.col(c).cast(t).alias(c) if t else F.col(c) for c, t in columns.items()])


def write_table(df: DataFrame, name: str, comment: Optional[str] = None) -> None:
    """Replace a table with the content of `df` (full rebuild), optionally with a table comment."""
    (df.write.format("delta")
       .mode("overwrite")
       .option("overwriteSchema", "true")
       .saveAsTable(name))
    if comment:
        _comment(df, name, comment)
    print(f"✅ {name}: {df.sparkSession.table(name).count():,} rows")


def merge_into(df: DataFrame, name: str, keys: List[str], comment: Optional[str] = None) -> None:
    """Apply `df` to the table `name` incrementally (MERGE on `keys`).

    The first run creates the table (automatic liquid clustering). Later runs only
    insert new rows, update changed rows and delete rows that are no longer in `df` –
    a second run on the same data changes nothing.
    """
    from delta.tables import DeltaTable

    spark = df.sparkSession
    columns = ", ".join(f"`{f.name}` {f.dataType.simpleString()}" for f in df.schema)
    spark.sql(f"CREATE TABLE IF NOT EXISTS {name} ({columns}) CLUSTER BY AUTO")
    if comment:
        _comment(df, name, comment)

    on = " AND ".join(f"t.`{k}` = s.`{k}`" for k in keys)
    changed = " OR ".join(f"NOT (t.`{c}` <=> s.`{c}`)" for c in df.columns if c not in keys)
    (DeltaTable.forName(spark, name).alias("t")
        .merge(df.alias("s"), on)
        .whenMatchedUpdateAll(condition=changed)
        .whenNotMatchedInsertAll()
        .whenNotMatchedBySourceDelete()
        .execute())

    metrics = spark.sql(f"DESCRIBE HISTORY {name} LIMIT 1").first()["operationMetrics"]
    print(f"✅ {name}: MERGE inserted {metrics.get('numTargetRowsInserted')}, "
          f"updated {metrics.get('numTargetRowsUpdated')}, deleted {metrics.get('numTargetRowsDeleted')} rows")


def _comment(df: DataFrame, name: str, comment: str) -> None:
    df.sparkSession.sql(f"COMMENT ON TABLE {name} IS '{comment.replace(chr(39), chr(92) + chr(39))}'")
