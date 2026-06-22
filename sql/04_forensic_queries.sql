/* ============================================================================
   04_forensic_queries.sql  ·  SQL Server (T-SQL)
   The analytical core. Each finding is a VIEW so it can be re-used by Power BI
   and re-run on any loaded case without copy-paste. CTEs + window functions.

   TUNABLE THRESHOLDS (documented, not buried):
     - Concentration flag .......... counterparty > 25% of total outflow
     - Outlier counterparty ........ average payment >= 50,000
                                      (population norm is ~2k-10k; the flagged
                                       entities average 87k-350k -> clear gap)
     - Round-number / structuring .. outflow divisible by 100,000
     - Duplicate window ............ same vendor + amount within 7 days

   Cross-check after running (matches the Power BI dashboard):
     suspicious transactions = 27 | round numbers = 14 | top concentration = Vantage 49.6%
   ============================================================================ */

USE forensic_review;
GO

/* ---------- BASE: per-counterparty outflow profile ------------------------- */
CREATE OR ALTER VIEW dbo.vw_counterparty_summary AS
SELECT
    vendor,
    COUNT(*)                                                              AS txn_count,
    SUM(debit)                                                            AS total_outflow,
    AVG(debit)                                                            AS avg_payment,
    MAX(debit)                                                            AS max_payment,
    MIN(txn_date)                                                         AS first_seen,
    MAX(txn_date)                                                         AS last_seen,
    CAST(SUM(debit) * 100.0 / SUM(SUM(debit)) OVER () AS DECIMAL(5, 2))    AS pct_of_outflow
FROM dbo.transactions
WHERE direction = 'outflow'
GROUP BY vendor;
GO

/* ---------- F1: counterparty concentration > 25% (the P1 finding) ---------- */
CREATE OR ALTER VIEW dbo.vw_f1_concentration AS
SELECT vendor, txn_count, total_outflow, pct_of_outflow
FROM dbo.vw_counterparty_summary
WHERE pct_of_outflow > 25.0;
GO
-- EXPECT: VANTAGE GLOBAL SOLUTIONS LLC  ~49.6%

/* ---------- F2: round-number payments (structuring signal) ----------------- */
CREATE OR ALTER VIEW dbo.vw_f2_round_numbers AS
SELECT txn_id, txn_date, bank, vendor, debit
FROM dbo.transactions
WHERE direction = 'outflow'
  AND debit % 100000 = 0;
GO
-- EXPECT: 14 rows

/* ---------- F3: duplicate payments (same vendor + amount, <= 7 days) -------- */
CREATE OR ALTER VIEW dbo.vw_f3_duplicate_payments AS
SELECT
    a.txn_id   AS txn_id_1,
    b.txn_id   AS txn_id_2,
    a.vendor,
    a.debit,
    a.txn_date AS date_1,
    b.txn_date AS date_2,
    ABS(DATEDIFF(DAY, a.txn_date, b.txn_date)) AS days_apart
FROM dbo.transactions a
JOIN dbo.transactions b
  ON  a.vendor = b.vendor
  AND a.debit  = b.debit
  AND a.debit  > 0
  AND a.txn_id < b.txn_id                                  -- each pair once
  AND ABS(DATEDIFF(DAY, a.txn_date, b.txn_date)) <= 7;
GO

/* ---------- F4: high-value, low-frequency outlier counterparties ----------- */
/* These are the suspicious ENTITIES: huge average payment, few transactions,
   money only ever flows TO them. This is the "amount vs frequency" scatter.   */
CREATE OR ALTER VIEW dbo.vw_f4_outlier_counterparties AS
SELECT
    cs.vendor, cs.txn_count, cs.total_outflow, cs.avg_payment, cs.pct_of_outflow,
    cs.first_seen, cs.last_seen
FROM dbo.vw_counterparty_summary cs
WHERE cs.avg_payment >= 50000
  AND cs.vendor NOT IN (SELECT vendor FROM dbo.transactions WHERE direction = 'inflow');  -- outflow-only
GO
-- EXPECT: Vantage, Delta, Pacific Rim, Sunrise (4 entities)

/* ---------- F5: monthly flows + spike vs the yearly average ---------------- */
CREATE OR ALTER VIEW dbo.vw_f5_monthly_flows AS
WITH monthly AS (
    SELECT
        DATEFROMPARTS(YEAR(txn_date), MONTH(txn_date), 1) AS month_start,
        SUM(credit) AS inflow,
        SUM(debit)  AS outflow
    FROM dbo.transactions
    GROUP BY DATEFROMPARTS(YEAR(txn_date), MONTH(txn_date), 1)
)
SELECT
    month_start,
    inflow,
    outflow,
    CAST(AVG(outflow) OVER () AS DECIMAL(15, 2))                          AS avg_monthly_outflow,
    CAST(outflow * 1.0 / NULLIF(AVG(outflow) OVER (), 0) AS DECIMAL(5, 2)) AS outflow_vs_avg
FROM monthly;
GO

/* ---------- F6 + F7: suspicious transaction roll-up ------------------------ */
/* A counterparty is suspicious if it is a high-value/low-frequency outlier (F4).
   Every transaction to such a counterparty is then flagged, with the reason.   */
CREATE OR ALTER VIEW dbo.vw_suspicious_transactions AS
SELECT
    t.txn_id,
    t.txn_date,
    t.bank,
    t.vendor,
    t.debit,
    CONCAT(
        CASE WHEN cs.pct_of_outflow > 25      THEN 'concentration>25%; '   ELSE '' END,
        CASE WHEN t.debit % 100000 = 0        THEN 'round-number; '        ELSE '' END,
        'high-value low-frequency counterparty'
    ) AS reason
FROM dbo.transactions t
JOIN dbo.vw_f4_outlier_counterparties f ON f.vendor = t.vendor
JOIN dbo.vw_counterparty_summary      cs ON cs.vendor = t.vendor
WHERE t.direction = 'outflow';
GO
-- EXPECT: 27 rows

/* ============================================================================
   CROSS-CHECK BLOCK - run these to confirm the figures match the dashboard.
   ============================================================================ */

-- KPI cards
SELECT
    CAST(SUM(debit) + SUM(credit) AS DECIMAL(18,2)) AS total_turnover,   -- ~12.18M
    COUNT(*)                                        AS total_transactions, -- 1298
    (SELECT COUNT(*) FROM dbo.vw_suspicious_transactions) AS suspicious_count, -- 27
    COUNT(DISTINCT bank)                            AS banks_monitored,    -- 4
    (SELECT COUNT(*) FROM dbo.vw_f2_round_numbers)  AS round_numbers       -- 14
FROM dbo.transactions;

-- Top concentration (F1)
SELECT * FROM dbo.vw_f1_concentration ORDER BY pct_of_outflow DESC;

-- The 4 suspicious counterparties (F4) and their share
SELECT * FROM dbo.vw_f4_outlier_counterparties ORDER BY total_outflow DESC;

-- Headline: how much of ALL outflow leaks to the flagged 4
SELECT
    CAST(SUM(total_outflow) AS DECIMAL(18,2)) AS flagged_outflow,         -- ~7.18M
    CAST(SUM(pct_of_outflow) AS DECIMAL(5,2)) AS flagged_pct_of_outflow   -- ~84.7%
FROM dbo.vw_f4_outlier_counterparties;
GO
