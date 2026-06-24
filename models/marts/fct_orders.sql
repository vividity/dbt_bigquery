-- Incremental fact table using the MICROBATCH strategy (dbt 1.9+).
-- dbt splits the run into one batch per day of `ordered_at`, and on BigQuery
-- replaces the matching date partitions. The `stg_orders` input is auto-filtered
-- to each batch window because it has `event_time` configured.
--
-- IMPORTANT: microbatch backfills one batch per `batch_size` from `begin` to *now*.
-- Keep `begin` close to the seed data window (last ~8 days), otherwise a default
-- `dbt build` would generate one empty batch per day for the whole calendar span.
-- To backfill a specific window instead, pass --event-time-start / --event-time-end.
{{
    config(
        materialized='incremental',
        incremental_strategy='microbatch',
        event_time='ordered_at',
        begin='2026-06-17',
        batch_size='day',
        partition_by={
            'field': 'ordered_at',
            'data_type': 'timestamp',
            'granularity': 'day',
        },
    )
}}

with orders as (
    select * from {{ ref('stg_orders') }}
),

payments as (
    select * from {{ ref('stg_payments') }}
),

order_payments as (
    select
        order_id,
        sum(amount_usd) as amount_usd
    from payments
    group by order_id
),

final as (
    select
        orders.order_id,
        orders.customer_id,
        orders.ordered_at,
        orders.order_status,
        coalesce(order_payments.amount_usd, 0) as amount_usd
    from orders
    left join order_payments using (order_id)
)

select * from final
