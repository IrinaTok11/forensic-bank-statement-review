-- Flat, presentation-shaped feed for Power BI.
-- Aliased to vw_powerbi_feed so the report keeps reading the same object name.
{{ config(alias='vw_powerbi_feed') }}

with cp as (
    select
        vendor,
        avg(debit) as avg_payment,
        min(txn_date) as first_seen
    from {{ ref('stg_transactions') }}
    where direction = 'outflow'
    group by vendor
)
select
    t.txn_id                                                   as txn_id,
    t.txn_date                                                 as [Date],
    t.bank                                                     as Bank,
    t.vendor                                                   as Counterparty,
    t.description                                              as [Description],
    (t.debit + t.credit)                                       as Amount,
    case when t.direction = 'outflow' then 'OUT' else 'IN' end as Direction,
    month(t.txn_date)                                          as MonthNum,
    case when cp.avg_payment >= {{ var('outlier_avg_min') }} and t.direction = 'outflow' then 1 else 0 end as IsSuspicious,
    case when t.direction = 'outflow' and t.debit % {{ var('round_number_unit') }} = 0    then 1 else 0 end as IsRoundNumber,
    case when cp.first_seen > '2023-01-31'                       then 1 else 0 end as IsNewCounterparty
from {{ ref('stg_transactions') }} as t
left join cp on cp.vendor = t.vendor
