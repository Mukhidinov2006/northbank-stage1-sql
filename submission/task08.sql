/* Public-data walkthrough
The public alerts yield 5 maximal account paths of 3 to 5 hops. An incoming edge
sets the next clock. A repeated account invalidates an extension even when times
and amounts otherwise qualify.
*/

-- T8. Build searchable completed edges from canonical transfer sides.
-- Refresh by rerunning this file after T2. Value and departure come from the
-- outgoing side. The receiver and arrival time come from its matched credit.
DROP TABLE IF EXISTS work.completed_transfers;
CREATE UNLOGGED TABLE work.completed_transfers AS
SELECT o.account_id AS sender, i.account_id AS receiver, o.posted_at AS out_at,
       i.posted_at AS in_at, o.amount
FROM work.reporting_ledger AS o JOIN work.reporting_ledger AS i USING (transfer_group_id)
WHERE o.txn_type = 'transfer_out' AND i.txn_type = 'transfer_in';
CREATE INDEX completed_transfers_sender_time ON work.completed_transfers (sender, out_at);
ANALYZE work.completed_transfers;

WITH RECURSIVE chains AS (
    SELECT a.alert_id, ARRAY[a.account_id, e.receiver] AS path, 1 AS hops,
           e.out_at AS first_out_at, e.in_at AS last_in_at, e.amount AS final_amount, e.receiver
    FROM nb.aml_alerts AS a JOIN work.completed_transfers AS e ON e.sender = a.account_id
    WHERE e.out_at BETWEEN a.alert_ts AND a.alert_ts + interval '72 hours'
      AND e.receiver <> a.account_id
    UNION ALL
    SELECT c.alert_id, c.path || e.receiver, c.hops + 1, c.first_out_at, e.in_at, e.amount, e.receiver
    FROM chains AS c JOIN work.completed_transfers AS e ON e.sender = c.receiver
    WHERE c.hops < 5 AND e.out_at > c.last_in_at
      AND e.out_at <= c.last_in_at + interval '24 hours'
      AND e.amount BETWEEN c.final_amount * 0.5 AND c.final_amount
      AND NOT (e.receiver = ANY(c.path))
), extended AS (
    -- Every strict prefix has a one-hop extension in the generated set.
    -- Test account paths across all chains, including different transfers
    -- following the same route at different times.
    SELECT DISTINCT alert_id, path[1:hops] AS prefix FROM chains WHERE hops >= 3
)
SELECT c.alert_id, c.path, c.hops, c.first_out_at, c.last_in_at, c.final_amount
FROM chains AS c WHERE c.hops >= 2
  AND NOT EXISTS (SELECT 1 FROM extended AS e WHERE e.alert_id = c.alert_id AND e.prefix = c.path)
ORDER BY c.alert_id, c.path, c.first_out_at, c.last_in_at, c.final_amount;
