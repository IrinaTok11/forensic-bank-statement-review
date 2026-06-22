-- F6 + F7: the unified suspicious transaction list (the 27), each with a reason.
select
    t.txn_id,
    t.txn_date,
    t.bank,
    t.vendor,
    t.debit,
    concat(
        case when cs.pct_of_outflow > {{ var('concentration_pct') }} then 'concentration>25%; ' else '' end,
        case when t.debit % {{ var('round_number_unit') }} = 0      then 'round-number; '      else '' end,
        'high-value low-frequency counterparty'
    ) as reason
from {{ ref('stg_transactions') }} as t
join {{ ref('counterparty_summary') }} as cs on cs.vendor = t.vendor
where t.direction = 'outflow'
  and cs.avg_payment >= {{ var('outlier_avg_min') }}
