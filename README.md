# Payment Reconciliation & Exception Monitoring 
(Olist + Synthetic Ledger)

End-to-end payment reconciliation system built against a 35-rule Functional Requirements Document (FRD v3.0), implemented in **PostgreSQL (Supabase)** and **Python (Google Colab)**. Detects settlement, bank-credit, and refund discrepancies across 50,000 in-scope payments and outputs a prioritized exception queue with aging, severity, discrepancy value, and recommended ops actions.

## Business Problem & Scope
Manual spreadsheet reconciliation leaves revenue leakage undetected and refund SLA breaches invisible. This project models an automated daily reconciliation pipeline for Finance Ops across **delivered orders** (settlement & bank-credit reconciliation) and **canceled orders** (refund SLA monitoring).

- **As-of date:** `2018-09-02` (cutoff `2018-08-26`, 90-day fault window)
- **Sampled dataset:** 49,852 orders (546 canceled), 50,000 in-scope payments, 49,454 settlements, 49,454 bank credits, 546 refund requests
- **Ruleset:** FRD v3.0 (`docs/FRD.md.pdf`) — 35 business rules + TD-01 to TD-08 test-data rules

## Data Provenance & Limitations
- **Real data:** Order headers, statuses, purchase timestamps, and payment amounts come from the public Olist Brazilian E-Commerce dataset.
- **Synthetic layer:** Settlements, bank ledger credits, refund requests, and refund payouts are synthetically generated to simulate real reconciliation lags and failure modes.
- **Indicative-only samples:** `missing_refund` (n = 9) and `refund_amount_mismatch` (n = 4) fall below the 20-case threshold due to the scarcity of canceled orders inside the 90-day window and are labeled indicative only.
- **Zero-case checks:** `0` pending refunds and `0` `not_defined` payment rows occurred in this sample cutoff, so the pending-refund decoy had no test cases.

## Detection Results (PostgreSQL Validation vs. `fault_log`)
| Fault Type | Injected | Caught | False Positives | Sample Note |
| :--- | :---: | :---: | :---: | :--- |
| `amount_mismatch` | 91* | 91 | 0 | Valid Pool |
| `duplicate_settlement` | 73 | 73 | 0 | Valid Pool |
| `late_refund` | 27 | 27 | 0 | Valid Pool |
| `missing_refund` | 9 | 9 | 0 | Indicative Only (<20) |
| `missing_settlement` | 91 | 91 | 0 | Valid Pool |
| `no_bank_credit` | 55 | 55 | 0 | Valid Pool |
| `refund_amount_mismatch` | 4 | 4 | 0 | Indicative Only (<20) |

*\*Deduplicated on `(fault_type, order_id, payment_sequential)`. Evaluated against 900 decoys (`bank_posting_lag`: 300, `grace_window`: 300, `within_tolerance`: 300) with **0 false flags**.*

## Repository Structure
- `docs/` — FRD v3.0 PDF and as-is / to-be process flows
- `notebooks/` — `02_build_and_inject_faults.ipynb` (Colab baseline build & fault injection)
- `sql/` — PostgreSQL detection views, `exception_queue`, validation, and KPI queries
- `data/` — Faulted synthetic tables, `fault_log.csv`, `decoy_log.csv`, and `config.json`
- `dashboard/` — Looker Studio exception-queue screenshots / link

## Key Tech
PostgreSQL (Supabase), Python (`pandas`), Google Colab, GitHub, Looker Studio
