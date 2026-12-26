# Fintools — End-to-End Ind AS 116 / IFRS 16 User Journey & Implementation Guide

## Overview
Fintools guides finance teams, CA firms, and statutory auditors from raw lease agreements to audit-ready **Ind AS 116 / IFRS 16** financial statements, Schedule III disclosures, and balanced ERP journal vouchers in **7 structured stages**.

---

## Stage 1 — Workspace Setup & Governance (`Settings` & `Users`)
- **Owner:** Workspace Admin
- **Actions:**
  1. Sign in via Work Email or Google/Microsoft SSO (choose **Keep me signed in** for 30-day persistence or tab-only mode for shared terminals).
  2. Configure Legal Entity Name, CIN, GSTIN, Financial Year (`April 1` / `January 1` / `July 1`), Accounting Standard (`Ind AS 116` or `IFRS 16`), and Currency.
  3. Invite team members and assign Segregation-of-Duties RBAC roles:
     - **Workspace Admin:** Full workspace configuration, period close locks, billing, and user governance.
     - **Approver / Reviewer:** Maker-Checker sign-off on new leases, modifications, and terminations (cannot self-approve own drafts).
     - **Lease Preparer:** Creates/edits leases, uploads 3-sheet Excel bulk templates, and drafts Day-2 amendments.
     - **Statutory Auditor (Read-Only):** Inspects schedules, audit trails, disclosures, and exports formula-linked Excel working papers.

## Stage 2 — Lease Onboarding & Bulk Excel Import (`Lease Contracts`)
- **Owner:** Lease Preparer / Workspace Admin
- **Actions:**
  1. **Single Lease Entry:** Enter core lease deed fields (Commencement, End Date, Optional Earlier Possession Date per Ind AS 116.B43, IBR, Payment Frequency & Timing, Escalations / Multi-Slab Rent Schedule, Security Deposit per Ind AS 109, Restoration Cost per Ind AS 37, Non-Lease CAM, Blocked/Recoverable GST & TDS 194-I).
  2. **Bulk Onboarding (Up to 500 leases/batch):** Click **Excel Template** to download the 3-sheet workbook (`Leases`, `Rent_Slabs`, `Instructions` — includes multi-slab, escalated, advance, Short-Term Exempt, and Low-Value Exempt examples). Upload via **Import Excel / CSV**, review validation warnings & duplicate checks, and compute in one click.
  3. **Recognition Exemptions (Ind AS 116.5–6):** Flag eligible Short-Term (≤ 12 months, no purchase option) or Low-Value leases for off-balance-sheet straight-line expense schedules.

## Stage 3 — First-Time Adoption & Mid-Stream Migration (`Transition Tools`)
- **Owner:** Financial Controller / CA Advisory Team
- **Actions:**
  1. Choose **Modified Retrospective C8(b)(ii)**, **C8(b)(i)**, **Full Retrospective (Para C3)**, **Ind AS 101**, or **Mid-Stream Cutover** (migrating from an existing Excel tracker or legacy tool).
  2. Upload the transition workbook, review the **Para C12 Operating Lease Commitments Reconciliation Bridge** and Opening Retained Earnings / Deferred Tax journals, and commit recognised leases directly into the live portfolio.

## Stage 4 — Amortisation Schedules & Day-2 Events (`Amortisation Schedules` & `Lease Contracts`)
- **Owner:** Lease Preparer & Reviewer
- **Actions:**
  1. Review single-lease or calendar-aligned consolidated schedules (with exact compound-IBR math, Day-0 Advance capitalization per Ind AS 116.26, Rent-Free interest capitalization, and dedicated purple Straight-Line Expense schedules for exempt leases).
  2. Record Day-2 events via **Amend / Modify** (Rent/CPI reset at unchanged IBR per Para 43, Term Extension/Contraction, Partial Scope Reduction with Para 46(a) gain/loss, Separate Lease per Para 44, Ind AS 36 Impairment) or **Terminate Early** (including past/retrospective dates and termination penalty).

## Stage 5 — Maker-Checker Approval & ICFR Period Close (`Lease Contracts` & `Settings`)
- **Owner:** Approver / Reviewer & Workspace Admin
- **Actions:**
  1. Reviewer inspects each `PENDING_REVIEW` contract and clicks **Approve (ICFR)** — backend enforces Segregation of Duties so preparers cannot self-approve.
  2. Once quarterly or annual books are signed off, Admin sets an **ICFR Period Close Lock** (blocking retroactive creates, edits, deletions, or terminations inside closed periods with HTTP 423).

## Stage 6 — Statutory Disclosures & Formula-Linked Audit Pack (`Disclosures & Reports`)
- **Owner:** Financial Controller & Statutory Auditor
- **Actions:**
  1. Select Reporting Date, Period Window, and Corporate Tax Rate (Ind AS 12).
  2. Inspect all **12 Statutory Sections** across **3 Comparative Columns** (`Cumulative | Beginning | Current Period`) using clean section switcher tabs (`Statutory Note`, `Maturity & Deferred Tax`, `Roll-Forwards & Cash Flows`, `Lease-wise Breakdown`).
  3. Click **Export Audit Excel Pack** to download a 100% formula-linked workbook (`Lead Sheet`, `Consolidated Schedule`, individual lease workings, purple exempt tabs, `Disclosures (Ind AS 116)`, `Breakdown Schedules`, `FY-by-FY Disclosures`, `Terminations & Amendments`). Portfolios above 150 leases automatically export in Compact Enterprise Mode (supporting up to 5,000 leases).

## Stage 7 — ERP Journal Export & Special Leases (`Lease Contracts` & `Special Leases`)
- **Owner:** Accounting Operations & Technical Accounting Team
- **Actions:**
  1. Export balanced Day-1 & Monthly Periodic GL Journal Vouchers (CSV ready for **Tally Prime, SAP, Zoho Books**) with 18% GST and TDS Section 194-I splits.
  2. Model complex transactions in **Special Leases**: Subleases (**Ind AS 116.B58**), Sale & Leaseback including the **2024 Para 102A** variable-payment amendment, and Finance vs Operating **Lessor Accounting (Ind AS 116.61–97)**.
