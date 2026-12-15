/* Public-data walkthrough
The public extract has 14,461 equal-amount retries and 1,528 conflicting retries.
A noncanonical row is compared to the winner even if another retry has its amount.
*/

-- T1. Live canonical ledger and quality report. All views read the replica at query time.
-- Keyless rows are independent postings and can never be retry losers.
CREATE OR REPLACE VIEW work.posted_retries AS
SELECT txn_id, amount = winner_amount AS same_amount
FROM (
    SELECT txn_id, amount,
           row_number() OVER by_key AS position,
           first_value(amount) OVER by_key AS winner_amount
    FROM nb.transactions
    WHERE status = 'posted' AND idempotency_key IS NOT NULL
    WINDOW by_key AS (PARTITION BY idempotency_key ORDER BY created_at, txn_id)
) AS ranked
WHERE position > 1;

-- R6/R7 refer to the raw primary key. Its status and canonicality are irrelevant.
CREATE OR REPLACE VIEW work.reversal_references AS
SELECT r.txn_id, original.amount AS original_amount
FROM nb.transactions AS r
LEFT JOIN nb.transactions AS original ON original.txn_id = r.reversal_of_txn_id
WHERE r.status = 'posted' AND r.txn_type = 'reversal';

CREATE OR REPLACE VIEW work.clean_transactions AS
SELECT t.txn_id, t.account_id, t.merchant_id, t.txn_type, t.amount, t.currency,
       t.created_at, t.posted_at, t.source_system, t.idempotency_key,
       t.transfer_group_id, t.reversal_of_txn_id,
       CASE WHEN t.txn_type IN ('purchase', 'transfer_out', 'fee')
            THEN -t.amount ELSE t.amount END AS signed_amount,
       (t.posted_at AT TIME ZONE 'Asia/Tashkent')::date AS business_date
FROM nb.transactions AS t
WHERE t.status = 'posted'
  AND NOT EXISTS (SELECT 1 FROM work.posted_retries AS r WHERE r.txn_id = t.txn_id)
  -- Check the raw primary key only for a reversal. The scalar lookup also
  -- rejects NULL references. Its cost does not depend on the number of other
  -- orphan reversals in the extract.
  AND CASE WHEN t.txn_type = 'reversal' THEN
          (SELECT original.txn_id FROM nb.transactions AS original
           WHERE original.txn_id = t.reversal_of_txn_id) IS NOT NULL
      ELSE true END;

-- Count rejected retries first. A rejected reversal cannot also be a canonical orphan.
-- The last two time checks use the same eligibility predicates as the live view.
WITH retries AS MATERIALIZED (SELECT * FROM work.posted_retries),
reversals AS MATERIALIZED (
    SELECT r.txn_id, r.original_amount
    FROM work.reversal_references AS r
    WHERE NOT EXISTS (SELECT 1 FROM retries AS d WHERE d.txn_id = r.txn_id)
), retry_counts AS (
    SELECT count(*) FILTER (WHERE same_amount) AS duplicates,
           count(*) FILTER (WHERE NOT same_amount) AS conflicts
    FROM retries
), reversal_counts AS (
    SELECT count(*) FILTER (WHERE r.original_amount IS NULL) AS orphans,
           count(*) FILTER (WHERE r.original_amount <> t.amount) AS mismatches
    FROM reversals AS r JOIN nb.transactions AS t USING (txn_id)
), time_counts AS (
    SELECT count(*) FILTER (WHERE t.posted_at < t.created_at) AS early,
           count(*) FILTER (WHERE t.posted_at > a.closed_at) AS late
    FROM nb.transactions AS t LEFT JOIN nb.accounts AS a USING (account_id)
    WHERE t.status = 'posted' AND (t.posted_at < t.created_at OR t.posted_at > a.closed_at)
      AND NOT EXISTS (SELECT 1 FROM retries AS d WHERE d.txn_id = t.txn_id)
      AND NOT EXISTS (SELECT 1 FROM reversals AS r
                      WHERE r.txn_id = t.txn_id AND r.original_amount IS NULL)
)
SELECT issue, row_count
FROM retry_counts CROSS JOIN reversal_counts CROSS JOIN time_counts
CROSS JOIN LATERAL (VALUES
    ('DUPLICATE_RETRY', duplicates), ('IDEMPOTENCY_CONFLICT', conflicts),
    ('ORPHAN_REVERSAL', orphans), ('POSTED_AFTER_ACCOUNT_CLOSED', late),
    ('POSTED_BEFORE_CREATED', early), ('REVERSAL_AMOUNT_MISMATCH', mismatches)
) AS report(issue, row_count)
ORDER BY issue;
