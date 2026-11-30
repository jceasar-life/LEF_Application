-- Enable preliminary intake only before approved disclosure configuration.
-- Run in staging first; client must authorize collection of real documents.
BEGIN;
ALTER TABLE public.applications ADD COLUMN IF NOT EXISTS awaiting_disclosures boolean NOT NULL DEFAULT false;
ALTER TABLE public.applications ADD COLUMN IF NOT EXISTS preliminary_signer_name text;
ALTER TABLE public.applications ADD COLUMN IF NOT EXISTS preliminary_signed_at timestamptz;
ALTER TABLE public.applications ADD COLUMN IF NOT EXISTS preliminary_signed_by uuid;
CREATE OR REPLACE FUNCTION lef_private.guard_preliminary_intake() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF TG_OP='INSERT' THEN
  IF current_user IN ('authenticated','anon') AND (NEW.awaiting_disclosures OR NEW.preliminary_signer_name IS NOT NULL OR NEW.preliminary_signed_at IS NOT NULL OR NEW.preliminary_signed_by IS NOT NULL) THEN
   RAISE EXCEPTION 'Preliminary marker is server-managed'; END IF;
 ELSE
  IF current_user IN ('authenticated','anon') AND (NEW.awaiting_disclosures IS DISTINCT FROM OLD.awaiting_disclosures OR NEW.preliminary_signer_name IS DISTINCT FROM OLD.preliminary_signer_name OR NEW.preliminary_signed_at IS DISTINCT FROM OLD.preliminary_signed_at OR NEW.preliminary_signed_by IS DISTINCT FROM OLD.preliminary_signed_by) THEN
   RAISE EXCEPTION 'Preliminary marker is server-managed'; END IF;
  IF OLD.awaiting_disclosures AND NEW.status IN ('approved','declined') THEN
   RAISE EXCEPTION 'Approved disclosures must be completed before a final decision'; END IF;
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION lef_private.guard_preliminary_intake() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS guard_preliminary_intake ON public.applications;
CREATE TRIGGER guard_preliminary_intake BEFORE INSERT OR UPDATE ON public.applications
FOR EACH ROW EXECUTE FUNCTION lef_private.guard_preliminary_intake();
CREATE OR REPLACE FUNCTION public.preliminary_intake_available() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT auth.uid() IS NOT NULL AND NOT coalesce((lef_private.submission_rules()->>'ready')::boolean,false);
$$;
DROP FUNCTION IF EXISTS public.submit_preliminary_application(uuid);
CREATE OR REPLACE FUNCTION public.submit_preliminary_application(p_application_id uuid,p_signer_name text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE a record; d jsonb; k text;
BEGIN
 SELECT x.*,p.auth_user_id INTO a FROM public.applications x JOIN public.applicants p ON p.id=x.applicant_id
 WHERE x.id=p_application_id FOR UPDATE OF x;
 IF NOT FOUND OR auth.uid() IS NULL OR a.auth_user_id IS DISTINCT FROM auth.uid() THEN
  RAISE EXCEPTION 'Application unavailable' USING ERRCODE='42501'; END IF;
 IF a.awaiting_disclosures AND a.status IN ('submitted','under_review') THEN RETURN a.id; END IF;
 IF NOT public.preliminary_intake_available() THEN RAISE EXCEPTION 'Preliminary intake is closed; use approved disclosures'; END IF;
 IF a.status<>'draft' THEN RAISE EXCEPTION 'Only drafts may be sent for preliminary review'; END IF;
 SELECT to_jsonb(x) INTO d FROM public.application_details x WHERE x.application_id=a.id;
 IF d IS NULL THEN RAISE EXCEPTION 'Save application details first'; END IF;
 FOREACH k IN ARRAY ARRAY['first_name','last_name','contact_email','contact_phone','address_line1','city','state_code','postal_code','monthly_income'] LOOP
  IF nullif(trim(d->>k),'') IS NULL THEN RAISE EXCEPTION 'Complete field: %',k; END IF;
 END LOOP;
 IF p_signer_name IS NULL OR length(trim(p_signer_name)) NOT BETWEEN 1 AND 200 OR
  lower(regexp_replace(trim(p_signer_name),'[[:space:]]+',' ','g')) IS DISTINCT FROM
  lower(regexp_replace(trim((d->>'first_name')||' '||(d->>'last_name')),'[[:space:]]+',' ','g')) THEN
  RAISE EXCEPTION 'Signature must match the applicant name'; END IF;
 IF d->>'contact_email'  !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' THEN RAISE EXCEPTION 'Valid contact email required'; END IF;
 IF (d->>'monthly_income')::numeric<0 THEN RAISE EXCEPTION 'Income must be nonnegative'; END IF;
 FOREACH k IN ARRAY (CASE WHEN a.loan_type='Business' THEN ARRAY['identity','income','business'] ELSE ARRAY['identity','income'] END) LOOP
  IF NOT EXISTS(SELECT 1 FROM public.documents doc JOIN storage.objects o ON o.bucket_id='lef-documents' AND o.name=doc.storage_path WHERE doc.application_id=a.id AND doc.document_type=k) THEN
   RAISE EXCEPTION 'Required uploaded document missing: %',k; END IF;
 END LOOP;
 UPDATE public.applications SET awaiting_disclosures=true,preliminary_signer_name=trim(p_signer_name),preliminary_signed_at=now(),preliminary_signed_by=auth.uid(),status='submitted',submitted_at=now() WHERE id=a.id;
 RETURN a.id;
END $$;
REVOKE ALL ON FUNCTION public.preliminary_intake_available(),public.submit_preliminary_application(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.preliminary_intake_available(),public.submit_preliminary_application(uuid,text) TO authenticated;
COMMIT;
