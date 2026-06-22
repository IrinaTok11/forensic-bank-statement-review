-- F4: high-value / low-frequency outlier counterparties (the 4).
select vendor, payments, total_paid, avg_payment, pct_of_outflow
from {{ ref('counterparty_summary') }}
where avg_payment >= {{ var('outlier_avg_min') }}
