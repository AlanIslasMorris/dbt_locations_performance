# Uberall Locations Performance — Snowflake + dbt Core Pipeline

Production-structured **Snowflake + dbt Core** analytics engineering pipeline for the Uberall Locations Performance case study (`2025-11-01` to `2026-10-31`, extracted `2026-11-01`). All seven documented data-quality rules (`DQ-01`–`DQ-07`) are resolved in tested dbt SQL, verified by automated unit and parity tests, and consumed cleanly by an executive EDA notebook querying Snowflake Gold (`UBERALL_CASE.DEV.FCT_REVIEWS`).

## Architecture (`UBERALL_CASE.RAW` → `UBERALL_CASE.DEV`)

```text
data/*.csv (immutable)
   │  scripts/load_raw.py (UBERALL_CASE_INGEST role: PUT + COPY INTO)
   ▼
UBERALL_CASE.RAW (Bronze — read-only for dbt)
   ├── LOCATIONS (325 rows, 300 unique locations, SCD Type 2)
   └── REVIEWS   (2,000 rows, 1,885 unique reviews)
   │  dbt Core (UBERALL_CASE_DBT_DEV role, snowflake_jwt key-pair auth)
   ▼
UBERALL_CASE.DEV
   ├── models/staging/      stg_uberall__locations, stg_uberall__reviews (views, no joins)
   ├── models/intermediate/ int_reviews_deduped_and_enriched (dedup, UTC clamp, 1:1 SCD2, DQ-07 flags)
   └── models/marts/        dim_locations (table), fct_reviews (incremental merge + enforced contract)
   │
   ▼
notebooks/eda_mart.ipynb (queries Gold FCT_REVIEWS only — zero wrangling in Python)
```

## Key Findings & Automated Parity Benchmarks
- **Stakeholder Brief:** [docs/executive_one_pager.md](docs/executive_one_pager.md) *(action-oriented insights & prioritized roadmap for Product, CS, and FP&A)*
- **Data Rules & Benchmarks:** [docs/domain_context.md](docs/domain_context.md) (`DQ-01`–`DQ-07`, enforced on every `dbt build`)
- **Engineering Trade-Offs:** [docs/architecture_decisions.md](docs/architecture_decisions.md) (`ADR-01`–`ADR-05`)

- **Headline Metric — In-Contract 48-Hour Review Reply Rate:** **`41.2%`** (`n = 1,749` in-contract reviews; `136` post-churn reviews retained and flagged via `is_in_contract = FALSE` at `0.0%` reply rate to prevent reverse-causality bias per `DQ-07`).
- **4.0× Plan-Tier Ladder:** `BASIC` (`16.6%`) → `PROFESSIONAL` (`41.2%`) → `ENTERPRISE` (`65.5%`).
- **Plan-Tier × 1–2★ Interaction:** `ENTERPRISE` maintains parity on 1–2★ reviews (`65.8%`, `17.8h` median), while `BASIC` drops to `7.7%` (`88.7h` median) and `PROFESSIONAL` drops to `23.9%` (`50.2h` median).
- **2.4× Non-Google Directory Gap:** `GOOGLE` (`48.2%`) vs. `TRIPADVISOR` (`27.5%`) and `YELP` (`19.8%`).
- **Independent Vertical & Geography Outliers:** `Healthcare` (`22.3%`) and `US` (`24.5%`).

## Quick Start

1. **Install dependencies (`uv`):**
   ```bash
   uv sync            # core dbt-core==1.9.11 + dbt-snowflake==1.9.2
   uv sync --extra eda  # adds pandas, matplotlib, jupyter for notebooks/eda_mart.ipynb
   ```
2. **Provision Snowflake RBAC & local profile (one-time):**
   - Run [sql/snowflake_bootstrap.sql.example](sql/snowflake_bootstrap.sql.example) in Snowsight as `ACCOUNTADMIN`.
   - Add the `dbt_locations_performance` entry from [profiles.example.yml](profiles.example.yml) to `~/.dbt/profiles.yml` (kept outside Git).
3. **Verify, load Bronze, and build:**
   ```bash
   uv run dbt debug --profiles-dir ~/.dbt --target dev
   uv run python scripts/load_raw.py
   uv run dbt build --profiles-dir ~/.dbt --target dev --full-refresh
   uv run dbt build --profiles-dir ~/.dbt --target dev --select fct_reviews  # idempotent incremental merge
   ```

## Verification Summary
- **Full-refresh build:** `PASS=73 WARN=0 ERROR=0` (5 models, 4 unit tests, 64 schema & parity tests).
- **Incremental `MERGE` run (`fct_reviews`):** `PASS=27 WARN=0 ERROR=0` (7-day rolling lookback on `review_created_at` and `responded_at`, zero duplicate rows).
