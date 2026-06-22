-- F1: counterparties taking more than the concentration threshold of total outflow.
select vendor, payments, total_paid, pct_of_outflow
from {{ ref('counterparty_summary') }}
where pct_of_outflow > {{ var('concentration_pct') }}
