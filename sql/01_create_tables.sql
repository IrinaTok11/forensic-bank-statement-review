/* ============================================================================
   01_create_tables.sql  ·  SQL Server (T-SQL)
   Creates the analysis database and the typed transactions table that the
   Python layer's clean_transactions.csv loads into.

   Column types are sized from the locked CSV schema:
     txn_id 12 chars · Vendor <=29 · Description <=62 · amounts <= 500,000
   Run this first, in SSMS, against your local instance.
   ============================================================================ */

IF DB_ID('forensic_review') IS NULL
    CREATE DATABASE forensic_review;
GO

USE forensic_review;
GO

/* Idempotent: drop and recreate so the script can be re-run cleanly. */
IF OBJECT_ID('dbo.transactions', 'U') IS NOT NULL
    DROP TABLE dbo.transactions;
GO

CREATE TABLE dbo.transactions (
    txn_id       CHAR(12)        NOT NULL,   -- deterministic hash from the Python layer
    txn_date     DATE            NOT NULL,   -- CSV column "Date" (ISO yyyy-mm-dd); renamed to avoid the reserved word
    bank         NVARCHAR(100)   NOT NULL,   -- source filename without extension (e.g. GBB / UKBB / FNB / NBB)
    vendor       NVARCHAR(150)   NULL,       -- cleaned counterparty name (grouping key)
    description  NVARCHAR(400)   NULL,       -- full original narrative (kept for keyword forensics)
    debit        DECIMAL(15, 2)  NOT NULL CONSTRAINT df_debit  DEFAULT (0),  -- outflow
    credit       DECIMAL(15, 2)  NOT NULL CONSTRAINT df_credit DEFAULT (0),  -- inflow
    direction    VARCHAR(7)      NOT NULL,   -- 'inflow' | 'outflow'

    CONSTRAINT pk_transactions PRIMARY KEY (txn_id),

    /* Forensic invariants enforced at the database level, not just trusted from the file. */
    CONSTRAINT ck_direction        CHECK (direction IN ('inflow', 'outflow')),
    CONSTRAINT ck_not_double_sided CHECK (NOT (debit > 0 AND credit > 0)),
    CONSTRAINT ck_not_empty        CHECK (debit > 0 OR credit > 0)
);
GO

/* Helpful indexes for the forensic queries that follow (grouping + time slicing). */
CREATE INDEX ix_transactions_vendor    ON dbo.transactions (vendor);
CREATE INDEX ix_transactions_date      ON dbo.transactions (txn_date);
CREATE INDEX ix_transactions_bank      ON dbo.transactions (bank);
GO

PRINT 'Table dbo.transactions created. Next: run 02_load_clean_data.sql';
GO
