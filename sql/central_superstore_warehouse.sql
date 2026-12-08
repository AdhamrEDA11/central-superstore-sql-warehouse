use [Central_Superstore]

/* =====================================================================
   PHASE 2: Dimension Tables (DDL)
   ===================================================================== */

CREATE TABLE DimDate (
    DateKey     INT PRIMARY KEY,       -- format YYYYMMDD
    FullDate    DATE NOT NULL,
    DayNum      INT NOT NULL,
    MonthNum    INT NOT NULL,
    MonthName   VARCHAR(15) NOT NULL,
    Quarter     INT NOT NULL,
    Year        INT NOT NULL
);
GO

CREATE TABLE DimCustomer (
    CustomerKey     INT IDENTITY(1,1) PRIMARY KEY,
    Customer_ID     VARCHAR(20) NOT NULL UNIQUE,
    Customer_Name   VARCHAR(100) NOT NULL,
    Segment         VARCHAR(30) NOT NULL
);
GO

CREATE TABLE DimLocation (
    LocationKey     INT IDENTITY(1,1) PRIMARY KEY,
    Country         VARCHAR(50) NOT NULL,
    City            VARCHAR(50) NOT NULL,
    State           VARCHAR(50) NOT NULL,
    Postal_Code     VARCHAR(15) NOT NULL,
    Region          VARCHAR(30) NOT NULL
);
GO

CREATE TABLE DimProduct (
    ProductKey      INT IDENTITY(1,1) PRIMARY KEY,
    Product_ID      VARCHAR(50) NOT NULL UNIQUE,
    Category        VARCHAR(50) NOT NULL,
    Sub_Category    VARCHAR(50) NOT NULL,
    Product_Name    VARCHAR(150) NOT NULL
);
GO

CREATE TABLE DimShipMode (
    ShipModeKey     INT IDENTITY(1,1) PRIMARY KEY,
    Ship_Mode       VARCHAR(30) NOT NULL UNIQUE
);
GO

/* =====================================================================
   PHASE 3: Fact Table (DDL with foreign keys)
   ===================================================================== */

CREATE TABLE FactSales (
    SalesKey        INT IDENTITY(1,1) PRIMARY KEY,
    Order_ID        VARCHAR(30) NOT NULL,
    OrderDateKey    INT NOT NULL,
    ShipDateKey     INT NOT NULL,
    CustomerKey     INT NOT NULL,
    LocationKey     INT NOT NULL,
    ProductKey      INT NOT NULL,
    ShipModeKey     INT NOT NULL,
    Sales           DECIMAL(12,2) NOT NULL,
    Quantity        INT NOT NULL,
    Discount        DECIMAL(5,4) NOT NULL,
    Profit          DECIMAL(12,2) NOT NULL,
    CONSTRAINT FK_Fact_OrderDate  FOREIGN KEY (OrderDateKey) REFERENCES DimDate(DateKey),
    CONSTRAINT FK_Fact_ShipDate   FOREIGN KEY (ShipDateKey)  REFERENCES DimDate(DateKey),
    CONSTRAINT FK_Fact_Customer   FOREIGN KEY (CustomerKey)  REFERENCES DimCustomer(CustomerKey),
    CONSTRAINT FK_Fact_Location   FOREIGN KEY (LocationKey)  REFERENCES DimLocation(LocationKey),
    CONSTRAINT FK_Fact_Product    FOREIGN KEY (ProductKey)   REFERENCES DimProduct(ProductKey),
    CONSTRAINT FK_Fact_ShipMode   FOREIGN KEY (ShipModeKey)  REFERENCES DimShipMode(ShipModeKey)
);
GO

/* =====================================================================
   PHASE 4: Populate DimDate (date range covering the dataset)
   ===================================================================== */

DECLARE @StartDate DATE = '2013-01-01';
DECLARE @EndDate   DATE = '2017-12-31';

-- Clear FactSales first (TRUNCATE is fine here - nothing references FactSales)
TRUNCATE TABLE FactSales;
-- DimDate still has an incoming FK from FactSales constraint definition,
-- so TRUNCATE is blocked even with FactSales empty - use DELETE instead
DELETE FROM DimDate;

