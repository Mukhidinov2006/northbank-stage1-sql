/* Public-data walkthrough
The public report returns 90 rows. Rank and country totals use full precision before
the top-three filter. When country net volume is zero, its share is undefined (NULL).
*/

-- T6. Rebuild this shared, unrounded merchant total after refreshing T2.
-- Only the three R12 transaction types contribute to merchant turnover.
DROP TABLE IF EXISTS work.merchant_monthly;
CREATE UNLOGGED TABLE work.merchant_monthly AS
SELECT l.merchant_id, date_trunc('month', l.business_date::timestamp)::date AS month,
       sum(CASE WHEN l.txn_type = 'purchase' THEN l.amount ELSE -l.amount END * f.rate) AS net_usd
FROM work.reporting_ledger AS l JOIN work.reporting_fx AS f USING (business_date, currency)
WHERE l.merchant_id IS NOT NULL AND l.txn_type IN ('purchase', 'refund', 'reversal')
GROUP BY l.merchant_id, month;
ANALYZE work.merchant_monthly;

WITH ranked AS (
    SELECT m.country, v.month, v.merchant_id, v.net_usd,
           dense_rank() OVER (PARTITION BY m.country, v.month ORDER BY v.net_usd DESC) AS merchant_rank,
           sum(v.net_usd) OVER (PARTITION BY m.country, v.month) AS country_net
    FROM work.merchant_monthly AS v JOIN nb.merchants AS m USING (merchant_id)
)
SELECT country, month, merchant_id, merchant_rank, round(net_usd, 2) AS net_volume_usd,
       round(net_usd / nullif(country_net, 0), 4) AS country_share
FROM ranked WHERE merchant_rank <= 3 ORDER BY country, month, merchant_rank, merchant_id;
