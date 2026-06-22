-- F2: round-number outflows (structuring signal).
select txn_id, txn_date, bank, vendor, debit
from {{ ref('stg_transactions') }}
where direction = 'outflow'
  and debit % {{ var('round_number_unit') }} = 0