;WITH DateSeq AS (
    SELECT @StartDate AS FullDate
    UNION ALL
    SELECT DATEADD(DAY, 1, FullDate)
    FROM DateSeq
    WHERE FullDate < @EndDate
)
INSERT INTO DimDate (DateKey, FullDate, DayNum, MonthNum, MonthName, Quarter, Year)
SELECT
    CONVERT(INT, FORMAT(FullDate, 'yyyyMMdd'))     AS DateKey,
    FullDate,
    DAY(FullDate)                                  AS DayNum,
    MONTH(FullDate)                                AS MonthNum,
    DATENAME(MONTH, FullDate)                      AS MonthName,
    DATEPART(QUARTER, FullDate)                    AS Quarter,
    YEAR(FullDate)                                 AS Year
FROM DateSeq
OPTION (MAXRECURSION 0);
GO

/* =====================================================================
   PHASE 5: Populate Dimension Tables (from existing table, de-duplicated)
   ===================================================================== */

-- Clear dimension tables before re-populating. DELETE is used (not TRUNCATE)
-- because these tables have incoming FK constraints from FactSales, which
-- blocks TRUNCATE even while FactSales is empty
DELETE FROM DimCustomer;
DELETE FROM DimLocation;
DELETE FROM DimProduct;
DELETE FROM DimShipMode;

-- Same defensive deduplication as DimProduct: guard against a Customer_ID
-- appearing with slightly different Customer_Name/Segment across rows
;WITH CustomerDedup AS (
    SELECT
        Customer_ID, Customer_Name, Segment,
        ROW_NUMBER() OVER (PARTITION BY Customer_ID ORDER BY Customer_Name) AS rn
    FROM Central_Superstore
)
INSERT INTO DimCustomer (Customer_ID, Customer_Name, Segment)
SELECT Customer_ID, Customer_Name, Segment
FROM CustomerDedup
WHERE rn = 1;
GO

INSERT INTO DimLocation (Country, City, State, Postal_Code, Region)
SELECT DISTINCT Country, City, State, Postal_Code, Region
FROM Central_Superstore;
GO

-- Deduplicate by Product_ID only: the same Product_ID can appear with a
-- slightly different Product_Name across rows in this dataset, so a plain
-- SELECT DISTINCT on all 4 columns can produce two rows with the same
-- Product_ID, which violates the UNIQUE constraint and silently fails the
-- whole INSERT (leaving DimProduct, and then FactSales, empty)
;WITH ProductDedup AS (
    SELECT
        Product_ID, Category, Sub_Category, Product_Name,
        ROW_NUMBER() OVER (PARTITION BY Product_ID ORDER BY Product_Name) AS rn
    FROM Central_Superstore
)
INSERT INTO DimProduct (Product_ID, Category, Sub_Category, Product_Name)
SELECT Product_ID, Category, Sub_Category, Product_Name
FROM ProductDedup
WHERE rn = 1;
GO

INSERT INTO DimShipMode (Ship_Mode)
SELECT DISTINCT Ship_Mode
FROM Central_Superstore;
GO

/* =====================================================================
   PHASE 6: Populate Fact Table (join existing table to surrogate keys)
   ===================================================================== */

INSERT INTO FactSales (
    Order_ID, OrderDateKey, ShipDateKey, CustomerKey,
    LocationKey, ProductKey, ShipModeKey, Sales, Quantity, Discount, Profit
)
SELECT
    s.Order_ID,
    CONVERT(INT, FORMAT(s.Order_Date, 'yyyyMMdd')),
    CONVERT(INT, FORMAT(s.Ship_Date, 'yyyyMMdd')),
    c.CustomerKey,
    l.LocationKey,
    p.ProductKey,
    sm.ShipModeKey,
    s.Sales,
    s.Quantity,
    s.Discount,
    s.Profit
