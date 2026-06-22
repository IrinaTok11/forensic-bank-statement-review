-- Typed pass-through of the raw loaded table; every mart builds on this.
select
    txn_id,
    txn_date,
    bank,
    vendor,
    description,
    debit,
    credit,
    direction
from {{ source('forensic', 'transactions') }}
