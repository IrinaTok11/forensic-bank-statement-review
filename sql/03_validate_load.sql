/* ============================================================================
   03_validate_load.sql  ·  SQL Server (T-SQL)
   Data-quality gate. Run after loading. Every check has an EXPECTED value in
   the comment - if reality matches, the load is sound and we move to analysis.
   ============================================================================ */

USE forensic_review;
GO

-- 1. Row count                      EXPECT: 1298
SELECT COUNT(*) AS row_count
FROM dbo.transactions;

-- 2. Money totals                   EXPECT: outflow 8,468,393.60 | inflow 3,710,336.37
SELECT
    CAST(SUM(debit)  AS DECIMAL(18, 2)) AS total_outflow,
    CAST(SUM(credit) AS DECIMAL(18, 2)) AS total_inflow
FROM dbo.transactions;

-- 3. Nulls in key columns           EXPECT: all zeros
SELECT
    SUM(CASE WHEN txn_id   IS NULL THEN 1 ELSE 0 END) AS null_txn_id,
    SUM(CASE WHEN txn_date IS NULL THEN 1 ELSE 0 END) AS null_date,
    SUM(CASE WHEN bank     IS NULL THEN 1 ELSE 0 END) AS null_bank
FROM dbo.transactions;

-- 4. Duplicate txn_id               EXPECT: 0 rows returned
SELECT txn_id, COUNT(*) AS n
FROM dbo.transactions
GROUP BY txn_id
HAVING COUNT(*) > 1;

-- 5. Double-sided rows              EXPECT: 0  (also blocked by CHECK constraint)
SELECT COUNT(*) AS double_sided_rows
FROM dbo.transactions
WHERE debit > 0 AND credit > 0;

-- 6. Empty rows                     EXPECT: 0
SELECT COUNT(*) AS empty_rows
FROM dbo.transactions
WHERE debit = 0 AND credit = 0;

-- 7. Direction domain               EXPECT: only 'inflow' and 'outflow'
SELECT direction, COUNT(*) AS n
FROM dbo.transactions
GROUP BY direction;

-- 8. Per-bank counts                EXPECT: GBB 333 | UKBB 327 | FNB 320 | NBB 318
SELECT bank, COUNT(*) AS n
FROM dbo.transactions
GROUP BY bank
ORDER BY n DESC;

-- 9. Date range                     EXPECT: 2023-01-01 .. 2023-12-31
SELECT MIN(txn_date) AS first_date, MAX(txn_date) AS last_date
FROM dbo.transactions;
GO
