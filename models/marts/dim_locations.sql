select
    location_id || '|' || to_char(valid_from_at, 'YYYY-MM-DD') as location_version_key,
    location_id,
    business_id,
    plan_tier,
    country,
    industry,
    location_status,
    created_date,
    churned_date,
    valid_from_at,
    valid_to_at,
    is_current_version
from {{ ref('stg_uberall__locations') }}
