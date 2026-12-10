[![The cover of the Central Superstore Analysis & Design document](images/00-analysis-and-design.png)](docs/analysis-and-design.pdf)

**[Read the Analysis & Design document (PDF)](docs/analysis-and-design.pdf)** · 32 pages, with the analysis, the design of the database and its query layer, and how each figure was validated

# Central Superstore

One flat sales extract turned into a SQL Server database. The extract lands in a staging table; everything after that is modelling: one fact table, five dimensions on surrogate keys, a generated calendar, deduplicated loading, four indexes, and a query layer of five analytical queries, three KPI views and three stored procedures.

[![The cover of the Central Superstore case study](images/00-cover.png)](docs/case-study.pdf)

**[Read the case study (PDF)](docs/case-study.pdf)** · 13 pages, with the schema, the numbers and the limits

![The star schema in SQL Server: one fact table and five dimensions on surrogate keys.](images/01-model-diagram.png)

*The star schema in SQL Server: one fact table and five dimensions on surrogate keys.*

**The question.** What does it take to make one flat CSV answerable: which keys, which grain, which calendar, and which query layer, so the same question is answered the same way every time?

**What it found.**
- Furniture is 32.68% of revenue and returns a loss of $2,871.05, a margin of -1.75%, and seven sub-categories lose money.
- 191 of 629 customers sit above the average customer total of $796.88; the largest is $18,437.14, 3.68% of all sales.

**Running it.** SQL Server with T-SQL: run `sql/00_create_database_and_load_staging.sql` first, then `sql/central_superstore_warehouse.sql` top to bottom. The staging load reads `data/Central_Superstore.csv` by path, so set that path to where the file sits.

## At a glance

| | |
| --- | --- |
| **Order lines** | 2,323 loaded, 2,323 in the fact table |
| **Sales** | $501,239.89 |
| **Profit** | $39,706.36, a margin of 7.92% |
| **Schema** | 1 fact table, 5 dimensions, 1 staging table |
| **Calendar** | 1,826 days, 2013-01-01 to 2017-12-31 |
| **Query layer** | 5 analytical queries, 3 reports, 3 views, 3 procedures |
| **Written in** | T-SQL, run in SQL Server Management Studio |

Totals summed from `FactSales` differ from these by a few cents: `Sales` and `Profit` are `DECIMAL(12,2)`, so the load rounds every line and the cents accumulate. The fact table gives $501,239.88 sales and $39,706.45 profit against $501,239.89 and $39,706.36 computed from the CSV, which are the figures quoted here.

## What is in this repository

```
README.md                          this file
images/00-analysis-and-design.png  the cover of the Analysis & Design document
images/00-cover.png                the cover of the case study
sql/00_create_database_and_load_staging.sql  phase 1: the database, the staging table and the load
sql/central_superstore_warehouse.sql   the build from phase 2 on, 406 lines
data/Central_Superstore.csv        the extract the script loads, 21 columns
docs/analysis-and-design.pdf       the Analysis & Design document, 32 pages
docs/case-study.pdf                the written case study, 13 pages
docs/data-model.md                 every table, column, key and relationship
docs/queries.md                    the queries, views and procedures, and what each returns
images/01-model-diagram.png        the schema as drawn in SQL Server
images/02-dimension-ddl.png        the dimension tables being created
images/03-date-dimension.png       the calendar being generated
images/04-dimension-loading.png    deduplicated dimension loading
images/05-fact-load-and-indexes.png  the fact load and the indexes
images/06-stored-procedures.png    the stored procedures
images/07-analytical-reports.png   the reporting queries
images/08-running-total-result.png the running-total query and its result grid
```

## The question

One CSV holds sales, customers, products, locations and shipping in the same row. The project asks what it takes to make that file answerable: which keys, which grain, which calendar, and which layer of views and procedures so the same question is answered the same way every time. Everything after the staging table is modelling toward that.

## The data

The dataset is the Central region of the Superstore extract: 2,323 order lines, 1,175 orders, 629 customers, 1,310 products and 195 locations, covering orders from 3 January 2013 to 30 December 2016. The file is [`data/Central_Superstore.csv`](data/Central_Superstore.csv), 21 columns.

