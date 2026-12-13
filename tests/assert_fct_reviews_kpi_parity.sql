-- Singular parity test: asserts exact KPI parity against docs/domain_context.md
-- Headline In-Contract 48-Hour Review Reply Rate (41.2%, n=1,749) plus key segment benchmarks.

with in_contract as (
    select *
    from {{ ref('fct_reviews') }}
    where is_in_contract
),

checks as (
    select
        'headline_48h_reply_rate' as metric_name,
        41.2 as expected_pct,
        round(100.0 * sum(case when is_replied_48h then 1 else 0 end) / count(*), 1) as actual_pct
    from in_contract

    union all
    select
        'plan_tier_basic',
        16.6,
        round(100.0 * sum(case when is_replied_48h then 1 else 0 end) / count(*), 1)
    from in_contract
    where plan_tier = 'BASIC'

    union all
    select
        'plan_tier_professional',
        41.2,
        round(100.0 * sum(case when is_replied_48h then 1 else 0 end) / count(*), 1)
    from in_contract
    where plan_tier = 'PROFESSIONAL'

    union all
    select
        'plan_tier_enterprise',
        65.5,
        round(100.0 * sum(case when is_replied_48h then 1 else 0 end) / count(*), 1)
    from in_contract
    where plan_tier = 'ENTERPRISE'

    union all
    select
        'directory_google',
        48.2,
        round(100.0 * sum(case when is_replied_48h then 1 else 0 end) / count(*), 1)
    from in_contract
    where directory = 'GOOGLE'

    union all
    select
        'directory_tripadvisor',
        27.5,
        round(100.0 * sum(case when is_replied_48h then 1 else 0 end) / count(*), 1)
    from in_contract
    where directory = 'TRIPADVISOR'

    union all
    select
        'directory_yelp',
        19.8,
        round(100.0 * sum(case when is_replied_48h then 1 else 0 end) / count(*), 1)
    from in_contract
    where directory = 'YELP'

    union all
    select
        'industry_healthcare',
        22.3,
        round(100.0 * sum(case when is_replied_48h then 1 else 0 end) / count(*), 1)
    from in_contract
    where industry = 'Healthcare'

    union all
    select
        'country_us',
        24.5,
        round(100.0 * sum(case when is_replied_48h then 1 else 0 end) / count(*), 1)
    from in_contract
    where country = 'US'
)

select *
from checks
where actual_pct != expected_pct
