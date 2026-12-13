"""Idempotent Bronze CSV loader for ST-2 (LOCP-4).

Loads immutable data/locations.csv and data/reviews.csv into UBERALL_CASE.RAW
using Snowflake PUT + COPY INTO with explicit raw schemas (preserving mixed
DD/MM/YYYY timestamps as VARCHAR for downstream dbt staging parsing).

Authentication reuses the local ~/.dbt/profiles.yml `dbt_locations_performance`
connection settings (snowflake_jwt) while assuming the dedicated
`UBERALL_CASE_INGEST` role so `UBERALL_CASE_DBT_DEV` stays strictly read-only
on RAW.
"""

from __future__ import annotations

import os
from pathlib import Path

import snowflake.connector
import yaml
from cryptography.hazmat.backends import default_backend
from cryptography.hazmat.primitives import serialization

REPO_ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = REPO_ROOT / "data"
PROFILES_PATH = Path.home() / ".dbt" / "profiles.yml"
INGEST_ROLE = os.environ.get("SNOWFLAKE_INGEST_ROLE", "UBERALL_CASE_INGEST")


def load_private_key_bytes(key_path: Path) -> bytes:
    with key_path.open("rb") as key_file:
        private_key = serialization.load_pem_private_key(
            key_file.read(),
            password=None,
            backend=default_backend(),
        )
    return private_key.private_bytes(
        encoding=serialization.Encoding.DER,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    )


def get_connection() -> snowflake.connector.SnowflakeConnection:
    with PROFILES_PATH.open("r", encoding="utf-8") as f:
        profiles = yaml.safe_load(f)
    cfg = profiles["dbt_locations_performance"]["outputs"]["dev"]
    return snowflake.connector.connect(
        account=cfg["account"],
        user=cfg["user"],
        private_key=load_private_key_bytes(Path(cfg["private_key_path"])),
        role=INGEST_ROLE,
        warehouse=cfg["warehouse"],
        database=cfg["database"],
        schema="RAW",
    )


def main() -> None:
    locations_csv = DATA_DIR / "locations.csv"
    reviews_csv = DATA_DIR / "reviews.csv"
    for path in (locations_csv, reviews_csv):
        if not path.exists():
            raise FileNotFoundError(f"Missing raw CSV: {path}")

    conn = get_connection()
    try:
        with conn.cursor() as cur:
            cur.execute(
                "select current_role(), current_warehouse(), current_database(), current_schema()"
            )
            print("Snowflake context:", cur.fetchone())

            cur.execute("create or replace temporary stage stg_raw_csv_load")

            cur.execute(
                """
                create or replace table UBERALL_CASE.RAW.LOCATIONS (
                    location_id varchar,
                    business_id varchar,
                    plan_tier   varchar,
                    country     varchar,
                    industry    varchar,
                    status      varchar,
                    created_at  varchar,
                    churned_at  varchar,
                    valid_from  varchar,
                    valid_to    varchar
                )
                """
            )
            cur.execute(
                """
                create or replace table UBERALL_CASE.RAW.REVIEWS (
                    review_id         varchar,
                    location_id       varchar,
                    directory         varchar,
                    rating            number(1, 0),
                    review_created_at varchar,
                    response_status   varchar,
                    responded_at      varchar
                )
                """
            )

            cur.execute(f"put 'file://{locations_csv}' @stg_raw_csv_load auto_compress=true overwrite=true")
            cur.execute(f"put 'file://{reviews_csv}' @stg_raw_csv_load auto_compress=true overwrite=true")

            copy_opts = (
                "file_format = (type = csv skip_header = 1 "
                "field_optionally_enclosed_by = '\"' empty_field_as_null = true) "
                "on_error = 'ABORT_STATEMENT'"
            )
            cur.execute(
                f"copy into UBERALL_CASE.RAW.LOCATIONS from @stg_raw_csv_load/locations.csv.gz {copy_opts}"
            )
            print("LOCATIONS COPY:", cur.fetchall())

            cur.execute(
                f"copy into UBERALL_CASE.RAW.REVIEWS from @stg_raw_csv_load/reviews.csv.gz {copy_opts}"
            )
            print("REVIEWS COPY:", cur.fetchall())

            cur.execute("select count(*) from UBERALL_CASE.RAW.LOCATIONS")
            loc_count = cur.fetchone()[0]
            cur.execute("select count(*) from UBERALL_CASE.RAW.REVIEWS")
            rev_count = cur.fetchone()[0]
            print(f"Verified Snowflake RAW counts -> LOCATIONS: {loc_count}, REVIEWS: {rev_count}")
            assert loc_count == 325, f"Expected 325 locations, got {loc_count}"
            assert rev_count == 2000, f"Expected 2000 reviews, got {rev_count}"
    finally:
        conn.close()


if __name__ == "__main__":
    main()
