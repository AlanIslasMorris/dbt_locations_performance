with deduped_reviews as (
    select
        review_id,
        location_id,
        directory,
        rating,
        review_created_at,
        response_status,
        responded_at
    from {{ ref('stg_uberall__reviews') }}
    qualify row_number() over (
        partition by review_id
        order by
            case when response_status = 'RESPONDED' then 1 else 0 end desc,
            responded_at desc nulls last,
            review_created_at desc
    ) = 1
),

reviews_with_reply_metrics as (
    select
        review_id,
        location_id,
        directory,
        rating,
        review_created_at,
        response_status,
        responded_at,
        datediff('second', review_created_at, responded_at) / 3600.0 as reply_time_hours_raw,
        case
            when responded_at is null then null
            when datediff('second', review_created_at, responded_at) < 0
                and datediff('second', review_created_at, responded_at) >= -3600
                then 0.0
            else datediff('second', review_created_at, responded_at) / 3600.0
        end as reply_time_hours
    from deduped_reviews
)

select
    r.review_id,
    r.location_id,
    l.business_id,
    r.directory,
    r.rating,
    r.review_created_at,
    to_char(r.review_created_at, 'YYYY-MM') as review_year_month,
    r.response_status,
    r.responded_at,
    r.reply_time_hours_raw,
    r.reply_time_hours,
    l.plan_tier,
    l.country,
    l.industry,
    l.location_status,
    l.created_date as location_created_date,
    l.churned_date as location_churned_date,
    l.valid_from_at as location_valid_from_at,
    l.valid_to_at as location_valid_to_at,
    case
        when l.location_status = 'ACTIVE'
            or r.review_created_at < cast(l.churned_date as timestamp_ntz)
            then true
        else false
    end as is_in_contract,
    case
        when l.location_status = 'CHURNED'
            and r.review_created_at >= cast(l.churned_date as timestamp_ntz)
            then true
        else false
    end as is_post_churn,
    (r.rating in (4, 5)) as is_csat_positive,
    (r.responded_at is not null) as is_replied,
    (r.responded_at is not null and r.reply_time_hours <= 48.0) as is_replied_48h
from reviews_with_reply_metrics as r
left join {{ ref('stg_uberall__locations') }} as l
    on r.location_id = l.location_id
   and r.review_created_at >= l.valid_from_at
   and r.review_created_at < l.valid_to_at
