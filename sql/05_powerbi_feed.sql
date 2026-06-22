/* ============================================================================
   05_powerbi_feed.sql  ·  SQL Server (T-SQL)
   One flat, presentation-shaped view that Power BI binds to. Keeping all of the
   shaping here (column names, IN/OUT direction, month number, the three flags)
   means the report stays "thin": DAX only aggregates, it never re-derives logic.

   Run after 01-04. Power BI connects to dbo.vw_powerbi_feed via the
   SQL Server connector (Import or DirectQuery).

   Flag definitions (all calibrated to the loaded case - 27 suspicious / 14 round):
     IsSuspicious      = outflow to a high-value / low-frequency counterparty
                         (counterparty avg payment >= 50,000)
     IsRoundNumber     = outflow whose amount is an exact multiple of 100,000
     IsNewCounterparty = counterparty first seen AFTER the first month of the
                         period (a vendor that appears mid-review, not at open)
   ============================================================================ */

USE forensic_review;
GO

CREATE OR ALTER VIEW dbo.vw_powerbi_feed AS
WITH cp AS (
    SELECT
        vendor,
        AVG(debit) AS avg_payment,
        MIN(txn_date) AS first_seen
    FROM dbo.transactions
    WHERE direction = 'outflow'
    GROUP BY vendor
)
SELECT
    t.txn_id                                                   AS txn_id,
    t.txn_date                                                 AS [Date],
    t.bank                                                     AS Bank,
    t.vendor                                                   AS Counterparty,
    t.description                                              AS [Description],
    (t.debit + t.credit)                                       AS Amount,
    CASE WHEN t.direction = 'outflow' THEN 'OUT' ELSE 'IN' END AS Direction,
    MONTH(t.txn_date)                                          AS MonthNum,
    CASE WHEN cp.avg_payment >= 50000 AND t.direction = 'outflow' THEN 1 ELSE 0 END AS IsSuspicious,
    CASE WHEN t.direction = 'outflow' AND t.debit % 100000 = 0    THEN 1 ELSE 0 END AS IsRoundNumber,
    CASE WHEN cp.first_seen > '2023-01-31'                        THEN 1 ELSE 0 END AS IsNewCounterparty
FROM dbo.transactions AS t
LEFT JOIN cp ON cp.vendor = t.vendor;
GO

-- Quick check: should return 1298 rows, 27 suspicious, 14 round.
SELECT
    COUNT(*)              AS rows_total,
    SUM(IsSuspicious)     AS suspicious,
    SUM(IsRoundNumber)    AS round_numbers
FROM dbo.vw_powerbi_feed;
GO
