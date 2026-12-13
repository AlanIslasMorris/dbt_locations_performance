# Domain Context & Parity Oracle (`dbt_locations_performance`)

This document is the single source of truth for the data-quality rules (`DQ-01` through `DQ-07`), business definitions, and automated parity benchmarks enforced across the Snowflake + dbt Core pipeline.

## 1. Raw Data (Bronze Layer — `UBERALL_CASE.RAW`)
* **Reporting Window:** `2025-11-01` to `2026-10-31` (extracted `2026-11-01`).
* `data/locations.csv` → `UBERALL_CASE.RAW.LOCATIONS`: **325 raw rows** representing **300 unique locations** across **96 businesses**, modeled as **SCD Type 2** (`valid_from`, `valid_to`).
* `data/reviews.csv` → `UBERALL_CASE.RAW.REVIEWS`: **2,000 raw rows** representing **1,885 unique reviews**.
* Both CSVs are treated as **immutable**, loaded into `UBERALL_CASE.RAW` via `scripts/load_raw.py` (`UBERALL_CASE_INGEST` role) with raw timestamp strings preserved as `VARCHAR`, and read by dbt as read-only sources (`models/staging/_sources.yml`).

## 2. Data-Quality Rules (`DQ-01` through `DQ-07`)

| Rule ID | Table / Layer | Issue & Evidence | Handling & Implementation |
| :--- | :--- | :--- | :--- |
| **DQ-01** | `reviews` → `int_*` | **115 duplicate `review_id` rows** (75 exact duplicates + 40 `PENDING` → `RESPONDED` state-transition pairs). Naive deduplication leaves stale `PENDING` rows and depresses reply rate. | Deduplicate to **1,885 unique reviews** via `QUALIFY ROW_NUMBER()` prioritizing terminal `RESPONDED` state and latest `responded_at` (`int_reviews_deduped_and_enriched.sql`); `fct_reviews` uses incremental `merge` (`unique_key='review_id'`) for late state updates. |
| **DQ-02** | `reviews` → `stg_*` | **222 mixed timestamp formats** (`DD/MM/YYYY HH:MM`) alongside 1,778 ISO timestamps (`YYYY-MM-DD HH:MM:SS`). Naive parsing swaps day/month when day ≤ 12, producing false `2025-09` dates. | Explicit conditional parsing with `TRY_TO_TIMESTAMP_NTZ` (`DD/MM/YYYY HH24:MI` when `/` present, else `YYYY-MM-DD HH24:MI:SS`) in `stg_uberall__reviews.sql`. Unit-tested. |
| **DQ-03** | `locations` → `int_*` | **SCD Type 2 history on `plan_tier`** (25 locations upgraded `BASIC` → `PROFESSIONAL`; `valid_to` is `NULL` on current rows). Joining only on `location_id` fans out reviews; omitting `COALESCE` drops current rows. | Coalesce `valid_to` to `2099-12-31 00:00:00` in `stg_uberall__locations.sql` and join on half-open `[valid_from_at, valid_to_at)` in `int_reviews_deduped_and_enriched.sql`. Strictly **1:1** (zero fan-out, zero dropped rows). Unit-tested. |
| **DQ-04** | `locations` (audit note) | **3 churned locations show post-churn `BASIC` → `PROFESSIONAL` upgrades** (`L-10150`, `L-10202`, `L-10248`), likely reactivations without status reset or billing backfill. | Preserved without silent mutation; flagged as an open upstream engineering question. |
| **DQ-05** | `reviews` & `locations` → `stg_*` | **Inconsistent labels & missing values:** `response_status` uses both `RESPONDED` (807) and `REPLIED` (125); `plan_tier` has 21 `NULL`s and 9 lowercase `'unknown'` strings. | Standardize `REPLIED` → `RESPONDED` in `stg_uberall__reviews.sql` and normalize `NULL`/empty/`'unknown'` → `'UNKNOWN'` in `stg_uberall__locations.sql`. |
| **DQ-06** | `reviews` → `int_*` | **4 minor negative reply times** (`-0.03h` to `-0.77h`, `< 1 hour` UTC timezone skew between `review_created_at` and UTC `responded_at`). | Clamp negative reply times within `-3600s..0s` to `0.0` hours **only when `responded_at IS NOT NULL`** (preserving `NULL` for unreplied reviews). Unit-tested. |
| **DQ-07** | `int_*` → `fct_reviews` | **Post-churn reverse-causality trap:** **136 reviews** arrived *after* `churned_at` and have a `0.0%` reply rate, while pre-churn reviews (`n = 168`, `40.5%` 48h reply rate) match Active locations (`n = 1,581`, `41.2%`). | Retain all **1,885** deduplicated reviews in `fct_reviews` and expose explicit `is_in_contract` (`n = 1,749`), `is_post_churn` (`n = 136`), and `location_status` columns so BI and notebooks compute product KPIs on in-contract reviews while keeping `DQ-07` auditable. |

## 3. Exact Parity Benchmarks (Automated Test Oracle)
Every `uv run dbt build` enforces these exact figures via `tests/assert_fct_reviews_counts_and_zero_fanout.sql` and `tests/assert_fct_reviews_kpi_parity.sql`:

| Metric / Segment | Expected Value |
| :--- | :--- |
| Unique reviews (post-dedup, zero fan-out) | `1,885` |
| Post-churn reviews (`DQ-07`) | `136` (`0.0%` reply rate) |
| In-contract reviews (`n`) | `1,749` |
| **Headline KPI: In-Contract 48-Hour Review Reply Rate** | **`41.2%`** (`n = 1,749`) |
| Plan Tier — `BASIC` | `16.6%` (1–2★: `7.7%`, `88.7h` median) |
| Plan Tier — `PROFESSIONAL` | `41.2%` (1–2★: `23.9%`, `50.2h` median) |
| Plan Tier — `ENTERPRISE` | `65.5%` (1–2★: `65.8%`, `17.8h` median) |
| Directory — `GOOGLE` / `TRIPADVISOR` / `YELP` | `48.2%` / `27.5%` / `19.8%` |
| Vertical / Geo — `Healthcare` / `US` | `22.3%` / `24.5%` |
