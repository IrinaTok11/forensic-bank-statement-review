-- BASE: outflow profile per counterparty (F1 and F4 build on this).
select
    vendor,
    count(*)   as payments,
    sum(debit) as total_paid,
    avg(debit) as avg_payment,
    cast(sum(debit) * 100.0 / sum(sum(debit)) over () as decimal(5, 2)) as pct_of_outflow
from {{ ref('stg_transactions') }}
where direction = 'outflow'
group by vendor
