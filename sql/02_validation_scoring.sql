-- 1. Precision & recall by fault type (deduplicated on key + fault_type)
WITH detected AS (
  SELECT DISTINCT
    fault_type,
    order_id,
    payment_sequential
  FROM exception_queue
),
truth AS (
  SELECT DISTINCT
    fault_type,
    order_id,
    payment_sequential
  FROM fault_log
)
SELECT
  t.fault_type,
  COUNT(*) AS injected,
  COUNT(d.order_id) AS caught,
  (
    SELECT COUNT(*)
    FROM detected d2
    LEFT JOIN truth t2
      ON t2.fault_type = d2.fault_type
     AND t2.order_id = d2.order_id
     AND COALESCE(t2.payment_sequential, -1) = COALESCE(d2.payment_sequential, -1)
    WHERE d2.fault_type = t.fault_type
      AND t2.order_id IS NULL
  ) AS false_positives,
  CASE WHEN COUNT(*) < 20 THEN 'Indicative Only' ELSE 'Valid Pool' END AS sample_note
FROM truth t
LEFT JOIN detected d
  ON d.fault_type = t.fault_type
 AND d.order_id = t.order_id
 AND COALESCE(d.payment_sequential, -1) = COALESCE(t.payment_sequential, -1)
GROUP BY t.fault_type
ORDER BY t.fault_type;

-- 2. Decoy leakage check (expected: 0)
SELECT COUNT(*) AS decoy_false_flags
FROM (
  SELECT DISTINCT fault_type, order_id, payment_sequential
  FROM exception_queue
) e
JOIN decoy_log dl
  ON dl.order_id = e.order_id
 AND COALESCE(dl.payment_sequential, -1) = COALESCE(e.payment_sequential, -1);