Order IDs carry the years 2011 to 2014 (for example `CA-2011-103800`) while the order dates run 2013 to 2016. The IDs are kept as they are in the extract.

The extract is the Tableau `Sample - Superstore` sample data, the same dataset the superstore pipeline repository uses, cut to the Central region: all 629 customers here also appear in the full 9,994-row file. The company and its customers are fictitious. The names are invented sample values, and no real person's details are in this file.

It is not the author's own data, and the right to redistribute it is not established. The full dataset circulates on Kaggle under the licence "Other (specified in description)", where the uploader states that they do not own it and that it is for educational purposes only. The CSV is included here as the working copy this project loads. Anyone reusing it should confirm the terms themselves.

## How it is built

### The schema

| Table | Columns | Rows | Key |
| --- | --- | --- | --- |
| FactSales | 12 | 2,323 | SalesKey, IDENTITY |
| DimDate | 7 | 1,826 | DateKey, INT in yyyyMMdd form |
| DimCustomer | 4 | 629 | CustomerKey, IDENTITY, Customer_ID unique |
| DimProduct | 5 | 1,310 | ProductKey, IDENTITY, Product_ID unique |
| DimLocation | 6 | 195 | LocationKey, IDENTITY |
| DimShipMode | 2 | 4 | ShipModeKey, IDENTITY, Ship_Mode unique |

FactSales holds the two date keys, the four dimension keys, and sales, quantity, discount and profit. Every dimension key is a foreign key; both date keys point at the same calendar table. `docs/data-model.md` lists every column with its type.

### How the load works

1. **Dimensions first.** Each dimension table is cleared, then loaded from the staging table. Customer and product rows are deduplicated with `ROW_NUMBER()` over a partition on the business key, because the extract carries the same Product_ID under more than one name. `DELETE` is used rather than `TRUNCATE`, since the fact table's foreign keys block truncation.
2. **The calendar.** `DimDate` is generated by a recursive CTE from 2013-01-01 to 2017-12-31, so it exists independently of whether an order fell on a given day.
3. **The fact table.** One `INSERT ... SELECT` joins the staging table to the surrogate keys. Dates are converted to `INT` in yyyyMMdd form on the way in; location joins on country, city, state and postal code together.
4. **Indexes.** Four nonclustered indexes on the date, customer, product and location keys.

### What the database answers

| Object | Question |
| --- | --- |
| Query 8.1 | Sales and profit by category and region |
| Query 8.2 | Customers whose total sales beat the average customer |
| Query 8.3 | Monthly sales with a running total inside each year |
| Query 8.4 | Every order line classified into a profit tier with `CASE` |
| Query 8.5 | The five most profitable products inside each category |
| Report 11.1 | Sales, profit and margin by category and sub-category |
| Report 11.2 | Order count, sales and average discount by segment and region |
| Report 11.3 | Year-over-year sales growth with `LAG` |
| `vw_KPI_ProfitMargin` | Sales, profit and margin per category |
| `vw_KPI_CustomerBehavior` | Orders, sales and average discount per segment |
| `vw_KPI_SalesTrend` | Monthly sales and profit |
| `usp_GetProfitMarginByCategory` | The margin view, optionally filtered to one category |
| `usp_GetSalesTrendByYear` | One year of the trend view, in calendar order |
| `usp_GetTopCustomers` | Customers ranked by sales, top N with a default of 10 |

`docs/queries.md` gives the shape of each one and what it returns.

## What the numbers show

**One category sells a third of the revenue and loses money.** Technology is $170,416.31 (34.00%) at a 19.77% margin and Office Supplies $167,026.42 (33.32%) at 5.32%. Furniture is $163,797.16 (32.68%) and returns a loss of $2,871.05, a margin of -1.75%.

**Seven sub-categories lose money.** Furnishings (-$3,906.22), Tables (-$3,559.65), Appliances (-$2,638.62), Bookcases (-$1,997.90), Machines (-$1,486.07), Binders (-$1,043.64) and Supplies (-$661.89). At line level, 741 of the 2,323 rows carry negative profit.

