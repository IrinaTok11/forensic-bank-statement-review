/* ============================================================================
   02_load_clean_data.sql  ·  SQL Server (T-SQL)
   Loads clean_transactions.csv into dbo.transactions.

   TWO WAYS TO LOAD - pick one:

   (A) RECOMMENDED for a one-time local load - Import Flat File Wizard (GUI):
       In SSMS: right-click the  forensic_review  database
       -> Tasks -> Import Flat File... -> pick clean_transactions.csv
       -> on the "Modify Columns" step, set the target table to dbo.transactions
          (it already exists from script 01, so import INTO it).
       The wizard auto-detects the delimiter, encoding and line endings, so it
       sidesteps the CRLF/LF issue below entirely.

   (B) SCRIPTED / REPRODUCIBLE - BULK INSERT (this is what lives in the repo).
       Edit the file path on the FROM line to where the CSV sits on your machine.
       Requires SQL Server 2017+ for FORMAT = 'CSV'.
   ============================================================================ */

USE forensic_review;
GO

/* Start clean so the load is repeatable. */
TRUNCATE TABLE dbo.transactions;
GO

BULK INSERT dbo.transactions
FROM 'C:\data\forensic\clean_transactions.csv'   -- <-- CHANGE THIS to your local path
WITH (
    FORMAT          = 'CSV',     -- handles the header + any quoting (SQL Server 2017+)
    FIRSTROW        = 2,         -- skip the header row
    FIELDTERMINATOR = ',',
    ROWTERMINATOR   = '0x0a',    -- LF line endings. If the load errors or columns
                                 -- look shifted, the file is CRLF -> use '0x0d0a'
    TABLOCK,
    CHECK_CONSTRAINTS            -- enforce the forensic CHECKs from script 01 during load
);
GO

PRINT 'Load complete. Next: run 03_validate_load.sql to confirm the data quality gates.';
GO
