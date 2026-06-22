/* ============================================================================
   04_forensic_views.sql  ·  SQL Server (T-SQL)
   The analysis layer. Each finding from the walkthrough, saved as a VIEW so it
   is reusable and always reflects the currently loaded data. Power BI connects
   to these views.

   Run the whole file TOP TO BOTTOM once (order matters: the base view must be
   created before the views that build on it). Each CREATE VIEW is its own batch,
   separated by GO.

   Tunable thresholds: concentration > 25% of outflow | outlier counterparty
   avg payment >= 50,000 | round number divisible by 100,000.
   Cross-check: suspicious transactions = 27 | round numbers = 14 | top = Vantage 49.6%.
   ============================================================================ */

USE forensic_review;
GO

/* ---- BASE: profile of every outflow counterparty (F1 + F4 build on this) --- */
CREATE OR ALTER VIEW dbo.vw_counterparty_summary AS
SELECT
    vendor,
    COUNT(*)   AS payments,
    SUM(debit) AS total_paid,
    AVG(debit) AS avg_payment,
    CAST(SUM(debit) * 100.0 / SUM(SUM(debit)) OVER () AS DECIMAL(5, 2)) AS pct_of_outflow
FROM dbo.transactions
WHERE direction = 'outflow'
GROUP BY vendor;
GO

/* ---- F1: concentration > 25% of total outflow (the P1 finding) ------------ */
CREATE OR ALTER VIEW dbo.vw_f1_concentration AS
SELECT vendor, payments, total_paid, pct_of_outflow
FROM dbo.vw_counterparty_summary
WHERE pct_of_outflow > 25;
GO

/* ---- F2: round-number payments (structuring signal) ----------------------- */
CREATE OR ALTER VIEW dbo.vw_f2_round_numbers AS
SELECT txn_id, txn_date, bank, vendor, debit
FROM dbo.transactions
WHERE direction = 'outflow'
  AND debit % 100000 = 0;
GO

/* ---- F3: duplicate large payments (same vendor + amount, repeated) -------- */
CREATE OR ALTER VIEW dbo.vw_f3_duplicate_payments AS
SELECT vendor, debit, COUNT(*) AS times_paid
FROM dbo.transactions
WHERE direction = 'outflow'
  AND debit >= 50000
GROUP BY vendor, debit
HAVING COUNT(*) > 1;
GO

/* ---- F4: high-value, low-frequency outlier counterparties (the 4) --------- */
CREATE OR ALTER VIEW dbo.vw_f4_suspicious_counterparties AS
SELECT vendor, payments, total_paid, avg_payment, pct_of_outflow
FROM dbo.vw_counterparty_summary
WHERE avg_payment >= 50000;
GO

/* ---- F5: monthly flows + how much of each month is suspicious ------------- */
CREATE OR ALTER VIEW dbo.vw_f5_monthly_flows AS
SELECT
    DATEFROMPARTS(YEAR(t.txn_date), MONTH(t.txn_date), 1) AS month_start,
    SUM(t.credit) AS inflow,
    SUM(t.debit)  AS outflow,
    SUM(CASE WHEN sv.vendor IS NOT NULL THEN t.debit ELSE 0 END) AS suspicious_outflow
FROM dbo.transactions AS t
LEFT JOIN dbo.vw_f4_suspicious_counterparties AS sv
       ON sv.vendor = t.vendor
GROUP BY DATEFROMPARTS(YEAR(t.txn_date), MONTH(t.txn_date), 1);
GO

/* ---- F6 + F7: the unified suspicious transaction list (the 27) ------------ */
CREATE OR ALTER VIEW dbo.vw_suspicious_transactions AS
SELECT
    t.txn_id,
    t.txn_date,
    t.bank,
    t.vendor,
    t.debit,
    CONCAT(
        CASE WHEN cs.pct_of_outflow > 25 THEN 'concentration>25%; ' ELSE '' END,
        CASE WHEN t.debit % 100000 = 0   THEN 'round-number; '      ELSE '' END,
        'high-value low-frequency counterparty'
    ) AS reason
FROM dbo.transactions AS t
JOIN dbo.vw_counterparty_summary AS cs ON cs.vendor = t.vendor
WHERE t.direction = 'outflow'
  AND cs.avg_payment >= 50000;
GO

/* ============================================================================
   VERIFY - run these after creating the views (should match the dashboard).
   ============================================================================ */
SELECT COUNT(*) AS suspicious_transactions FROM dbo.vw_suspicious_transactions;  -- 27
SELECT COUNT(*) AS round_numbers           FROM dbo.vw_f2_round_numbers;         -- 14
SELECT * FROM dbo.vw_f1_concentration;                                           -- Vantage 49.6%
SELECT * FROM dbo.vw_f4_suspicious_counterparties ORDER BY total_paid DESC;      -- the 4
GO