**The largest segment carries the highest average discount.** Consumer is 604 orders and $252,031.43 at an average discount of 0.2520; Corporate 348 orders and $157,995.81 at 0.2398; Home Office 223 orders and $91,212.64 at 0.2089. The KPI layer returns discount by segment, not margin by segment.

**Revenue moved in one step.** 2013 closed at $103,838.16, 2014 at $102,874.22 (-0.93%), 2015 at $147,429.38 (+43.31%) and 2016 at $147,098.13 (-0.22%).

**A small group of customers carries a large share.** 191 of 629 customers sit above the average customer total of $796.88; the largest, Tamara Chand, is $18,437.14, which is 3.68% of all sales.

## Reproducing it

Two scripts, in order, both from a clone of this repository.

1. **`sql/00_create_database_and_load_staging.sql`** creates the `Central_Superstore` database, creates `dbo.Central_Superstore_raw` and bulk-loads `data/Central_Superstore.csv` into it, then fills the typed staging table `dbo.Central_Superstore`. Set `@CsvPath` at the top of that script to the extract's full path as the SQL Server service account sees it: `BULK INSERT` reads the file on the server, so a path on the workstation running SSMS only works when SQL Server is on that workstation.
2. **`sql/central_superstore_warehouse.sql`** is the build from phase 2 on: the dimensions, the calendar, the fact load, the indexes and the query layer.

The extract's dates are `dd-mm-yy` with two-digit years, which the server would read as `mm-dd-yy` under its default language. The load therefore lands every column as text and parses the dates explicitly, so the file's meaning does not depend on the server's language setting. Two checks in the phase 1 script say whether the load is sound: the pre-flight counts unparsed dates and numbers and must return 0 for all of them, and the post-load check must return 2,323 rows, 1,175 orders, sales of 501,239.8908 and profit of 39,706.3625.

### What has been checked, and what has not

Checked against the extract: every staging column's type and width (longest values per column, four-decimal sales and profit, 2,323 rows, dates parsing as `dd-mm-yy` with no failures), and that every statement in both scripts parses as T-SQL. Recomputed from the extract with the same conversion the load applies: 629 customers, 1,310 products, 195 locations, 4 ship modes, 2,323 fact rows, and the fact-table totals of 501,239.88 sales and 39,706.45 profit that the README quotes, which are the extract's totals rounded to cents per line.

Not checked: the phase 1 script has not been executed against a SQL Server as part of this repository's checks, so the two check queries above are what a first run should be read against. The screenshots, the figures and the executed result grid in `images/` come from the run in SQL Server Management Studio that the Analysis & Design document describes.

### Where the two documents differ from this

`docs/analysis-and-design.pdf` and `docs/case-study.pdf` were both written from the original run in SQL Server Management Studio, before `sql/00_create_database_and_load_staging.sql` existed. Where the Analysis & Design document says phase 1 is not in the file, and where the case study's file listing leaves out the load and says the script does not create the database or load the CSV, that was true of the repository when they were written. The phase 1 script is now committed and the two-step section above supersedes those sentences; nothing else in either document changes.

## Limitations

- **The load is a script, not a pipeline.** Phase 1 creates the database, lands the extract and types it; it is run by hand from SSMS like the rest, and the extract has to be reachable by the SQL Server service account.
- **The calendar runs past the data.** `DimDate` stops at 2017-12-31 and the extract stops at 30 December 2016, so 2017 is an empty year on the calendar.
- **It is a full rebuild, not an incremental load.** Every run clears and reloads each dimension, which suits a small extract but not a growing one.
- **One region.** The extract is the Central region only, so nothing here supports a cross-region comparison.

## Where the numbers come from

Every figure above is computed from `data/Central_Superstore.csv` using the same aggregation the script uses. The one executed result set in the files is the running-total grid in `images/08-running-total-result.png`, and recomputing that grouping from the CSV reproduces it to the cent, including the $103,838.16 that closes 2013.

---

Adham Reda · data analyst · built in SQL Server with T-SQL

---

Code in this repository is [MIT licensed](LICENSE). The written documents and images are © 2026 Adham Reda. The dataset is not covered by the MIT licence; see The data above.
