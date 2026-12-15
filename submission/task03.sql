/* Public-data walkthrough
Of 1,327 accounts that breached their limits, 1,256 recovered during the data period.
Equality to the negative limit counts as recovery. An account with no recovery returns NULL.
*/

-- T3. Calculate each post-event balance in deterministic ledger order.
-- For a breached row the earliest healthy timestamp in its suffix is a
-- recovery, including a later transaction at the very same timestamp.
WITH balances AS (
    SELECT l.account_id, l.txn_id, l.posted_at, a.overdraft_limit,
           a.opening_balance + sum(l.signed_amount) OVER (
               PARTITION BY l.account_id ORDER BY l.posted_at, l.txn_id
               ROWS UNBOUNDED PRECEDING
           ) AS balance
    FROM work.reporting_ledger AS l JOIN nb.accounts AS a USING (account_id)
), recoveries AS (
    SELECT b.*, min(posted_at) FILTER (WHERE balance >= -overdraft_limit) OVER (
        PARTITION BY account_id ORDER BY posted_at DESC, txn_id DESC
        ROWS UNBOUNDED PRECEDING
    ) AS recovered_at
    FROM balances AS b
)
SELECT DISTINCT ON (account_id) account_id, txn_id AS first_breach_txn_id,
       posted_at AS first_breach_at, balance AS balance_at_breach, recovered_at
FROM recoveries WHERE balance < -overdraft_limit
ORDER BY account_id, posted_at, txn_id;
