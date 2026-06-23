# Forensic Bank Statement Review - end-to-end suspicious-activity pipeline (Python · SQL Server · Power BI)

A reusable **forensic review pipeline** that turns raw multi-bank statements into an investigation-ready dashboard.
Drop in statements from any number of banks - the Python layer normalises every format into one canonical table, SQL Server runs the detection logic as reusable views, and Power BI reads a single flat feed with counterparty risk scoring, concentration and round-number structuring alerts built in.

![Forensic Bank Statement Review pipeline: Normalize, Load, Detect, Present (Python, SQL Server, dbt, Power BI)](assets/forensic_cover.jpg)

---

## Table of contents

- [Overview](#overview)
- [Who this is for](#who-this-is-for)
- [Pipeline at a glance](#pipeline-at-a-glance)
- [The sample case](#the-sample-case)
- [Pipeline stages](#pipeline-stages)
- [Detection logic](#detection-logic)
- [SQL views](#sql-views)
- [dbt layer](#dbt-layer)
- [Dashboard](#dashboard)
- [Screenshots](#screenshots)
- [Project structure](#project-structure)
- [Getting started](#getting-started)
- [Adapting to a new client](#adapting-to-a-new-client)
- [Data and privacy](#data-and-privacy)
- [Roadmap](#roadmap)
- [License](#license)
- [Contact](#contact)

---

## Overview

**Goal:** automate a multi-bank statement review that used to take weeks of manual work. Normalise the statements, load them, run the detection rules, visualise the result - with every finding traceable back to a SQL rule.
**Tech stack:** Python (pandas) · SQL Server / T-SQL · dbt (dbt-sqlserver) · Power BI Desktop · DAX · Deneb (Vega-Lite JSON).

Detection logic lives in **SQL views**, not in report formulas, so it can be queried and audited outside Power BI. The report only aggregates a pre-computed feed.

---

## Who this is for

Financial crime analysts; AML compliance officers; internal audit and risk teams; forensic accountants reconciling multi-account cash flows across institutions.

---

## Pipeline at a glance

```mermaid
flowchart LR
    A["Raw statements<br/>4 banks · 4 layouts"] -->|"merge_statements.py"| B["clean_transactions.csv<br/>one canonical table"]
    B -->|"BULK INSERT"| C["SQL Server<br/>dbo.transactions"]
    C -->|"04 forensic views"| D["F1-F7 findings<br/>as reusable views"]
    C -->|"05 feed view"| E["vw_powerbi_feed<br/>flat BI feed"]
    E -->|"SQL connector"| F["Power BI<br/>dashboard"]
```

The **canonical CSV** is the contract between stages: every bank format collapses into the same schema, so everything downstream (SQL, BI) is format-agnostic.

---

## The sample case

Ships with a **synthetic, anonymised** case - one account holder (`CRESCENT RIDGE SUPPLY`) reviewed across four banks for full-year 2023. The data is invented; the methodology mirrors real corporate reviews.

| Bank code | Institution               | Statement layout                 | Transactions |
| --------- | ------------------------- | -------------------------------- | ------------ |
| `GBB`     | Global Business Bank      | Debit / Credit columns           | 333          |
| `UKBB`    | UK Business Bank          | Paid in / Paid out               | 327          |
| `FNB`     | First National Bank       | Withdrawals / Deposits           | 320          |
| `NBB`     | Northbridge Business Bank | single signed Amount             | 318          |

**Headline numbers**

- **1,298** transactions · turnover **$12.18M** (outflow **$8.47M** · inflow **$3.71M**).
- **27** suspicious transactions, all routed to **4** counterparties - together **~85%** of total outflow.
- **Vantage Global Solutions LLC** alone takes **49.6%** of outflow → a P1 concentration finding.
- **14** round-number outflows (exact multiples of 100,000) → structuring signal.

---

## Pipeline stages

| Stage | Tool                | File(s)                              | What it does                                                                 |
| ----- | ------------------- | ------------------------------------ | ---------------------------------------------------------------------------- |
| 1     | Python (pandas)     | `scripts/merge_statements.py`        | Auto-detects each statement's header row and layout; normalises dates and amounts; derives counterparty, direction, and a stable transaction id; writes one canonical CSV. |
| 2     | SQL Server / T-SQL  | `sql/01` · `sql/02` · `sql/03`       | Creates the schema, loads the CSV via a CRLF-safe `BULK INSERT`, then runs data-quality gates (row count, totals, per-bank counts, no double-sided rows). |
| 3     | SQL Server / T-SQL  | `sql/04_forensic_views.sql`          | Each finding (F1-F7) saved as a reusable view that always reflects the currently loaded data. |
| 4     | SQL + Power BI      | `sql/05_powerbi_feed.sql` · `.pbix`  | A single flat feed view shapes the data for the report; Power BI binds to it and aggregates with thin DAX. |

### Stage 1 - normalisation

`merge_statements.py` handles the messy part of any multi-bank review: every institution exports a different shape. It detects the header row per file, maps each layout onto a shared schema, strips bank-rail prefixes and reference codes from counterparty names, classifies each row as inflow or outflow, and hashes a deterministic `txn_id`. Output schema:

```
txn_id, Date, Bank, Vendor, Description, Debit, Credit, Direction
```

### Stage 2 - load and validate

The loader uses `ROWTERMINATOR = '0x0d0a'` (CRLF) so the final column never truncates, and `03_validate_load.sql` fails loudly if the load drifts from the expected 1,298 rows / known totals / per-bank counts.

---

## Detection logic

Each finding is an independent, tunable SQL rule. Thresholds are documented in the view headers.

| ID | Finding                          | Rule                                                                 |
| -- | -------------------------------- | -------------------------------------------------------------------- |
| F1 | **Concentration**                | A counterparty receiving **> 25%** of total outflow.                 |
| F2 | **Round numbers**                | Outflow whose amount is an **exact multiple of 100,000** (structuring). |
| F3 | **Duplicate large payments**     | Same counterparty + same amount repeated, where amount **≥ 50,000**. |
| F4 | **High-value / low-frequency**   | Counterparties with **average payment ≥ 50,000** - isolates the 4 outliers cleanly from normal vendors (whose averages sit in the $1k-10k range). |
| F5 | **Monthly flows**                | Inflow / outflow per month plus the share that is suspicious.        |
| F6+F7 | **Unified suspicious list**   | The 27 transactions, each tagged with the reason(s) it was flagged.  |

**Feed flags** (in `vw_powerbi_feed`, calibrated to the case - 27 suspicious / 14 round):

- `IsSuspicious` - outflow to a high-value / low-frequency counterparty (F4).
- `IsRoundNumber` - exact multiple of 100,000 (F2).
- `IsNewCounterparty` - counterparty **first seen after the first month** of the period (a vendor that appears mid-review rather than at the opening balance).

---

## SQL views

All in `sql/04_forensic_views.sql` (analysis layer) and `sql/05_powerbi_feed.sql` (report feed):

| View                              | Purpose                                              |
| --------------------------------- | ---------------------------------------------------- |
| `vw_counterparty_summary`         | Base profile of every outflow counterparty (volume, total, average, % of outflow). |
| `vw_f1_concentration`             | Counterparties above the 25% concentration threshold. |
| `vw_f2_round_numbers`             | Round-number outflows.                               |
| `vw_f3_duplicate_payments`        | Repeated large payments to the same counterparty.    |
| `vw_f4_suspicious_counterparties` | The high-value / low-frequency outliers (the 4).     |
| `vw_f5_monthly_flows`             | Monthly inflow / outflow and suspicious share.       |
| `vw_suspicious_transactions`      | The unified list of 27, with a reason per row.       |
| `vw_powerbi_feed`                 | Flat, presentation-shaped feed for Power BI.         |

A companion file, `sql/04_forensic_queries.sql`, holds the same findings as standalone queries - useful for stepping through the logic before it is wrapped into views.

---

## dbt layer

The same detection logic is also packaged as a **dbt project** (`dbt/`): the same SQL, managed by dbt on top of `dbo.transactions`. Dependency order is resolved automatically through `ref()`, thresholds are project variables, and data quality is enforced by tests instead of manual checks.

```
source: dbo.transactions
        └─ stg_transactions ─┬─ counterparty_summary ─┬─ f1_concentration
                             │                        └─ f4_suspicious_counterparties ─→ f5_monthly_flows
                             ├─ f2_round_numbers
                             ├─ f3_duplicate_payments
                             ├─ suspicious_transactions
                             └─ powerbi_feed   (alias: vw_powerbi_feed → Power BI reads this)
```

Run it (after the table is loaded):

```bash
pip install dbt-sqlserver
# copy dbt/profiles.example.yml → ~/.dbt/profiles.yml and set your server
cd dbt
dbt run     # builds 9 models in dependency order
dbt test    # 22 data-quality tests
dbt docs generate && dbt docs serve   # docs site + clickable lineage graph
```

`dbt test` enforces, among others, that `txn_id` is unique and not null, and that `direction` only ever holds `inflow` / `outflow` - the assertions that used to live in `03_validate_load.sql`. See [`dbt/README.md`](dbt/README.md) for details.

---

## Dashboard

Power BI connects directly to `dbo.vw_powerbi_feed` (SQL Server connector) rather than a flat file, so a refresh re-runs the whole detection layer. The report keeps the KPI strip, monthly cash-flow + suspicious trend, risk-by-account ranking, top counterparties, the per-counterparty activity timeline, and the amount-vs-frequency outlier scatter. Because the heavy logic is in SQL, the DAX layer is limited to aggregation and labelling.

A dashboard-only version of this case lives in [bank-transaction-analysis](https://github.com/IrinaTok11/bank-transaction-analysis).

---

## Screenshots

[![Dashboard](assets/dashboard_cover.png)](assets/dashboard_cover.png)

---

## Project structure

```
forensic-bank-statement-review
├─ input_sample/                       # 4 synthetic statements - one per bank layout
│  ├─ GBB.xlsx                          # Global Business Bank      - Debit / Credit
│  ├─ UKBB.xlsx                         # UK Business Bank          - Paid in / Paid out
│  ├─ FNB.xlsx                          # First National Bank       - Withdrawals / Deposits
│  └─ NBB.xlsx                          # Northbridge Business Bank - single signed Amount
├─ scripts/
│  └─ merge_statements.py               # normalises 4 layouts → one canonical table
├─ output_sample/
│  └─ clean_transactions.csv            # canonical output (1,298 rows)
├─ sql/
│  ├─ 01_create_tables.sql              # database + dbo.transactions schema
│  ├─ 02_load_clean_data.sql            # CRLF-safe BULK INSERT loader
│  ├─ 03_validate_load.sql              # data-quality gates
│  ├─ 04_forensic_queries.sql           # findings as standalone queries (walkthrough)
│  ├─ 04_forensic_views.sql             # findings wrapped as reusable views
│  └─ 05_powerbi_feed.sql               # vw_powerbi_feed - flat feed for Power BI
├─ dbt/                                  # same logic as a managed dbt project
│  ├─ dbt_project.yml                    # config + tunable threshold variables
│  ├─ profiles.example.yml               # connection template (no secrets)
│  └─ models/
│     ├─ staging/stg_transactions.sql    # typed entry point + source tests
│     └─ marts/                          # counterparty_summary, f1-f5, suspicious, powerbi_feed
├─ assets/
│  └─ dashboard_cover.png               # dashboard screenshot
├─ report/                              # (optional) anonymised case-study notes
├─ forensic-bank-statement-review.pbix  # dashboard (reads from vw_powerbi_feed)
├─ requirements.txt
├─ .gitignore
├─ LICENSE
└─ README.md
```

---

## Getting started

### Prerequisites

- Python 3.10+ (`pip install -r requirements.txt`).
- SQL Server (Express is fine) + SQL Server Management Studio.
- Power BI Desktop (Windows).

### Run the pipeline

1. **Clone**
   `git clone https://github.com/IrinaTok11/forensic-bank-statement-review`
2. **Normalise** the statements:
   `python scripts/merge_statements.py --input input_sample --output output_sample/clean_transactions.csv`
3. **Build the database** - in SSMS, run in order: `01_create_tables.sql` → `02_load_clean_data.sql` (set the CSV path) → `03_validate_load.sql` (should report 1,298 rows) → `04_forensic_views.sql` → `05_powerbi_feed.sql`.
4. **Open the report** - open `forensic-bank-statement-review.pbix`, point the SQL Server source to your server / `forensic_review` database, and **Refresh**.

---

## Adapting to a new client

1. Replace the files in `input_sample/` with the client's statements (the script handles the four supported layouts; add a mapping for a new one if needed).
2. Re-run `merge_statements.py` - you get a fresh canonical CSV.
3. In SSMS, `TRUNCATE TABLE dbo.transactions;` then re-run the `BULK INSERT`.
4. **Refresh** Power BI. The views and report adapt automatically to the new volume, period, and bank count.

The canonical CSV is the only hand-off point - nothing downstream cares which banks or formats the data came from.

---

## Data and privacy

- Ships with **synthetic / anonymised** sample data only.
- Real statements and counterparty identifiers stay **local and out of version control** - `.gitignore` excludes `data/`, `raw/`, and `client_*` paths by default.
- The detection thresholds in this repo are calibrated to the sample case; recalibrate them for real portfolios.

---

## Roadmap

- **Microsoft Fabric** version of the same pipeline (Lakehouse + Direct Lake).
- **Evidence pack**: export the flagged transaction list as a PDF for case files.
- **Counterparty network graph** and **velocity alerts** (frequency spikes per account).

---

## License

This project is available under the **MIT License**. See [LICENSE](LICENSE).

---

## Contact

**IRINA TOKMIANINA** - Financial / BI Analyst
LinkedIn: [linkedin.com/in/tokmianina](https://www.linkedin.com/in/tokmianina/) · Email: <irinatokmianina@gmail.com>
