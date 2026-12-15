/* Public-data walkthrough
The public report has 9 mismatches, 2 missing snapshots and 2 unexpected snapshots.
Account 234280 has a zero June delta, yet its snapshot is unexpected. Eligibility and
balance equality are separate audit questions.
*/

-- T4. The full grid preserves quiet months and computed balances even when a
-- known account has an unexpected snapshot. Opening balances are at Jan 1.
WITH months AS (
    SELECT m::date AS month_start, (m + interval '1 month')::date AS next_month
    FROM generate_series(timestamp '2025-01-01', timestamp '2025-06-01', interval '1 month') AS m
), movement AS (
    SELECT account_id, date_trunc('month', business_date::timestamp)::date AS month_start,
           sum(signed_amount) AS change
    FROM work.reporting_ledger
    WHERE business_date >= date '2025-01-01' AND business_date < date '2025-07-01'
    GROUP BY account_id, month_start
), computed AS (
    SELECT a.account_id, m.next_month - 1 AS month_end,
           a.opened_at < (m.next_month::timestamp AT TIME ZONE 'Asia/Tashkent')
           AND (a.closed_at IS NULL OR
                a.closed_at >= (m.month_start::timestamp AT TIME ZONE 'Asia/Tashkent')) AS expected,
           a.opening_balance + sum(coalesce(v.change, 0)) OVER (
               PARTITION BY a.account_id ORDER BY m.month_start ROWS UNBOUNDED PRECEDING
           ) AS computed_balance
    FROM nb.accounts AS a CROSS JOIN months AS m
    LEFT JOIN movement AS v ON v.account_id = a.account_id AND v.month_start = m.month_start
), actual AS (
    SELECT s.* FROM nb.balance_snapshots AS s JOIN months AS m ON s.month_end = m.next_month - 1
), compared AS (
    SELECT account_id, month_end, c.computed_balance, s.closing_balance AS snapshot_balance,
           s.closing_balance - c.computed_balance AS delta,
           CASE WHEN c.expected AND s.account_id IS NULL THEN 'MISSING_SNAPSHOT'
                WHEN c.expected AND s.closing_balance <> c.computed_balance THEN 'MISMATCH'
                WHEN c.expected IS NOT TRUE AND s.account_id IS NOT NULL THEN 'UNEXPECTED_SNAPSHOT'
           END AS issue
    FROM computed AS c FULL JOIN actual AS s USING (account_id, month_end)
)
SELECT account_id, month_end, computed_balance, snapshot_balance, delta, issue
FROM compared WHERE issue IS NOT NULL ORDER BY account_id, month_end;
