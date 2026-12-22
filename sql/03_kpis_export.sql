SELECT
  COUNT(*) AS total_exceptions,
  SUM(discrepancy_value)::NUMERIC(12,2) AS total_leakage_value,
  ROUND(AVG(aging_days)::NUMERIC, 1) AS avg_aging_days,
  COUNT(*) FILTER (WHERE severity = 'Critical') AS critical_count,
  COUNT(*) FILTER (WHERE fault_type IN ('late_refund', 'missing_refund')) AS refund_sla_breaches
FROM exception_queue;
