# Applicant FICO field — limited feature change (November 30, 2026)

## What changed

- `application.html`: Optional self-reported FICO field in **Step 2: Financial information** (whole numbers 300–850), also shown on the final review step. Does **not** request a credit report or authorize a credit pull.
- `js/fico.js`: Shared validation (blank -> `null`; invalid values rejected).
- `js/drafts.js`: Stores the entered score as `application_details.fico_score` using the existing draft save flow; all prior fields remain intact. A narrow fallback lets blank-FICO drafts still save against older schemas that have not yet installed migration 06; attempting to save a nonblank FICO without the column produces an explicit error.
- `js/application-draft.js`: Restores the saved FICO score when a borrower reopens their draft.
- `js/staff-dashboard.js` and `js/staff-scoring.js`: Staff review fetches the applicant-reported FICO value separately, keeping existing detail/documents functional if the new column has not yet been installed. The FICO point contribution appears automatically for **both personal and business** submissions. The draft score calculator now supports all staff-visible submitted applications, not only marked TEST records; the other factors are entered in the staff worksheet. FICO cannot be silently edited by staff for a real applicant in this worksheet.
- `database/migrations/06_Applicant_FICO_Score.sql`: New nullable `smallint` column with a 300–850 check, plus column permissions subject to the existing RLS. No tables are added or dropped; existing values, consent text, disclosure RPCs, and risk_evaluations are unchanged.

## Installation (database teammate / staging first)

1. Back up the current project and compare this change against your active GitHub main branch. **Do not rerun migrations 01–05.** The archived `02_LIFE_Expand_To_10_Tables.sql` in the user-supplied ZIP ends in the middle of the `application_details` definition; it is not a runnable base schema. Verify the REAL installed ten-table schema in Supabase before proceeding.
2. In a staging Supabase project's SQL Editor, run **the entire new** `database/migrations/06_Applicant_FICO_Score.sql` as a project owner. It checks that the table exists and has row-level security enabled. It changes no disclosure configuration. If it errors, review schema/policies; do not disable RLS.
3. Upload the updated static frontend files. Use an authenticated fictional borrower account to save and reopen both a draft with `fico_score=680` and one with blank FICO. Confirm both work. `application_details.fico_score` should be `680` or `NULL`, respectively.
4. Submit a fictional test application using your already approved/test submission pathway. In `staff.html` sign in as a reviewer assigned to that application (or admin). Open its review modal; verify borrower FICO **680** appears as **4/5 points**, without manual retyping. Try 300, 500, 600, 650, 700 and 850 to cover each scoring band. Verify the borrower's final review screen shows only their **reported FICO**, never staff score/points/rating.
5. With the other scoring factors missing, ensure no total/rating is displayed. Enter all remaining factors in the temporary staff worksheet; verify the total matches the unchanged calculator. Close and reopen: scores/other worksheet fields are not persisted. Check submitted records are read-only to borrowers and that one applicant cannot view or edit another applicant's FICO.
6. Run `npm test`. These tests validate the parsing, the new draft mapping, and unchanged score bands. They are not a replacement for live Auth/RLS/browser tests.

## Scope and limitations

- FICO is **self-reported and unverified**; no external credit bureau is accessed. LEF should confirm how it wants to ask applicants for scores and what its actual credit-pull/disclosure process will be before production.
- The existing rating matrix allocates **up to 5 of 31 points** to FICO. The staff screen computes those points immediately. An overall rating is **not possible** without the rest of the matrix inputs. The other factor entries are **not persisted** and are not automatically extracted from documents or monthly income.
- This is a **staff-only experimental worksheet** and does not write `risk_evaluations`, approve/deny a loan or send email. Actual credit decisions require client-approved rules and secure server-side calculations.
- The form's official disclosure flow and `get_required_disclosures`/`acknowledge_disclosure`/`submit_application` functions were not changed. Discuss wording and any legally required credit authorizations with LEF in the client meeting, not by silently changing this version.
- No connection was made to the deployed Supabase instance; permissions, staging deployment, and live integration need testing by your team.
