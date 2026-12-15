/* Public-data walkthrough
The 1,092 date/type groups cover 2,605,431 canonical postings. Volume is gross:
a refund contributes its positive face amount here. Merchant netting starts in T6.
*/

-- T2. Freeze the reporting input for this batch. After a replica refresh, rerun
-- files 02 through 10 in order. Task 01's canonical view itself is always live.
DROP TABLE IF EXISTS work.reporting_ledger;
CREATE UNLOGGED TABLE work.reporting_ledger AS
SELECT txn_id, account_id, merchant_id, txn_type, amount, currency, posted_at,
       signed_amount, business_date, transfer_group_id
FROM work.clean_transactions;
ANALYZE work.reporting_ledger;

-- Resolve FX once per observed currency/date. The Boolean sort puts same-day
-- quotes first, then ECB before INTERNAL, then the latest date/load per source.
DROP TABLE IF EXISTS work.reporting_fx;
CREATE UNLOGGED TABLE work.reporting_fx AS
SELECT d.business_date, d.currency,
       CASE WHEN d.currency = 'USD' THEN 1::numeric ELSE quote.rate_to_usd END AS rate
FROM (SELECT DISTINCT business_date, currency FROM work.reporting_ledger) AS d
LEFT JOIN LATERAL (
    SELECT f.rate_to_usd
    FROM nb.fx_rates AS f
    WHERE d.currency <> 'USD' AND f.currency = d.currency
      AND f.rate_date <= d.business_date AND f.source IN ('ECB', 'INTERNAL')
    ORDER BY (f.rate_date = d.business_date) DESC, (f.source = 'ECB') DESC,
             f.rate_date DESC, f.loaded_at DESC
    LIMIT 1
) AS quote ON true;
CREATE UNIQUE INDEX reporting_fx_day_currency ON work.reporting_fx (business_date, currency);
ANALYZE work.reporting_fx;

-- Exact numeric subtotals can be converted together because they share one rate.
WITH subtotals AS (
    SELECT business_date, txn_type, currency, count(*) AS n, sum(amount) AS amount
    FROM work.reporting_ledger GROUP BY business_date, txn_type, currency
)
SELECT business_date, txn_type, sum(s.n)::bigint AS txn_count,
       round(sum(s.amount * f.rate), 2) AS volume_usd
FROM subtotals AS s JOIN work.reporting_fx AS f USING (business_date, currency)
GROUP BY business_date, txn_type ORDER BY business_date, txn_type;
