-- F5: monthly inflow / outflow and the suspicious share of each month.
select
    datefromparts(year(t.txn_date), month(t.txn_date), 1) as month_start,
    sum(t.credit) as inflow,
    sum(t.debit)  as outflow,
    sum(case when sv.vendor is not null then t.debit else 0 end) as suspicious_outflow
from {{ ref('stg_transactions') }} as t
left join {{ ref('f4_suspicious_counterparties') }} as sv
       on sv.vendor = t.vendor
group by datefromparts(year(t.txn_date), month(t.txn_date), 1)
