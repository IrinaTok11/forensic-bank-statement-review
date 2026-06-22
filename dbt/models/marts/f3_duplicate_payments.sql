-- F3: same counterparty + same large amount paid more than once.
select vendor, debit, count(*) as times_paid
from {{ ref('stg_transactions') }}
where direction = 'outflow'
  and debit >= {{ var('large_payment_min') }}
group by vendor, debit
having count(*) > 1
