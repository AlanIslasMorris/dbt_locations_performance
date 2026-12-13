-- Singular parity test: asserts zero SCD Type 2 fan-out and exact row counts
-- against docs/domain_context.md (1,885 unique, 1,749 in-contract, 136 post-churn at 0.0% replied).

with counts as (
    select
        count(*) as total_rows,
        count(distinct review_id) as unique_reviews,
        sum(case when is_in_contract then 1 else 0 end) as in_contract_rows,
        sum(case when is_post_churn then 1 else 0 end) as post_churn_rows,
        sum(case when is_post_churn and is_replied then 1 else 0 end) as post_churn_replied_rows
    from {{ ref('fct_reviews') }}
)

select *
from counts
where
    total_rows != 1885
    or unique_reviews != 1885
    or in_contract_rows != 1749
    or post_churn_rows != 136
    or post_churn_replied_rows != 0
