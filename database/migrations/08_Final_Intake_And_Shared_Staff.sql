-- 08: Final LEF intake requirements and shared staff queue.
-- Run the entire file as postgres in the EXISTING staging Supabase project after 01–07.
-- Client must confirm the provided disclosure text, demographic choices, and document rules before production.
-- No tables dropped, no assignments deleted, no historical consents altered.
BEGIN;
DO $$
BEGIN
 IF to_regclass('public.application_details') IS NULL
 OR to_regprocedure('lef_private.can_review_application(uuid)') IS NULL
 OR to_regprocedure('lef_private.can_view_application(uuid)') IS NULL
 OR to_regprocedure('lef_private.submission_rules()') IS NULL
 OR to_regprocedure('public.submit_preliminary_application(uuid,text)') IS NULL
 OR to_regprocedure('public.get_required_disclosures()') IS NULL
 OR to_regprocedure('public.assign_reviewer(uuid,uuid)') IS NULL
 OR to_regclass('public.staff_roles') IS NULL
 OR NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='applications' AND column_name='is_demo')
 OR NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='applications' AND column_name='awaiting_disclosures')
 OR EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname IN ('applications','applicants','application_details','documents','application_status_history','application_consents','staff_roles') AND NOT c.relrowsecurity)
 OR NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='application_details' AND column_name='demographics' AND data_type='jsonb')
 OR NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id='lef-documents' AND NOT public) THEN
  RAISE EXCEPTION 'Expected existing LEF schema, migrations 03–07 and private bucket. Check database setup first.';
 END IF;
END $$;

-- Staff authorization is based on the trusted staff_roles table, never a client flag.
CREATE OR REPLACE FUNCTION lef_private.is_shared_queue_staff() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS(SELECT 1 FROM public.staff_roles r
 WHERE r.user_id=auth.uid() AND r.role IN ('reviewer','admin'));
$$;
REVOKE ALL ON FUNCTION lef_private.is_shared_queue_staff() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION lef_private.is_shared_queue_staff() TO authenticated;

-- Preserve the installed functions' argument names (migration 02 in the supplied ZIP is truncated).
-- Replacing these existing helpers also updates the queue RPC, status RPC, and Storage read policy.
DO $migration$
DECLARE args text;
BEGIN
 SELECT pg_get_function_arguments('lef_private.can_review_application(uuid)'::regprocedure) INTO args;
 EXECUTE format('CREATE OR REPLACE FUNCTION lef_private.can_review_application(%s) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='''' AS %L', args,
  'SELECT lef_private.is_shared_queue_staff() AND EXISTS (SELECT 1 FROM public.applications a WHERE a.id=$1 AND a.status<>''draft'');');
 SELECT pg_get_function_arguments('lef_private.can_view_application(uuid)'::regprocedure) INTO args;
 EXECUTE format('CREATE OR REPLACE FUNCTION lef_private.can_view_application(%s) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='''' AS %L', args,
  'SELECT auth.uid() IS NOT NULL AND (EXISTS (SELECT 1 FROM public.applications a JOIN public.applicants p ON p.id=a.applicant_id WHERE a.id=$1 AND p.auth_user_id=auth.uid()) OR lef_private.can_review_application($1));');
