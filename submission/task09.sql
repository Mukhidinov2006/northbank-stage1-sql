/* Public-data walkthrough
The public report groups 408 triggering attempts into 155 incidents. trigger_count
counts triggering attempts only. max_window_count also includes earlier attempts
that helped reach the threshold.
*/

-- T9. Fraud attempts use client creation time and all statuses. A global
-- non-null key contributes one attempt, at the first purchase row carrying it.
-- txn_id makes selection deterministic on equal creation times.
WITH keyed AS (
    SELECT DISTINCT ON (idempotency_key) account_id, created_at
    FROM nb.transactions WHERE txn_type = 'purchase' AND idempotency_key IS NOT NULL
    ORDER BY idempotency_key, created_at, txn_id
), attempts AS (
    SELECT account_id, created_at FROM keyed
    UNION ALL
    SELECT account_id, created_at FROM nb.transactions WHERE txn_type = 'purchase' AND idempotency_key IS NULL
), per_time AS (
    SELECT account_id, created_at, count(*) AS attempts_here
    FROM attempts GROUP BY account_id, created_at
), velocity AS (
    SELECT p.*, sum(attempts_here) OVER (
        PARTITION BY account_id ORDER BY created_at
        RANGE BETWEEN interval '10 minutes' PRECEDING AND CURRENT ROW
    )::bigint AS window_count
    FROM per_time AS p
), triggers AS (
    SELECT v.*, lag(created_at) OVER (PARTITION BY account_id ORDER BY created_at) AS previous_trigger
    FROM velocity AS v WHERE window_count >= 5
), incidents AS (
    SELECT t.*, count(*) FILTER (
        WHERE previous_trigger IS NULL OR created_at > previous_trigger + interval '10 minutes'
    ) OVER (PARTITION BY account_id ORDER BY created_at ROWS UNBOUNDED PRECEDING) AS incident
    FROM triggers AS t
)
SELECT account_id, min(created_at) AS incident_start, max(created_at) AS incident_end,
       sum(attempts_here)::bigint AS trigger_count, max(window_count) AS max_window_count
FROM incidents GROUP BY account_id, incident ORDER BY account_id, incident_start;