FROM Central_Superstore s
JOIN DimCustomer  c  ON c.Customer_ID = s.Customer_ID
JOIN DimLocation  l  ON l.Country = s.Country AND l.City = s.City
                     AND l.State = s.State AND l.Postal_Code = s.Postal_Code
JOIN DimProduct   p  ON p.Product_ID = s.Product_ID
JOIN DimShipMode  sm ON sm.Ship_Mode = s.Ship_Mode;
GO

/* =====================================================================
   PHASE 7: Indexing for Query Optimization
   ===================================================================== */

CREATE NONCLUSTERED INDEX IX_Fact_OrderDateKey ON FactSales(OrderDateKey);
CREATE NONCLUSTERED INDEX IX_Fact_CustomerKey  ON FactSales(CustomerKey);
CREATE NONCLUSTERED INDEX IX_Fact_ProductKey   ON FactSales(ProductKey);
CREATE NONCLUSTERED INDEX IX_Fact_LocationKey  ON FactSales(LocationKey);
GO
/* =====================================================================
   PHASE 8: Advanced Query Examples
   ===================================================================== */

-- 8.1 JOIN: Sales and profit by category and region
SELECT
    p.Category,
    l.Region,
    SUM(f.Sales)   AS TotalSales,
    SUM(f.Profit)  AS TotalProfit
FROM FactSales f
JOIN DimProduct p  ON p.ProductKey = f.ProductKey
JOIN DimLocation l ON l.LocationKey = f.LocationKey
GROUP BY p.Category, l.Region
ORDER BY TotalSales DESC;
GO

-- 8.2 SUBQUERY: Customers whose total sales exceed the overall average
SELECT c.Customer_Name, SUM(f.Sales) AS CustomerSales
FROM FactSales f
JOIN DimCustomer c ON c.CustomerKey = f.CustomerKey
GROUP BY c.Customer_Name
HAVING SUM(f.Sales) > (
    SELECT AVG(CustTotal) FROM (
        SELECT SUM(Sales) AS CustTotal
        FROM FactSales
        GROUP BY CustomerKey
    ) AS AvgSub
)
ORDER BY CustomerSales DESC;
GO

-- 8.3 CTE: Monthly sales trend with running total
WITH MonthlySales AS (
    SELECT
        d.Year,
        d.MonthNum,
        d.MonthName,
        SUM(f.Sales) AS MonthSales
    FROM FactSales f
    JOIN DimDate d ON d.DateKey = f.OrderDateKey
    GROUP BY d.Year, d.MonthNum, d.MonthName
)
SELECT
    Year,
    MonthName,
    MonthSales,
    SUM(MonthSales) OVER (PARTITION BY Year ORDER BY MonthNum) AS RunningTotal
FROM MonthlySales
ORDER BY Year, MonthNum;
GO

-- 8.4 CASE: Profitability classification per order line
SELECT
    f.SalesKey,
    f.Sales,
    f.Profit,
    CASE
        WHEN f.Profit < 0            THEN 'Loss'
        WHEN f.Profit BETWEEN 0 AND 50 THEN 'Low Margin'
        WHEN f.Profit BETWEEN 50.01 AND 200 THEN 'Medium Margin'
        ELSE 'High Margin'
    END AS ProfitTier
FROM FactSales f;
GO

-- 8.5 CTE + Window Function: Top 5 products by profit per category
WITH RankedProducts AS (
    SELECT
        p.Category,
        p.Product_Name,
        SUM(f.Profit) AS TotalProfit,
        RANK() OVER (PARTITION BY p.Category ORDER BY SUM(f.Profit) DESC) AS ProfitRank
    FROM FactSales f
    JOIN DimProduct p ON p.ProductKey = f.ProductKey
    GROUP BY p.Category, p.Product_Name
)
SELECT * FROM RankedProducts WHERE ProfitRank <= 5;
GO

/* =====================================================================
   PHASE 9: Views for KPI Monitoring
   ===================================================================== */

CREATE VIEW vw_KPI_ProfitMargin AS
SELECT
    p.Category,
    SUM(f.Sales)                                  AS TotalSales,
    SUM(f.Profit)                                 AS TotalProfit,
    CAST(SUM(f.Profit) * 100.0 / NULLIF(SUM(f.Sales), 0) AS DECIMAL(5,2)) AS ProfitMarginPct