END $migration$;
REVOKE ALL ON FUNCTION lef_private.can_review_application(uuid),lef_private.can_view_application(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION lef_private.can_review_application(uuid),lef_private.can_view_application(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION lef_private.can_read_shared_applicant(p_applicant_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT lef_private.is_shared_queue_staff() AND EXISTS(SELECT 1 FROM public.applications a
 WHERE a.applicant_id=p_applicant_id AND a.status<>'draft');
$$;
REVOKE ALL ON FUNCTION lef_private.can_read_shared_applicant(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION lef_private.can_read_shared_applicant(uuid) TO authenticated;

-- Add explicit SELECT policies for installations with assignment-specific policies.
-- No INSERT/UPDATE/DELETE rights are expanded; review transitions use the existing authorized RPC.
DROP POLICY IF EXISTS lef_shared_staff_read ON public.applicants;
CREATE POLICY lef_shared_staff_read ON public.applicants FOR SELECT TO authenticated
 USING(lef_private.can_read_shared_applicant(id));
DROP POLICY IF EXISTS lef_shared_staff_read ON public.applications;
CREATE POLICY lef_shared_staff_read ON public.applications FOR SELECT TO authenticated
 USING(lef_private.can_review_application(id));
DROP POLICY IF EXISTS lef_shared_staff_read ON public.application_details;
CREATE POLICY lef_shared_staff_read ON public.application_details FOR SELECT TO authenticated
 USING(lef_private.can_review_application(application_id));
DROP POLICY IF EXISTS lef_shared_staff_read ON public.documents;
CREATE POLICY lef_shared_staff_read ON public.documents FOR SELECT TO authenticated
 USING(lef_private.can_review_application(application_id));
DROP POLICY IF EXISTS lef_shared_staff_read ON public.application_status_history;
CREATE POLICY lef_shared_staff_read ON public.application_status_history FOR SELECT TO authenticated
 USING(lef_private.can_review_application(application_id));
DROP POLICY IF EXISTS lef_shared_staff_read ON public.application_consents;
CREATE POLICY lef_shared_staff_read ON public.application_consents FOR SELECT TO authenticated
 USING(lef_private.can_review_application(application_id));

-- Restrictive SELECT boundaries prevent a legacy assignment policy from exposing
-- another borrower's unfinished draft. Applicant ownership remains valid.
DROP POLICY IF EXISTS lef_final_view_boundary ON public.applications;
CREATE POLICY lef_final_view_boundary ON public.applications AS RESTRICTIVE FOR SELECT TO authenticated
 USING(lef_private.can_view_application(id));
DROP POLICY IF EXISTS lef_final_view_boundary ON public.application_details;
CREATE POLICY lef_final_view_boundary ON public.application_details AS RESTRICTIVE FOR SELECT TO authenticated
 USING(lef_private.can_view_application(application_id));
DROP POLICY IF EXISTS lef_final_view_boundary ON public.documents;
CREATE POLICY lef_final_view_boundary ON public.documents AS RESTRICTIVE FOR SELECT TO authenticated
 USING(lef_private.can_view_application(application_id));
DROP POLICY IF EXISTS lef_final_view_boundary ON public.application_status_history;
CREATE POLICY lef_final_view_boundary ON public.application_status_history AS RESTRICTIVE FOR SELECT TO authenticated
 USING(lef_private.can_view_application(application_id));
DROP POLICY IF EXISTS lef_final_view_boundary ON public.application_consents;
CREATE POLICY lef_final_view_boundary ON public.application_consents AS RESTRICTIVE FOR SELECT TO authenticated
 USING(lef_private.can_view_application(application_id));

-- Old assignments remain as historical data, but the browser can no longer assign reviewers.
REVOKE ALL ON FUNCTION public.assign_reviewer(uuid,uuid) FROM PUBLIC,anon,authenticated;

-- Staff can review using the existing status RPC, not edit borrower details/documents.
CREATE OR REPLACE FUNCTION lef_private.can_edit_own_draft(p_application_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS(SELECT 1 FROM public.applications a
 JOIN public.applicants p ON p.id=a.applicant_id WHERE a.id=p_application_id
 AND a.status='draft' AND p.auth_user_id=auth.uid());
$$;
REVOKE ALL ON FUNCTION lef_private.can_edit_own_draft(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION lef_private.can_edit_own_draft(uuid) TO authenticated;
DROP POLICY IF EXISTS lef_final_details_insert ON public.application_details;
CREATE POLICY lef_final_details_insert ON public.application_details AS RESTRICTIVE FOR INSERT TO authenticated
 WITH CHECK(lef_private.can_edit_own_draft(application_id));
DROP POLICY IF EXISTS lef_final_details_update ON public.application_details;
CREATE POLICY lef_final_details_update ON public.application_details AS RESTRICTIVE FOR UPDATE TO authenticated
 USING(lef_private.can_edit_own_draft(application_id)) WITH CHECK(lef_private.can_edit_own_draft(application_id));

-- Existing demographics JSONB stores the three responses (nullable for drafts; migration 09 requires them at submission). No new income field.
-- NOT VALID preserves legacy rows; newly inserted/updated rows must use supported values.
GRANT SELECT(demographics),INSERT(demographics),UPDATE(demographics) ON public.application_details TO authenticated;
ALTER TABLE public.application_details DROP CONSTRAINT IF EXISTS lef_final_demographics_choices;
ALTER TABLE public.application_details ADD CONSTRAINT lef_final_demographics_choices CHECK (
 (demographics->>'gender' IS NULL OR demographics->>'gender' IN ('Female','Male','Non-binary','Other')) AND
 (demographics->>'race' IS NULL OR demographics->>'race' IN ('American Indian or Alaska Native','Asian','Black or African American','Native Hawaiian or Other Pacific Islander','White','Two or more races','Other')) AND
 (demographics->>'ethnicity' IS NULL OR demographics->>'ethnicity' IN ('Hispanic','Non-Hispanic'))
) NOT VALID;

-- Configure the exact supplied wording and the attestation shown on the client's screenshot.
-- Preserve unrelated approved disclosures and rules if already configured. For a previously
-- unconfigured project, do not require company_name: the current form has no such field.
DO $configure$
DECLARE cfg jsonb := lef_private.submission_rules();
 new_disclosures jsonb := $json$[
  {
    "type": "application_attestation",
    "version": "2026-12-02-v1",
    "text": "All information provided is true and correct."
  },
  {
    "type": "credit_authorization",
    "version": "2026-12-02-v1",
    "text": "I hereby authorize the LIFE Empowerment Fund to access my credit report for purposes of providing me with financial counseling only for the date of the execution of this application indicated below. I understand that this inquiry into my credit constitutes a “soft inquiry” and will not adversely affect my credit or credit rating. While this credit report and score pulled by the LIFE Empowerment Fund on my behalf will be used to provide me with financial counseling, it is understood that I will not receive a copy of this credit report. Notwithstanding the foregoing, I understand that I have the right to dispute information with the credit bureau, to request reinvestigation, and to have corrected reports reissued to previous recipients of this credit report, if warranted.\n\n\nI understand that credit information is sensitive and that there may be inherent risks to accessing such data; I have had the opportunity to ask Joseph Ceasar and/or the Financial Opportunity Center questions regarding such risks. I further understand that all of my personal information will be held confidential by the LIFE Empowerment Fund."
  }
]$json$::jsonb;
 existing_disclosures jsonb;
BEGIN
 IF coalesce((cfg->>'ready')::boolean,false) THEN
  SELECT coalesce(jsonb_agg(value),'[]'::jsonb) INTO existing_disclosures
   FROM jsonb_array_elements(coalesce(cfg->'disclosures','[]'::jsonb))
   WHERE value->>'type' NOT IN ('application_attestation','credit_authorization');
  cfg := cfg || jsonb_build_object('disclosures',new_disclosures || existing_disclosures,
    'required_document_types', (SELECT jsonb_agg(DISTINCT v) FROM jsonb_array_elements_text(coalesce(cfg->'required_document_types','[]'::jsonb) || '["identity","income","business"]'::jsonb) AS t(v)));
 ELSE
  cfg := jsonb_build_object('ready',true,
   'required_fields','["first_name","last_name","contact_email","contact_phone","address_line1","city","state_code","postal_code","monthly_income"]'::jsonb,
   'business_required_keys','[]'::jsonb,
   'required_document_types','["identity","income","business"]'::jsonb,
   'disclosures',new_disclosures);
 END IF;
 EXECUTE format('CREATE OR REPLACE FUNCTION lef_private.submission_rules() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='''' AS %L', 'SELECT '||quote_literal(cfg::text)||'::jsonb;');
END $configure$;
REVOKE ALL ON FUNCTION lef_private.submission_rules() FROM PUBLIC,anon,authenticated;

-- Defense in depth: every draft->submitted transition (including a test submission)
-- must have metadata AND a real stored object for each of the three categories.
-- Official submissions must also have the signed current disclosures; the demo-only
-- RPC remains a fictional test path, and the prior preliminary path is closed.
CREATE OR REPLACE FUNCTION lef_private.guard_final_intake() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE k text; cfg jsonb; d jsonb; applicant_name text;
BEGIN
 IF OLD.status <> 'draft' OR NEW.status <> 'submitted' THEN RETURN NEW; END IF;
 FOREACH k IN ARRAY ARRAY['identity','income','business'] LOOP
  IF NOT EXISTS(SELECT 1 FROM public.documents doc JOIN storage.objects o
    ON o.bucket_id='lef-documents' AND o.name=doc.storage_path
    WHERE doc.application_id=NEW.id AND doc.document_type=k) THEN
   RAISE EXCEPTION 'Required uploaded document missing: %',k;
  END IF;
 END LOOP;
 IF NEW.is_demo THEN RETURN NEW; END IF;
 IF NEW.awaiting_disclosures THEN RAISE EXCEPTION 'Preliminary intake is closed; complete official disclosures'; END IF;
 cfg := lef_private.submission_rules();
 IF NOT coalesce((cfg->>'ready')::boolean,false) THEN RAISE EXCEPTION 'Submission requirements not configured'; END IF;
 SELECT lower(regexp_replace(trim(first_name||' '||last_name),'[[:space:]]+',' ','g')) INTO applicant_name
 FROM public.application_details WHERE application_id=NEW.id;
 FOR d IN SELECT value FROM jsonb_array_elements(cfg->'disclosures') LOOP
  IF NOT EXISTS(SELECT 1 FROM public.application_consents c WHERE c.application_id=NEW.id
    AND c.consent_type=d->>'type' AND c.disclosure_version=d->>'version' AND c.disclosure_text=d->>'text'
    AND c.acknowledged AND c.acknowledged_by=auth.uid()
    AND lower(regexp_replace(trim(c.signer_name),'[[:space:]]+',' ','g'))=applicant_name) THEN
   RAISE EXCEPTION 'Current disclosure and matching signature required: %',d->>'type';
  END IF;
 END LOOP;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION lef_private.guard_final_intake() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS lef_guard_final_intake ON public.applications;
CREATE TRIGGER lef_guard_final_intake BEFORE UPDATE OF status ON public.applications
FOR EACH ROW EXECUTE FUNCTION lef_private.guard_final_intake();
COMMIT;
SELECT '08 installed: shared staff queue and final disclosures/document rules' AS result;
