/* =====================================================================
   PHASE 1: the database, the staging table, and the load from the extract
   =====================================================================
   Run this before sql/central_superstore_warehouse.sql, which starts at
   phase 2 and expects dbo.Central_Superstore to exist and be loaded.

   Set @CsvPath below to the extract's full path as the SQL Server service
   account sees it. BULK INSERT reads the file on the server, not on the
   client, so a path on the workstation running SSMS will not work unless
   SQL Server is on that workstation.
   ===================================================================== */

IF DB_ID('Central_Superstore') IS NULL
    CREATE DATABASE Central_Superstore;
GO

USE Central_Superstore;
GO

/* ---------------------------------------------------------------------
   The raw landing table: every column as text, exactly as the file
   carries it. The extract's dates are dd-mm-yy with two-digit years, and
   the server would read that as mm-dd-yy under its default language, so
   the file lands as text and the typed staging table parses it below.
   --------------------------------------------------------------------- */

IF OBJECT_ID('dbo.Central_Superstore_raw', 'U') IS NOT NULL
    DROP TABLE dbo.Central_Superstore_raw;
GO

CREATE TABLE dbo.Central_Superstore_raw (
    Row_ID          VARCHAR(10)  NULL,
    Order_ID        VARCHAR(30)  NULL,
    Order_Date      VARCHAR(20)  NULL,
    Ship_Date       VARCHAR(20)  NULL,
    Ship_Mode       VARCHAR(40)  NULL,
    Customer_ID     VARCHAR(20)  NULL,
    Customer_Name   VARCHAR(100) NULL,
    Segment         VARCHAR(30)  NULL,
    Country         VARCHAR(50)  NULL,
    City            VARCHAR(60)  NULL,
    State           VARCHAR(40)  NULL,
    Postal_Code     VARCHAR(15)  NULL,
    Region          VARCHAR(30)  NULL,
    Product_ID      VARCHAR(50)  NULL,
    Category        VARCHAR(50)  NULL,
    Sub_Category    VARCHAR(50)  NULL,
    Product_Name    VARCHAR(200) NULL,
    Sales           VARCHAR(30)  NULL,
    Quantity        VARCHAR(10)  NULL,
    Discount        VARCHAR(10)  NULL,
    Profit          VARCHAR(30)  NULL
);
GO

/* Load the extract. The file is UTF-8 with a byte-order mark, CRLF line
   endings, a header row, and quoted fields that contain commas and doubled
   quotes (in Product_Name), which FORMAT = 'CSV' handles. */

DECLARE @CsvPath NVARCHAR(400) = N'C:\central-superstore-sql-warehouse\data\Central_Superstore.csv';

