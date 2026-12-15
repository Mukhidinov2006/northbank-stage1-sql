/* Public-data walkthrough
There are 1,992 root-reachable merchants in the public extract. A merchant with no
activity still appears and may have a positive or negative total from descendants.
*/

-- T7a. Walk down from real roots. Each merchant has a single parent, so a
-- root-reachable component cannot contain a loop. The path records every ancestor.
WITH RECURSIVE tree AS (
    SELECT merchant_id, merchant_id AS root_merchant_id, 0 AS depth, ARRAY[merchant_id] AS path
    FROM nb.merchants WHERE parent_merchant_id IS NULL
    UNION ALL
    SELECT c.merchant_id, p.root_merchant_id, p.depth + 1, p.path || c.merchant_id
    FROM tree AS p JOIN nb.merchants AS c ON c.parent_merchant_id = p.merchant_id
), own AS (
    SELECT merchant_id, sum(net_usd) AS net FROM work.merchant_monthly GROUP BY merchant_id
), totals AS (
    -- Attribute each node's own turnover once to itself and once to each ancestor.
    SELECT ancestor, sum(coalesce(o.net, 0)) AS subtree
    FROM tree AS t LEFT JOIN own AS o USING (merchant_id)
    CROSS JOIN LATERAL unnest(t.path) AS ancestor GROUP BY ancestor
)
SELECT t.merchant_id, t.root_merchant_id, t.depth, round(coalesce(o.net, 0), 2) AS own_net_usd,
       round(s.subtree, 2) AS subtree_net_usd
FROM tree AS t LEFT JOIN own AS o USING (merchant_id)
JOIN totals AS s ON s.ancestor = t.merchant_id ORDER BY t.merchant_id;
