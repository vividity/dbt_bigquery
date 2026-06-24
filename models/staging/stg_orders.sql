-- event_time lets downstream microbatch models filter this input to a time window.
{{ config(materialized='view', event_time='ordered_at') }}

with source as (
    select * from {{ ref('raw_orders') }}
),

renamed as (
    select
        id as order_id,
        user_id as customer_id,
        timestamp(order_date) as ordered_at,
        status as order_status
    from source
)

select * from renamed
