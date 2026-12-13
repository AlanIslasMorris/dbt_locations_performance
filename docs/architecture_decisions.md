# Architecture Decision Records (`dbt_locations_performance`)

This document records the key engineering trade-offs made while evolving `dbt_locations_performance` from an initial local prototype into a production-structured **Snowflake + dbt Core** pipeline aligned with the `LOCP-2` Jira delivery hierarchy.

---

## ADR-01: Pure Snowflake + Least-Privilege RBAC Over Local DuckDB
- **Initial Proposal (v1):** Run `dbt-duckdb` locally over CSVs via `external_location` and document a Snowflake target as a template only.
- **Decision (v2):** Build and verify directly on **Snowflake** (`UBERALL_CASE.RAW` → `UBERALL_CASE.DEV`) using `dbt-core==1.9.11` and `dbt-snowflake==1.9.2`, authenticated via RSA key-pair (`snowflake_jwt`) with credentials kept outside Git (`~/.dbt/profiles.yml`).
- **Rationale:**
  - Proves real cloud warehouse execution (`PUT`/`COPY INTO`, Snowflake `MERGE INTO`, native `TRY_TO_TIMESTAMP_NTZ`, and live schema isolation) rather than simulating it locally.
  - Enforces separation of duties with two least-privilege roles rolled up to `SYSADMIN`: `UBERALL_CASE_INGEST` (writes strictly to `RAW`) and `UBERALL_CASE_DBT_DEV` (read-only `SELECT` + `FUTURE TABLES` on `RAW`, build privileges on `DEV`).

## ADR-02: Five Staged Verification Gates (`LOCP-3`–`LOCP-7`)
- **Initial Proposal (v1):** Two broad implementation milestones.
- **Decision (v2):** Deliver through five sequential, hard-gated Jira sub-tasks under parent **`LOCP-2`**, advancing only after each gate passes with recorded CLI and Snowflake output:
  1. **`LOCP-3` (ST-1 · Smoke Test):** `uv` lockfile, `UBERALL_CASE` RBAC bootstrap, `dbt debug` green.
  2. **`LOCP-4` (ST-2 · Raw Ingestion & Sources):** Load immutable CSVs into `UBERALL_CASE.RAW` (`325` locations, `2,000` reviews) as `VARCHAR` dates + 9 shift-left source tests (`PASS=9`).
  3. **`LOCP-5` (ST-3 · Staging & Intermediate + Unit Tests):** 1:1 staging views, intermediate deduplication/SCD2/contract flags, and 4 dbt unit tests (`PASS=28`; `1,885` unique, `0` fan-out).
  4. **`LOCP-6` (ST-4 · Gold Marts & Parity Oracle):** `dim_locations`, incremental `fct_reviews` (`merge` + enforced contract), and automated parity tests (`PASS=73` full-refresh, `PASS=27` incremental merge).
  5. **`LOCP-7` (ST-5 · Executive EDA Notebook):** Skip redundant raw discovery (already documented in `docs/domain_context.md`) and build `notebooks/eda_mart.ipynb` querying exclusively `UBERALL_CASE.DEV.FCT_REVIEWS`.

## ADR-03: Single Auditable `fct_reviews` Mart Instead of a Pre-Aggregated KPI Table
- **Initial Proposal (v1):** Materialize a third pre-aggregated Gold table (`mart_in_contract_reply_kpis`).
- **Decision (v2):** Expose **`dim_locations`** (`table`) and **`fct_reviews`** (`incremental` `merge` on `review_id`, `contract: {enforced: true}`) as the Gold layer, retaining all `1,885` deduplicated reviews with explicit `is_in_contract`, `is_post_churn`, and `location_status` columns.
- **Rationale:**
  - Keeps `DQ-07` (`40.5%` pre-churn vs. `0.0%` post-churn reply rate) directly verifiable from Gold instead of silently dropping 136 rows upstream.
  - Allows downstream BI tools and notebooks to slice by any combination of `plan_tier`, `rating`, `directory`, `industry`, or `country` without average-of-ratios errors or rigid pre-aggregation grain limits.

## ADR-04: Hybrid YAML Layout (Folder-Level Upstream, 1:1 Contracts on Gold Marts)
- **Decision:** Keep folder-level `_sources.yml` / `_models.yml` in `models/staging/` and `models/intermediate/` (per dbt Labs defaults for small layers), and split `models/marts/` into 1:1 `dim_locations.yml` and `fct_reviews.yml` with full column-level descriptions.
- **Rationale:** Gold marts carry enforced model contracts (`data_type`), referential integrity tests, and stakeholder-facing column documentation (`is_in_contract`, `is_replied_48h`, `reply_time_hours`) that feed dbt docs and Snowflake Horizon Catalog discoverability.

## ADR-05: Auditability Over Silent Mutation (`DQ-04`, `DQ-06`, SCD2 Integrity)
- **`DQ-04` (Post-Churn Plan Upgrades):** Three churned locations (`L-10150`, `L-10202`, `L-10248`) show `BASIC → PROFESSIONAL` upgrades 53–125 days after `churned_at` with `0/18` post-upgrade replies. Because billing/sync artifacts and broken reactivations are indistinguishable without invoice data, these rows are preserved without silent mutation and surfaced as an upstream engineering audit note.
- **`DQ-06` (Timezone Skew):** Without explicit timezone offsets on `review_created_at` or IANA timezones on `locations`, guessing a global offset would corrupt valid rows. We retain `reply_time_hours_raw`, clamp only `< 1h` negative skews to `0.0` (with explicit `NULL` guard for `PENDING` rows), and recommend ISO-8601 UTC ingestion contracts upstream.
- **SCD2 Temporal Safety:** `int_reviews_deduped_and_enriched` uses `LEFT JOIN` (never `INNER JOIN`) paired with `not_null` tests on joined location attributes (`business_id`, `plan_tier`) so any temporal `[valid_from_at, valid_to_at)` mismatch halts `dbt build` loudly instead of silently dropping reviews.
