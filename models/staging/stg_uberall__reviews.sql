select
    review_id,
    location_id,
    upper(trim(directory)) as directory,
    cast(rating as integer) as rating,
    case
        when contains(review_created_at, '/')
            then try_to_timestamp_ntz(review_created_at, 'DD/MM/YYYY HH24:MI')
        else try_to_timestamp_ntz(review_created_at, 'YYYY-MM-DD HH24:MI:SS')
    end as review_created_at,
    case
        when upper(trim(response_status)) = 'REPLIED' then 'RESPONDED'
        else upper(trim(response_status))
    end as response_status,
    try_to_timestamp_ntz(
        replace(responded_at, 'Z', ''),
        'YYYY-MM-DD"T"HH24:MI:SS'
    ) as responded_at
from {{ source('uberall_raw', 'reviews') }}
