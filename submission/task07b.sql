/* Public-data walkthrough
The public extract has 3 cycle members and 5 descendants of cycles. A missing
parent and a descendant of that orphan both receive ORPHAN_PARENT.
*/

-- T7b. First discard valid trees. For each remaining origin, follow parents
-- until the next id is missing or already visited. No depth limit is needed.
WITH RECURSIVE rooted AS (
    SELECT merchant_id FROM nb.merchants WHERE parent_merchant_id IS NULL
    UNION ALL
    SELECT m.merchant_id FROM rooted AS r JOIN nb.merchants AS m ON m.parent_merchant_id = r.merchant_id
), walk AS (
    SELECT m.merchant_id AS origin, m.parent_merchant_id AS next_id, ARRAY[m.merchant_id] AS visited
    FROM nb.merchants AS m WHERE NOT EXISTS (SELECT 1 FROM rooted AS r WHERE r.merchant_id = m.merchant_id)
    UNION ALL
    SELECT w.origin, p.parent_merchant_id, w.visited || p.merchant_id
    FROM walk AS w JOIN nb.merchants AS p ON p.merchant_id = w.next_id
    WHERE NOT (w.next_id = ANY(w.visited))
)
SELECT w.origin AS merchant_id,
       CASE WHEN p.merchant_id IS NULL THEN 'ORPHAN_PARENT'
            WHEN w.next_id = w.origin THEN 'CYCLE' ELSE 'DESCENDANT_OF_CYCLE' END AS reason
FROM walk AS w LEFT JOIN nb.merchants AS p ON p.merchant_id = w.next_id
WHERE p.merchant_id IS NULL OR w.next_id = ANY(w.visited)
ORDER BY merchant_id;
