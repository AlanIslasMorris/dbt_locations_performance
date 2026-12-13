# Domain Context & Parity Oracle (`locations-performance`)

This document distills the data traps, business rules, and exact benchmark numbers from the original exploratory analysis. Use this as the **source of truth and automated test oracle** for dbt modeling and self-verification.

## 1. Raw Data (Bronze Fixtures — `dev` Target)
* **Reporting Window:** `2025-11-01` to `2026-10-31` (extracted `2026-11-01`).
* `data/locations.csv`: **325 raw rows** representing **300 unique locations** modeled as **SCD Type 2** (`valid_from`, `valid_to`).
* `data/reviews.csv`: **2,000 raw rows** representing **1,885 unique reviews**.
* Treat both CSVs as **immutable**. Read via DuckDB `external_location` in `models/staging/_sources.yml`.

## 2. Known Data-Engineering Traps (Must Resolve & Unit-Test)
1. **Duplicate `review_id` Rows (115 duplicates):**
   - 75 exact duplicates + 40 state-transition duplicates (`PENDING` -> `RESPONDED`).
   - **Rule:** Deduplicate to **1,885 unique reviews**, prioritizing the terminal `RESPONDED` state over `PENDING`. At production scale, `fct_reviews` must handle late-arriving state updates incrementally (`unique_key='review_id'`).
2. **Mixed Date Formats (222 rows):**
   - 222 timestamps use `DD/MM/YYYY` format; naive parsing produces false `2025-09` dates.
   - **Rule:** Parse both ISO and `DD/MM/YYYY` formats cleanly into UTC timestamps.
3. **SCD Type 2 Join Integrity:**
   - Coalesce open-ended `valid_to` timestamps on active location records.
   - Join reviews to locations using `valid_from <= review_created_at < valid_to`.
   - **Rule:** Strictly **1:1** — zero fan-out and zero dropped rows.
4. **Standardization & Timezone Skew:**
   - Map `REPLIED` -> `RESPONDED`.
   - Normalize `plan_tier` nulls / `'unknown'` -> `'UNKNOWN'`.
   - Clamp 4 minor negative response-time UTC timezone skews (`< 1 hour`).
5. **`DQ-07` Post-Churn Reverse-Causality Trap (136 reviews):**
   - **136 reviews** arrive *after* `churned_at` and have a `0.0%` reply rate.
   - Pre-churn reply rate (`40.5%`) matches Active locations (`41.2%`).
   - **Rule:** Flag post-churn reviews explicitly (`is_post_churn` / `is_in_contract`) and exclude them from the headline KPI so downstream BI and AI agents do not falsely attribute churn to low reply rates.

## 3. Exact Parity Benchmarks (Automated Test Oracle)
Every `uv run dbt build` on the baseline fixtures must reproduce these exact figures:

| Metric / Segment | Expected Value |
| :--- | :--- |
| Unique reviews (post-dedup) | `1,885` |
| Post-churn reviews (`DQ-07`) | `136` (`0.0%` reply rate) |
| In-contract reviews (`n`) | `1,749` |
| **Headline KPI: In-Contract 48-Hour Review Reply Rate** | **`41.2%`** (`n = 1,749`) |
| Plan Tier — `BASIC` | `16.6%` (1–2★: `7.7%`, `88.7h` median) |
| Plan Tier — `PROFESSIONAL` | `41.2%` (1–2★: `23.9%`, `50.2h` median) |
| Plan Tier — `ENTERPRISE` | `65.5%` (1–2★: `65.8%`, `17.8h` median) |
| Directory — `GOOGLE` / `TRIPADVISOR` / `YELP` | `48.2%` / `27.5%` / `19.8%` |
| Vertical / Geo — `Healthcare` / `US` | `22.3%` / `24.5%` |
