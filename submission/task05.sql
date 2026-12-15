/* Public-data walkthrough
Of 31,683 customers who first purchased in January, 26,867 purchased in June
(84.80%). A customer can return after skipping a month and still qualify in June.
*/

-- T5. Consolidate multiple accounts and purchases into a customer-month first.
WITH active AS (
    SELECT DISTINCT a.customer_id, date_trunc('month', l.business_date::timestamp)::date AS month
    FROM work.reporting_ledger AS l JOIN nb.accounts AS a USING (account_id)
    WHERE l.txn_type = 'purchase'
), tagged AS (
    SELECT customer_id, month, min(month) OVER (PARTITION BY customer_id) AS cohort_month
    FROM active
), counts AS (
    SELECT cohort_month, month, count(*) AS customers FROM tagged GROUP BY cohort_month, month
), cohorts AS (
    SELECT cohort_month, customers AS cohort_size FROM counts WHERE month = cohort_month
)
SELECT c.cohort_month, c.cohort_size, n AS month_offset, coalesce(t.customers, 0) AS active_customers,
       round(100.0 * coalesce(t.customers, 0) / c.cohort_size, 2) AS retention_pct
FROM cohorts AS c CROSS JOIN generate_series(0, 5) AS n
LEFT JOIN counts AS t ON t.cohort_month = c.cohort_month
                     AND t.month = c.cohort_month + n * interval '1 month'
WHERE c.cohort_month + n * interval '1 month' < date '2025-07-01'
ORDER BY c.cohort_month, n;
