# The queries, views and procedures

Read from `sql/central_superstore_warehouse.sql`. Each entry says what the object answers, the
technique it uses, and what it returns. Figures quoted here are computed from
`data/Central_Superstore.csv` with the same aggregation.

## The five analytical queries

**8.1 Sales and profit by category and region.** A three-table join from the fact table to
DimProduct and DimLocation, grouped and ordered by sales. Returns category, region, total sales
and total profit. With one region in the extract, the region column splits nothing: every row
reads Central.

**8.2 Customers above the average.** Groups the fact table by customer, then compares each total
against a subquery that averages the per-customer totals. Returns customer name and total sales,
largest first. 191 of 629 customers clear the average of $796.88.

**8.3 Monthly sales with a running total.** A CTE builds month totals from DimDate, then a
windowed `SUM(...) OVER (PARTITION BY Year ORDER BY MonthNum)` turns the list into a running
total that restarts each January. Returns year, month name, month sales and the running total.
This is the query whose result grid is in `images/08-running-total-result.png`.

**8.4 Profit tiers per order line.** A `CASE` classifies every line by absolute profit: Loss
below zero, Low Margin to 50, Medium Margin to 200, High Margin above that. Returns one row per
line with its tier. The bands are fixed dollar amounts, not percentages, so a large line and a
small one are judged on the same scale.

**8.5 Top five products by profit, per category.** A CTE groups profit by category and product,
`RANK()` orders them inside each category, and the outer query keeps rank 5 or better. The best
earners: Canon imageCLASS 2200 Advanced Copier in Technology ($8,399.98), GBC Ibimaster 500 in
Office Supplies ($3,804.90) and Hon Pagoda Stacking Chairs in Furniture ($770.35).

## The three reporting queries

**11.1 Profitability by category and sub-category.** Sales, profit and margin, with the margin
computed as `SUM(profit) * 100.0 / NULLIF(SUM(sales), 0)` and cast to two decimals, ordered by
profit. This is the query behind the seven loss-making sub-categories.

**11.2 Customer behaviour by segment and region.** Distinct order count, total sales and average
discount per segment and region. Counting distinct order IDs rather than rows is what keeps the
order count honest, since one order spans several lines.

**11.3 Year-over-year growth.** A CTE totals sales per year; `LAG` reaches the previous year in
the same result set and the growth percentage is computed from the pair, guarded by `NULLIF` so
the first year returns NULL instead of dividing by nothing. 2013 $103,838.16, 2014 $102,874.22
(-0.93%), 2015 $147,429.38 (+43.31%), 2016 $147,098.13 (-0.22%).

## The three views

| View | Returns |
| --- | --- |
| `vw_KPI_ProfitMargin` | Category, total sales, total profit, margin percentage |
| `vw_KPI_CustomerBehavior` | Segment, distinct order count, total sales, average discount |
| `vw_KPI_SalesTrend` | Year, month number, month name, monthly sales, monthly profit |

The views hold the KPI definitions once, so a report and a procedure return the same numbers.

## The three stored procedures

| Procedure | Parameter | Returns |
| --- | --- | --- |
| `usp_GetProfitMarginByCategory` | `@Category VARCHAR(50) = NULL` | The margin view, filtered when a category is passed, every category when it is not |
| `usp_GetSalesTrendByYear` | `@Year INT` | One year of the trend view, ordered by month |
| `usp_GetTopCustomers` | `@TopN INT = 10` | Customers ranked by total sales, `TOP (@TopN)` |

Each sets `NOCOUNT ON`, so a caller gets the rows and not a row-count message.
