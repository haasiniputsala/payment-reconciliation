CREATE OR REPLACE VIEW exception_queue AS
WITH params AS (
  SELECT DATE '2018-09-02' AS as_of_date
),
in_scope_payments AS (
  SELECT
    p.order_id,
    p.payment_sequential,
    p.payment_type,
    p.payment_value::NUMERIC(12,2) AS expected_amount,
    o.purchase_date,
    o.order_status
  FROM payments p
  JOIN orders o ON o.order_id = p.order_id
  WHERE o.order_status = 'delivered'
    AND p.payment_type NOT IN ('voucher', 'not_defined')
),
first_settlement AS (
  SELECT *
  FROM (
    SELECT
      s.*,
      ROW_NUMBER() OVER (
        PARTITION BY s.order_id, s.payment_sequential
        ORDER BY s.settlement_date ASC, s.settlement_id ASC
      ) AS rn
    FROM settlements s
  ) t
  WHERE rn = 1
),
missing_settlement AS (
  SELECT
    'missing_settlement' AS fault_type,
    p.order_id,
    p.payment_sequential,
    p.expected_amount AS discrepancy_value,
    ((SELECT as_of_date FROM params) - (p.purchase_date + 5)) AS aging_days,
    'Escalate to gateway ops; request missing settlement file' AS recommended_action
  FROM in_scope_payments p
  LEFT JOIN first_settlement s
    ON s.order_id = p.order_id AND s.payment_sequential = p.payment_sequential
  WHERE s.order_id IS NULL
    AND (p.purchase_date + 5) < (SELECT as_of_date FROM params)
),
duplicate_settlement AS (
  SELECT
    'duplicate_settlement' AS fault_type,
    s.order_id,
    s.payment_sequential,
    SUM(s.settlement_gross)::NUMERIC(12,2) AS discrepancy_value,
    ((SELECT as_of_date FROM params) - MAX(s.settlement_date)) AS aging_days,
    'Hold duplicate payout; raise reversal ticket with PSP' AS recommended_action
  FROM settlements s
  GROUP BY s.order_id, s.payment_sequential
  HAVING COUNT(*) > 1
),
amount_mismatch AS (
  -- A. Payment vs. settlement mismatch
  SELECT
    'amount_mismatch' AS fault_type,
    p.order_id,
    p.payment_sequential,
    ABS(p.expected_amount - s.settlement_gross::NUMERIC(12,2)) AS discrepancy_value,
    ((SELECT as_of_date FROM params) - s.settlement_date) AS aging_days,
    'Reconcile fee/deduction breakdown with PSP statement' AS recommended_action
  FROM in_scope_payments p
  JOIN first_settlement s
    ON s.order_id = p.order_id AND s.payment_sequential = p.payment_sequential
  WHERE ABS(p.expected_amount - s.settlement_gross::NUMERIC(12,2)) > 0.01

  UNION ALL

  -- B. Settlement vs. bank ledger credit mismatch
  SELECT
    'amount_mismatch' AS fault_type,
    s.order_id,
    s.payment_sequential,
    ABS(s.settlement_gross::NUMERIC(12,2) - b.bank_credit::NUMERIC(12,2)) AS discrepancy_value,
    ((SELECT as_of_date FROM params) - b.posting_date) AS aging_days,
    'Reconcile bank credit variance against settlement batch' AS recommended_action
  FROM first_settlement s
  JOIN bank_ledger b
    ON b.order_id = s.order_id AND b.payment_sequential = s.payment_sequential
  WHERE ABS(s.settlement_gross::NUMERIC(12,2) - b.bank_credit::NUMERIC(12,2)) > 0.01
),
no_bank_credit AS (
  SELECT
    'no_bank_credit' AS fault_type,
    s.order_id,
    s.payment_sequential,
    s.settlement_gross::NUMERIC(12,2) AS discrepancy_value,
    ((SELECT as_of_date FROM params) - (s.settlement_date + 3)) AS aging_days,
    'Check bank statement lag and escalate uncredited batch' AS recommended_action
  FROM first_settlement s
  LEFT JOIN bank_ledger b
    ON b.order_id = s.order_id AND b.payment_sequential = s.payment_sequential
  WHERE b.credit_id IS NULL
    AND (s.settlement_date + 3) < (SELECT as_of_date FROM params)
),
late_refund AS (
  SELECT
    'late_refund' AS fault_type,
    rr.order_id,
    NULL::INT AS payment_sequential,
    rr.expected_refund_amount::NUMERIC(12,2) AS discrepancy_value,
    (COALESCE(r.processed_date, (SELECT as_of_date FROM params)) - rr.requested_date - 7) AS aging_days,
    'Prioritize refund release and review SLA bottleneck' AS recommended_action
  FROM refund_requests rr
  JOIN refunds r ON r.order_id = rr.order_id
  WHERE COALESCE(r.processed_date, (SELECT as_of_date FROM params)) - rr.requested_date > 7
),
missing_refund AS (
  SELECT
    'missing_refund' AS fault_type,
    rr.order_id,
    NULL::INT AS payment_sequential,
    rr.expected_refund_amount::NUMERIC(12,2) AS discrepancy_value,
    ((SELECT as_of_date FROM params) - rr.requested_date - 7) AS aging_days,
    'Trigger immediate refund initiation (Indicative Only sample)' AS recommended_action
  FROM refund_requests rr
  LEFT JOIN refunds r ON r.order_id = rr.order_id
  WHERE r.order_id IS NULL
    AND ((SELECT as_of_date FROM params) - rr.requested_date) > 7
),
refund_amount_mismatch AS (
  SELECT
    'refund_amount_mismatch' AS fault_type,
    rr.order_id,
    NULL::INT AS payment_sequential,
    ABS(rr.expected_refund_amount::NUMERIC(12,2) - r.refund_amount::NUMERIC(12,2)) AS discrepancy_value,
    ((SELECT as_of_date FROM params) - r.processed_date) AS aging_days,
    'Issue adjustment or clawback for refund variance (Indicative Only)' AS recommended_action
  FROM refund_requests rr
  JOIN refunds r ON r.order_id = rr.order_id
  WHERE ABS(rr.expected_refund_amount::NUMERIC(12,2) - r.refund_amount::NUMERIC(12,2)) > 0.01
),
unioned AS (
  SELECT * FROM missing_settlement
  UNION ALL SELECT * FROM duplicate_settlement
  UNION ALL SELECT * FROM amount_mismatch
  UNION ALL SELECT * FROM no_bank_credit
  UNION ALL SELECT * FROM late_refund
  UNION ALL SELECT * FROM missing_refund
  UNION ALL SELECT * FROM refund_amount_mismatch
)
SELECT
  *,
  CASE
    WHEN aging_days > 60 THEN 'Critical'
    WHEN aging_days BETWEEN 31 AND 60 THEN 'High'
    WHEN aging_days BETWEEN 15 AND 30 THEN 'Medium'
    ELSE 'Low'
  END AS severity
FROM unioned;
