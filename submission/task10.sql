/* Public-data walkthrough
Customer 23547 leads the public ranking with 52 consecutive active days, from
2025-05-09 through 2025-06-29 inclusive. Multiple accounts contribute at most
one active day per customer per date.
*/

-- T10. After deduplicating customer-days, both the date and its sequence
-- number advance by one throughout a streak, so their difference is constant.
WITH days AS (
    SELECT DISTINCT a.customer_id, l.business_date
    FROM work.reporting_ledger AS l JOIN nb.accounts AS a USING (account_id)
    WHERE l.txn_type IN ('purchase', 'transfer_out')
), islands AS (
    SELECT d.*, business_date - (row_number() OVER (
        PARTITION BY customer_id ORDER BY business_date
    ))::integer AS island
    FROM days AS d
), streaks AS (
    SELECT customer_id, min(business_date) AS streak_start, max(business_date) AS streak_end,
           count(*) AS streak_length
    FROM islands GROUP BY customer_id, island
), best AS (
    SELECT DISTINCT ON (customer_id) customer_id, streak_start, streak_end, streak_length
    FROM streaks ORDER BY customer_id, streak_length DESC, streak_start
)
SELECT customer_id, streak_start, streak_end, streak_length FROM best
ORDER BY streak_length DESC, customer_id LIMIT 100;