DECLARE @sql NVARCHAR(MAX) =
    N'BULK INSERT dbo.Central_Superstore_raw FROM ' + QUOTENAME(@CsvPath, '''') + N'
      WITH (FORMAT = ''CSV'', FIRSTROW = 2, FIELDTERMINATOR = '','',
            ROWTERMINATOR = ''0x0d0a'', CODEPAGE = ''65001'', TABLOCK);';

EXEC sys.sp_executesql @sql;
GO

/* ---------------------------------------------------------------------
   Pre-flight: every date must parse as dd-mm-yy and every number must
   convert. All four counts must be 0 and raw_rows must be 2,323 before
   the typed staging table is filled; anything else means the file was not
   parsed as expected and the build must not continue.
   --------------------------------------------------------------------- */

SELECT
    COUNT(*) AS raw_rows,
    SUM(CASE WHEN TRY_CONVERT(DATE, '20' + RIGHT(LTRIM(RTRIM(Order_Date)), 2) + '-'
                              + SUBSTRING(LTRIM(RTRIM(Order_Date)), 4, 2) + '-'
                              + LEFT(LTRIM(RTRIM(Order_Date)), 2)) IS NULL
             THEN 1 ELSE 0 END) AS unparsed_order_dates,
    SUM(CASE WHEN TRY_CONVERT(DATE, '20' + RIGHT(LTRIM(RTRIM(Ship_Date)), 2) + '-'
                              + SUBSTRING(LTRIM(RTRIM(Ship_Date)), 4, 2) + '-'
                              + LEFT(LTRIM(RTRIM(Ship_Date)), 2)) IS NULL
             THEN 1 ELSE 0 END) AS unparsed_ship_dates,
    SUM(CASE WHEN TRY_CONVERT(DECIMAL(12,4), LTRIM(RTRIM(Sales)))      IS NULL
               OR TRY_CONVERT(DECIMAL(12,4), LTRIM(RTRIM(Profit)))     IS NULL
               OR TRY_CONVERT(DECIMAL(5,4),  LTRIM(RTRIM(Discount)))   IS NULL
               OR TRY_CONVERT(INT,           LTRIM(RTRIM(Quantity)))   IS NULL
             THEN 1 ELSE 0 END) AS unparsed_numbers
FROM dbo.Central_Superstore_raw;
GO

/* ---------------------------------------------------------------------
   The typed staging table the rest of the build reads. Order_Date and
   Ship_Date are DATE, so phase 6 converts them to yyyyMMdd keys with
   FORMAT() and a misread date cannot reach the calendar silently.
   Sales and Profit are DECIMAL(12,4) because the extract carries four
   decimals (a line can be 5.5512); the fact table rounds to cents.
   --------------------------------------------------------------------- */

IF OBJECT_ID('dbo.Central_Superstore', 'U') IS NOT NULL
    DROP TABLE dbo.Central_Superstore;
GO

CREATE TABLE dbo.Central_Superstore (
    Row_ID          INT           NULL,
    Order_ID        VARCHAR(30)   NOT NULL,
    Order_Date      DATE          NOT NULL,
    Ship_Date       DATE          NOT NULL,
    Ship_Mode       VARCHAR(30)   NOT NULL,
    Customer_ID     VARCHAR(20)   NOT NULL,
    Customer_Name   VARCHAR(100)  NOT NULL,
    Segment         VARCHAR(30)   NOT NULL,
    Country         VARCHAR(50)   NOT NULL,
    City            VARCHAR(60)   NOT NULL,
    State           VARCHAR(40)   NOT NULL,
    Postal_Code     VARCHAR(15)   NOT NULL,
    Region          VARCHAR(30)   NOT NULL,
    Product_ID      VARCHAR(50)   NOT NULL,
    Category        VARCHAR(50)   NOT NULL,
    Sub_Category    VARCHAR(50)   NOT NULL,
    Product_Name    VARCHAR(200)  NOT NULL,
    Sales           DECIMAL(12,4) NOT NULL,
    Quantity        INT           NOT NULL,
    Discount        DECIMAL(5,4)  NOT NULL,
    Profit          DECIMAL(12,4) NOT NULL
);
GO

INSERT INTO dbo.Central_Superstore (
    Row_ID, Order_ID, Order_Date, Ship_Date, Ship_Mode,
    Customer_ID, Customer_Name, Segment,
    Country, City, State, Postal_Code, Region,
    Product_ID, Category, Sub_Category, Product_Name,
    Sales, Quantity, Discount, Profit
)
SELECT
    TRY_CONVERT(INT, LTRIM(RTRIM(Row_ID))),
    LTRIM(RTRIM(Order_ID)),
    TRY_CONVERT(DATE, '20' + RIGHT(LTRIM(RTRIM(Order_Date)), 2) + '-'
                     + SUBSTRING(LTRIM(RTRIM(Order_Date)), 4, 2) + '-'
                     + LEFT(LTRIM(RTRIM(Order_Date)), 2)),
    TRY_CONVERT(DATE, '20' + RIGHT(LTRIM(RTRIM(Ship_Date)), 2) + '-'
                     + SUBSTRING(LTRIM(RTRIM(Ship_Date)), 4, 2) + '-'
                     + LEFT(LTRIM(RTRIM(Ship_Date)), 2)),
    LTRIM(RTRIM(Ship_Mode)),
    LTRIM(RTRIM(Customer_ID)),
    LTRIM(RTRIM(Customer_Name)),
    LTRIM(RTRIM(Segment)),
    LTRIM(RTRIM(Country)),
    LTRIM(RTRIM(City)),
    LTRIM(RTRIM(State)),
    LTRIM(RTRIM(Postal_Code)),
    LTRIM(RTRIM(Region)),
    LTRIM(RTRIM(Product_ID)),
    LTRIM(RTRIM(Category)),
    LTRIM(RTRIM(Sub_Category)),
    LTRIM(RTRIM(Product_Name)),
    TRY_CONVERT(DECIMAL(12,4), LTRIM(RTRIM(Sales))),
    TRY_CONVERT(INT,           LTRIM(RTRIM(Quantity))),
    TRY_CONVERT(DECIMAL(5,4),  LTRIM(RTRIM(Discount))),
    TRY_CONVERT(DECIMAL(12,4), LTRIM(RTRIM(Profit)))
FROM dbo.Central_Superstore_raw;
GO

/* ---------------------------------------------------------------------
   Post-load check. Expected: 2,323 rows, 1,175 orders, sales
   501,239.8908 and profit 39,706.3625, which are the totals the README
   quotes from the extract. The fact table then rounds to cents, so phase 6
   gives 501,239.88 and 39,706.45.
   --------------------------------------------------------------------- */

SELECT
    (SELECT COUNT(*) FROM dbo.Central_Superstore_raw) AS raw_rows,
    (SELECT COUNT(*) FROM dbo.Central_Superstore)     AS staging_rows,
    COUNT(DISTINCT Order_ID) AS orders,
    SUM(Sales)               AS sales,
    SUM(Profit)              AS profit,
    MIN(Order_Date)          AS first_order_date,
    MAX(Order_Date)          AS last_order_date
FROM dbo.Central_Superstore;
GO
