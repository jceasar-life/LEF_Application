# LEF final intake update — December 2, 2026

## Deployment (existing Supabase database)

1. Back up the existing database/configuration; use a staging project and fictional applicants. Verify migrations 03–07 are already installed and the `lef-documents` Storage bucket is private. The supplied migration 02 ends mid-table definition; the old rollback test file is also truncated. Do not rerun them or recreate the live database from this archive.
2. Confirm the supplied disclosure and attestation, demographic categories/collection rules, and the requirement for all three documents for **both** Personal and Business loans with LEF before activating real intake. The supplied credit authorization is limited to financial counseling; the application does not pull a credit report.
3. Open `database/migrations/08_Final_Intake_And_Shared_Staff.sql` in Supabase > SQL Editor > New query and execute the entire file as the database owner. It is transactional and preserves existing records. Expected final result: `08 installed: shared staff queue and final disclosures/document rules`. If it fails, do not delete policies or tables; review the error and roll back the transaction.
4. Run `database/migrations/09_Required_Demographics.sql` after 08. If 08 was already applied, only 09 is new. Test with fictional applicants only until LEF confirms its authority to require actual demographic answers.
5. Merge the updated frontend files into GitHub and redeploy as usual. Do not put a service-role key in the frontend. The supplied public/publishable key is unchanged. Open `staff.html` for the real staff dashboard; `admin-demo.html` remains fictional.
6. In the repository, run `npm test`, then `python3 -m http.server 8000` and open `http://localhost:8000`. Complete the staging tests below before production. Use normal authenticated sessions, not the SQL owner or service-role key, for permission testing.

## Changes

- Step 4 has a checklist showing actual uploaded metadata by type, a count from 0 to 3, and clear required/optional labels. The backend also checks that each required category has a real stored object before submission. The applicant can still save drafts with incomplete uploads.
- Step 5 retains the existing review page, adds gender, race and Hispanic/Non-Hispanic dropdowns without a second income field, then shows the client-provided credit authorization and the screenshot's truthfulness attestation with separate checkboxes. The existing typed-name electronic signature is retained; no drawn signature pad is added. The application date is displayed, and the existing database consent/history records capture timestamps. The exact disclosure wording is served from the trusted database, not hardcoded in the browser.
- The three demographic responses use the existing `application_details.demographics` JSONB object; blank values are stored as null. No demographic field is used in scoring or displayed in the staff decision worksheet. Gender, race and ethnicity are required for official and fictional preview submission; incomplete drafts remain saveable. Ethnicity has exactly two substantive options (Hispanic and Non-Hispanic). No refusal option is included in this staging implementation, per the requested behavior. Before real intake, LEF must verify collection authority and whether a refusal option is required under Regulation B (https://www.consumerfinance.gov/rules-policy/regulations/1002/5/ and https://www.consumerfinance.gov/rules-policy/regulations/1002/107/). Do not deploy the mandatory-answer rule to production without that review. Existing staff detail-row access may expose demographic data via direct API queries; this patch does not establish a separate field-level reporting firewall. Review collection authority and access separation before production.
- All authenticated `reviewer`/`admin` accounts can access submitted applications and private documents without an assignment. This also permits those staff to use the existing review/status RPC. Borrower-owned drafts remain private from other staff, subject to live policy validation. Existing reviewer assignments are kept in the database for historical compatibility; the old assignment RPC is revoked from browser roles. No role-management privileges have been broadened.
- Existing approved disclosure configuration is preserved except for the replaced attestation/credit authorization and added document types. If the system was not configured, migration 08 uses the baseline required fields and no company-name requirement because the form has no standalone company-name field. If a previously approved configuration still requires `business_details.company_name` or other fields not collected, a Business submission can still fail; confirm those existing rules with LEF rather than silently removing them.
- Once configured, official submission fails closed if the required disclosures are unavailable. The previous preliminary intake fallback is not offered. Historical preliminary submissions with `awaiting_disclosures=true` are NOT automatically converted or approved; they need an approved follow-up consent workflow. The designated fictional demo RPC is retained, but also requires all three document categories after migrations 08–09.
- Official signing still uses the existing sequence of consent RPCs followed by submission RPC, not a new atomic signature transaction. If a submission fails after acknowledgment, previously recorded consents remain; retry with the same signer. The database now rejects final submission if stored signer names do not match the saved applicant's name. If a prior recorded consent uses a different name, seek a reviewed correction workflow rather than changing historical evidence.

## Staging acceptance checklist (not run against live Supabase)

| Test | Expected result |
|---|---|
| Save/reload final-page dropdowns | Values restored; leaving them blank is allowed only for drafts |
| Each demographic field blank, including direct submission RPC | Submission blocked; no status change |
| All three demographics completed and saved | Demographic validation passes |
| Unchecked attestation or authorization | No official submission |
| Incorrect typed name | No official submission; direct RPC submission cannot bypass matching stored signature |
| Upload 2 of 3 categories | Checklist indicates which is missing; both Personal and Business submission blocked |
| Upload Other instead of required category | Still blocked |
| Upload all 3 and acknowledge both disclosures | Application submitted once; confirmation and status page available |
| Two distinct reviewer accounts + one admin | Each sees the same submitted applications (including unassigned ones) and can open/download their documents |
| Reviewer tries to change borrower draft | Denied; no direct edit access |
| Two separate borrowers | Each can read only their own application and files; cannot enter staff queue |
| Signed out | No access to applications, roles or private files |
| Existing data | Historical assignments, decisions, and consents retained; old preliminary applications remain flagged |
| Private storage | Direct public URLs fail; signed-in authorized staff download succeeds |
| Scoring | Same financial inputs with different demographics give identical score |

The 16 JavaScript tests pass, including document requirements, disclosure checks, and draft demographic mapping. JavaScript syntax was checked. Browser navigation was blocked by the execution environment; no live database, PostgreSQL runtime, or real Storage integration was available. The SQL migration and RLS changes require staging execution and verification. Historical `database/docs/VALIDATION.md` refers to an older version and is not evidence for this migration.
