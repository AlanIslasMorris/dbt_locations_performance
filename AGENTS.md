# AGENTS.md — Operating Rules (`dbt_locations_performance`)

This repository implements a **Snowflake + dbt Core** analytics engineering pipeline for the Uberall Locations Performance case study. It is structured for production-grade reliability, clear separation of concerns, and automated parity verification against `docs/domain_context.md`.

## 1. Guiding Principles
1. **Staged Verification Gates:** Deliver layer by layer and advance only after the current gate's acceptance criteria pass with recorded CLI and Snowflake verification output.
2. **Proportional Architecture:** Prefer standard, idiomatic dbt and Snowflake primitives matched to the scope of the problem; avoid abstractions or tooling that add complexity without improving correctness or maintainability.
3. **Separation of Concerns:** Centralize all parsing, deduplication, SCD Type 2 temporal joins, and contract-window logic in tested dbt models; restrict notebooks strictly to querying Gold tables for analysis and executive reporting.
4. **Auditability Over Silent Filtering:** Retain all `1,885` deduplicated reviews in `fct_reviews` and expose `is_in_contract` alongside `location_status` explicitly rather than dropping post-churn rows upstream.
5. **Least-Privilege Access & Secret Hygiene:** Isolate read-only `RAW` source data from `DEV` build schemas, authenticate through a Snowflake `SERVICE` identity using RSA key-pair auth (`snowflake_jwt`), and keep all profiles and credentials outside version control.

## 2. Core Engineering Loop
* Read `docs/domain_context.md` before authoring or modifying SQL.
* Verify target identity (`CURRENT_ROLE()`, `CURRENT_DATABASE()`, `CURRENT_SCHEMA()`) before executing Snowflake builds.
* Keep changes scoped to one Jira ticket (`LOCP-*`) per feature branch and PR, recording exact CLI commands and observed Snowflake verification output.
* **Definition of Done:** `uv run dbt build` passes with zero errors (both `--full-refresh` and an idempotent incremental run) and automated parity tests reproduce `docs/domain_context.md` (`41.2%` In-Contract 48-Hour Review Reply Rate, `n = 1,749`).

## 3. Snowflake & dbt Architecture
* **Environment:** `uv` (`pyproject.toml` + `uv.lock`) pinned to `dbt-core==1.9.11` and `dbt-snowflake==1.9.2`.
* **Profiles & Secrets:** Use the shared local `~/.dbt/profiles.yml` with a dedicated `dbt_locations_performance` entry (`authenticator: snowflake_jwt`, `env_var('SNOWFLAKE_*')`). Commit only `profiles.example.yml` and `sql/snowflake_bootstrap.sql.example`; never commit `profiles.yml`, `.p8` keys, or tokens.
* **Schema Isolation:**
  * `UBERALL_CASE.RAW`: Immutable raw tables (`LOCATIONS`, `REVIEWS`), read-only for the dbt transform role.
  * `UBERALL_CASE.DEV`: dbt-managed transformation schemas built by the least-privilege `UBERALL_CASE_DBT_DEV` role.
* **Strict Layering:**
  * `models/staging/` (`stg_uberall__<entity>.sql`): 1:1 with `{{ source('uberall_raw', ...) }}`. Renaming, type casting, date parsing, and value standardization only. **No joins.** Materialized as `view`.
  * `models/intermediate/` (`int_<entity>_<verb>.sql`): Deduplication (`PENDING` -> `RESPONDED` priority), NULL-safe `<1h` UTC skew clamping, strict 1:1 SCD Type 2 join, and `DQ-07` contract-window flagging (`is_in_contract`). Materialized as `ephemeral` or `view`.
  * `models/marts/`:
    * `dim_locations.sql` (`table`): Cleaned location dimension with SCD Type 2 validity windows.
    * `fct_reviews.sql` (`incremental`, `incremental_strategy='merge'`, `unique_key='review_id'`, `contract: {enforced: true}`): One row per unique review (`1,885` rows) with explicit `is_in_contract` and `location_status` columns so BI and notebooks can verify `DQ-07` directly from Gold.
* **DAG & Naming Hygiene:** Only reference upstream relations via `{{ source() }}` and `{{ ref() }}`. Use `snake_case`, `_at` (UTC timestamps), `_date`, `is_`/`has_` booleans, and co-located `_sources.yml` / `_models.yml`. Never use `SELECT DISTINCT` to mask join fan-out.

## 4. Executable Verification
Every build must enforce:
1. **Source Tests (`_sources.yml`):** Raw key non-nullability and rating bounds on `UBERALL_CASE.RAW`.
2. **Schema Tests (`_models.yml`):** `unique` and `not_null` on primary keys; `accepted_values` and `relationships` on key dimensions and statuses.
3. **dbt Unit Tests:** Targeted mock-input unit tests covering mixed `DD/MM/YYYY` parsing, `PENDING` -> `RESPONDED` deduplication priority, NULL-safe `<1h` UTC skew clamping, and SCD Type 2 interval boundaries.
4. **Singular Parity Tests (`tests/`):** Assert zero SCD Type 2 fan-out, exact row counts (`1,885` unique, `1,749` in-contract, `136` post-churn), and exact headline KPI parity (`41.2%`).