FROM FactSales f
JOIN DimProduct p ON p.ProductKey = f.ProductKey
GROUP BY p.Category;
GO

CREATE VIEW vw_KPI_CustomerBehavior AS
SELECT
    c.Segment,
    COUNT(DISTINCT f.Order_ID)   AS OrderCount,
    SUM(f.Sales)                 AS TotalSales,
    AVG(f.Discount)              AS AvgDiscount
FROM FactSales f
JOIN DimCustomer c ON c.CustomerKey = f.CustomerKey
GROUP BY c.Segment;
GO

CREATE VIEW vw_KPI_SalesTrend AS
SELECT
    d.Year,
    d.MonthNum,
    d.MonthName,
    SUM(f.Sales)  AS MonthlySales,
    SUM(f.Profit) AS MonthlyProfit
FROM FactSales f
JOIN DimDate d ON d.DateKey = f.OrderDateKey
GROUP BY d.Year, d.MonthNum, d.MonthName;
GO

/* =====================================================================
   PHASE 10: Stored Procedures for KPI Calculations
   ===================================================================== */

CREATE PROCEDURE usp_GetProfitMarginByCategory
    @Category VARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT *
    FROM vw_KPI_ProfitMargin
    WHERE (@Category IS NULL OR Category = @Category);
END
GO

CREATE PROCEDURE usp_GetSalesTrendByYear
    @Year INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT *
    FROM vw_KPI_SalesTrend
    WHERE Year = @Year
    ORDER BY MonthNum;
END
GO

CREATE PROCEDURE usp_GetTopCustomers
    @TopN INT = 10
AS
BEGIN
    SET NOCOUNT ON;
    SELECT TOP (@TopN)
        c.Customer_Name,
        SUM(f.Sales) AS TotalSales
    FROM FactSales f
    JOIN DimCustomer c ON c.CustomerKey = f.CustomerKey
    GROUP BY c.Customer_Name
    ORDER BY TotalSales DESC;
END
GO

/* =====================================================================
   PHASE 11: Analytical Reports
   ===================================================================== */

-- 11.1 Report: Profitability by category and sub-category
SELECT
    p.Category,
    p.Sub_Category,
    SUM(f.Sales)  AS TotalSales,
    SUM(f.Profit) AS TotalProfit,
    CAST(SUM(f.Profit) * 100.0 / NULLIF(SUM(f.Sales), 0) AS DECIMAL(5,2)) AS ProfitMarginPct
FROM FactSales f
JOIN DimProduct p ON p.ProductKey = f.ProductKey
GROUP BY p.Category, p.Sub_Category
ORDER BY TotalProfit DESC;
GO

-- 11.2 Report: Customer behavior by segment and region
SELECT
    c.Segment,
    l.Region,
    COUNT(DISTINCT f.Order_ID) AS OrderCount,
    SUM(f.Sales)               AS TotalSales,
    AVG(f.Discount)            AS AvgDiscount
FROM FactSales f
JOIN DimCustomer c ON c.CustomerKey = f.CustomerKey
JOIN DimLocation l ON l.LocationKey = f.LocationKey
GROUP BY c.Segment, l.Region
ORDER BY TotalSales DESC;
GO

-- 11.3 Report: Sales trend year-over-year growth
WITH YearlySales AS (
    SELECT d.Year, SUM(f.Sales) AS YearSales
    FROM FactSales f
    JOIN DimDate d ON d.DateKey = f.OrderDateKey
    GROUP BY d.Year
)
SELECT
    Year,
    YearSales,
    LAG(YearSales) OVER (ORDER BY Year) AS PrevYearSales,
    CAST((YearSales - LAG(YearSales) OVER (ORDER BY Year)) * 100.0
        / NULLIF(LAG(YearSales) OVER (ORDER BY Year), 0) AS DECIMAL(6,2)) AS GrowthPct
FROM YearlySales
ORDER BY Year;
GO