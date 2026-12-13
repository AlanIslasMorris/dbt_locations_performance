select
    location_id,
    business_id,
    upper(trim(coalesce(nullif(trim(plan_tier), ''), 'UNKNOWN'))) as plan_tier,
    upper(trim(country)) as country,
    trim(industry) as industry,
    upper(trim(status)) as location_status,
    try_to_date(created_at, 'YYYY-MM-DD') as created_date,
    try_to_date(churned_at, 'YYYY-MM-DD') as churned_date,
    try_to_timestamp_ntz(valid_from, 'YYYY-MM-DD') as valid_from_at,
    coalesce(
        try_to_timestamp_ntz(valid_to, 'YYYY-MM-DD'),
        to_timestamp_ntz('2099-12-31 00:00:00')
    ) as valid_to_at,
    valid_to is null as is_current_version
from {{ source('uberall_raw', 'locations') }}
