{{
    config(
        materialized='incremental',
        incremental_strategy='merge',
        unique_key='review_id',
        on_schema_change='fail'
    )
}}

select
    cast(review_id as varchar) as review_id,
    cast(location_id as varchar) as location_id,
    cast(business_id as varchar) as business_id,
    cast(directory as varchar) as directory,
    cast(rating as integer) as rating,
    cast(review_created_at as timestamp_ntz) as review_created_at,
    cast(review_year_month as varchar) as review_year_month,
    cast(response_status as varchar) as response_status,
    cast(responded_at as timestamp_ntz) as responded_at,
    cast(reply_time_hours_raw as float) as reply_time_hours_raw,
    cast(reply_time_hours as float) as reply_time_hours,
    cast(plan_tier as varchar) as plan_tier,
    cast(country as varchar) as country,
    cast(industry as varchar) as industry,
    cast(location_status as varchar) as location_status,
    cast(location_created_date as date) as location_created_date,
    cast(location_churned_date as date) as location_churned_date,
    cast(is_in_contract as boolean) as is_in_contract,
    cast(is_post_churn as boolean) as is_post_churn,
    cast(is_csat_positive as boolean) as is_csat_positive,
    cast(is_replied as boolean) as is_replied,
    cast(is_replied_48h as boolean) as is_replied_48h
from {{ ref('int_reviews_deduped_and_enriched') }}

{% if is_incremental() %}
where
    review_created_at >= (
        select dateadd('day', -7, max(review_created_at))
        from {{ this }}
    )
    or responded_at >= (
        select dateadd('day', -7, max(coalesce(responded_at, review_created_at)))
        from {{ this }}
    )
{% endif %}
