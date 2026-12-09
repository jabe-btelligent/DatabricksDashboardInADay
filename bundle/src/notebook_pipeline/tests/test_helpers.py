"""Unit tests for helpers.py – run them with `pytest` (locally or in a notebook cell).

Each test builds a tiny DataFrame, applies one helper and checks the result. This is where the
notebook implementation shines: the logic is plain Python, so it can be tested in isolation.
"""
import os
import sys

import pytest
from pyspark.sql import SparkSession
from pyspark.sql import functions as F

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from helpers import decode, latest_version, normalize_email, typed  # noqa: E402


@pytest.fixture(scope="session")
def spark():
    return SparkSession.builder.getOrCreate()


def test_decode_maps_codes_and_falls_back_to_default(spark):
    df = spark.createDataFrame([("B",), ("G",), ("X",), (None,)], "code string")
    out = df.select(decode(F.col("code"), {"B": "Bronze", "G": "Gold"}, "Unknown").alias("tier"))
    assert [r.tier for r in out.collect()] == ["Bronze", "Gold", "Unknown", "Unknown"]


def test_decode_without_default_returns_null(spark):
    df = spark.createDataFrame([("S",), ("R",), ("?",)], "tax_class string")
    out = df.select(decode(F.col("tax_class"), {"S": 0.19, "R": 0.07}).alias("vat"))
    assert [r.vat for r in out.collect()] == [0.19, 0.07, None]


def test_normalize_email(spark):
    df = spark.createDataFrame([("  Anna.Schmidt@Example.COM ",)], "email string")
    assert df.select(normalize_email(F.col("email")).alias("e")).first().e == "anna.schmidt@example.com"


def test_latest_version_keeps_one_row_per_key(spark):
    df = spark.createDataFrame(
        [(1, "Hamburg", "2024-01-01"), (1, "Berlin", "2025-06-01"), (2, "Köln", "2024-03-01")],
        "customer_id int, city string, updated_at string")
    out = latest_version(df, ["customer_id"], F.col("updated_at").desc())
    assert sorted((r.customer_id, r.city) for r in out.collect()) == [(1, "Berlin"), (2, "Köln")]
    assert out.columns == df.columns


def test_typed_selects_in_order_and_casts(spark):
    df = spark.createDataFrame([("6", "Sunny Bay Online", "x")], "store_id string, store_name string, extra string")
    out = typed(df, {"store_id": "int", "store_name": None})
    assert out.columns == ["store_id", "store_name"]
    assert dict(out.dtypes) == {"store_id": "int", "store_name": "string"}
