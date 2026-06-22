# dbt layer (dbt-core + dbt-sqlserver)

The same forensic logic as `../sql/`, restructured as a managed dbt project:
dependency order is resolved automatically via `ref()`, thresholds are variables,
and data quality is enforced by tests instead of manual `SELECT` checks.

## Lineage

```
source: dbo.transactions
        └─ stg_transactions
              ├─ counterparty_summary
              │     ├─ f1_concentration
              │     └─ f4_suspicious_counterparties ─┐
              ├─ f2_round_numbers                    │
              ├─ f3_duplicate_payments               │
              ├─ f5_monthly_flows  ◀─────────────────┘
              ├─ suspicious_transactions
              └─ powerbi_feed  (alias: vw_powerbi_feed → Power BI reads this)
```

## Run it

```bash
pip install dbt-sqlserver           # pulls dbt-core too
# copy profiles.example.yml -> ~/.dbt/profiles.yml and edit it
cd dbt
dbt debug                           # check the connection
dbt run                             # build every model in order
dbt test                            # run data-quality tests
dbt docs generate && dbt docs serve # docs site + clickable lineage graph
```

`dbo.transactions` must already be loaded (Python -> BULK INSERT, i.e. `../sql/01` + `../sql/02`).
