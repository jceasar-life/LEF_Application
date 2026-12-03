-- 09: Require gender, race and ethnicity for new final submissions.
-- Run after migration 08 in staging. Confirm LEF's legal authority before real intake:
-- Regulation B restricts demographic collection and may require a decline option.
-- Existing applications and incomplete drafts are not rewritten.
BEGIN;
DO $$
BEGIN
 IF to_regprocedure('lef_private.guard_final_intake()') IS NULL OR NOT EXISTS (
  SELECT 1 FROM pg_trigger WHERE tgrelid='public.applications'::regclass
  AND tgname='lef_guard_final_intake' AND NOT tgisinternal AND tgenabled IN ('O','A')
 ) THEN RAISE EXCEPTION 'Install migration 08 before migration 09'; END IF;
END $$;

CREATE OR REPLACE FUNCTION lef_private.guard_required_demographics() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF OLD.status = 'draft' AND NEW.status = 'submitted' THEN
  IF NOT EXISTS (
   SELECT 1 FROM public.application_details d WHERE d.application_id=NEW.id
   AND d.demographics->>'gender' IN ('Female','Male','Non-binary','Other')
   AND d.demographics->>'race' IN ('American Indian or Alaska Native','Asian','Black or African American','Native Hawaiian or Other Pacific Islander','White','Two or more races','Other')
   AND d.demographics->>'ethnicity' IN ('Hispanic','Non-Hispanic')
  ) THEN
   RAISE EXCEPTION 'Gender, race and ethnicity are required before submission. Complete and save all three demographic fields.';
  END IF;
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION lef_private.guard_required_demographics() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS lef_guard_required_demographics ON public.applications;
CREATE TRIGGER lef_guard_required_demographics BEFORE UPDATE OF status ON public.applications
FOR EACH ROW EXECUTE FUNCTION lef_private.guard_required_demographics();
COMMIT;
SELECT '09 installed: demographics required for new submissions' AS result;
