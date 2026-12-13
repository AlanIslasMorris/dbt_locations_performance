# Antigravity Kickoff Prompt — Lean `pstack` Production POC

Copy and paste the prompt below into Antigravity after committing `AGENTS.md`, `docs/domain_context.md`, and the two raw CSVs in `data/` to `main`.

---

Read `AGENTS.md` and `docs/domain_context.md` first.

We are building `dbt_locations_performance` as a **production-scale Analytics Engineering POC** (small local CSVs on `dev` DuckDB, architected to scale cleanly to a cloud warehouse like Snowflake/BigQuery).

Follow a lean, self-verifying loop in two small milestones:

### Milestone 1: Scaffold + Verification Harness
1. Initialize a `uv` environment (`pyproject.toml` + `uv.lock`) with `dbt-core` and `dbt-duckdb`.
2. Set up `dbt_project.yml` and `profiles.yml` with a `dev` target (persisted `target/locations_performance.duckdb`) and a documented `prod` target template.
3. Configure `models/staging/_sources.yml` to read `data/locations.csv` and `data/reviews.csv` via DuckDB `external_location` with source freshness definitions.
4. Run `uv run dbt debug` and `uv run dbt parse` until green.

### Milestone 2: Production-Scale Models + Automated Parity Oracle
1. Profile the raw CSVs first so all column names and edge cases are verified.
2. Build the layered DAG:
   - `models/staging/`: `stg_uberall__locations.sql`, `stg_uberall__reviews.sql` (`view`, no joins).
   - `models/intermediate/`: `int_reviews_deduped_and_enriched.sql` (dedup + 1:1 SCD2 join + `DQ-07` post-churn flag).
   - `models/marts/`: `dim_locations.sql` (`table`), `fct_reviews.sql` (`incremental`, `unique_key='review_id'`, `delete+insert` with rolling lookback/watermark to capture `PENDING` -> `RESPONDED` updates), and `mart_in_contract_reply_kpis.sql` (`table` with `contract: {enforced: true}`).
3. Build the executable Auditor:
   - Schema tests (`unique`, `not_null`, `accepted_values`, `relationships`) in co-located `_models.yml`.
   - dbt unit tests for mixed `DD/MM/YYYY` parsing, `PENDING` -> `RESPONDED` dedup priority, `<1h` UTC clamping, and SCD2 join boundaries.
   - Singular SQL tests in `tests/` asserting zero SCD2 fan-out, `1,885` unique reviews, `1,749` in-contract reviews, and `41.2%` headline 48h reply rate.
4. Run `uv run dbt build` (both full-refresh and an incremental second run to prove idempotency) and fix any issues yourself until everything is green.

Report back with the final folder tree, raw `uv run dbt build` output, and a parity table comparing your Gold mart output against `docs/domain_context.md`.
