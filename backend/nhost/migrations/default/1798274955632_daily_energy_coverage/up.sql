-- These are the last sample ends behind the two totals, not sync times.
ALTER TABLE public.daily_energy
  ADD COLUMN active_through timestamptz,
  ADD COLUMN resting_through timestamptz;

-- Older watches can still replace the totals without supplying cutoffs.
-- Prefer an unknown cutoff to applying an old one to a different amount.
CREATE FUNCTION public.normalize_energy_coverage() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.notes IS DISTINCT FROM 'Imported from Apple Health'
     OR (TG_OP = 'UPDATE' AND NEW.energy_on IS DISTINCT FROM OLD.energy_on) THEN
    NEW.active_through := NULL;
    NEW.resting_through := NULL;
  END IF;

  IF NEW.active_kcal IS NULL OR (TG_OP = 'UPDATE'
      AND NEW.active_kcal IS DISTINCT FROM OLD.active_kcal
      AND NEW.active_through IS NOT DISTINCT FROM OLD.active_through) THEN
    NEW.active_through := NULL;
  END IF;
  IF NEW.resting_kcal IS NULL OR (TG_OP = 'UPDATE'
      AND NEW.resting_kcal IS DISTINCT FROM OLD.resting_kcal
      AND NEW.resting_through IS NOT DISTINCT FROM OLD.resting_through) THEN
    NEW.resting_through := NULL;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER normalize_energy_coverage
BEFORE INSERT OR UPDATE ON public.daily_energy
FOR EACH ROW EXECUTE FUNCTION public.normalize_energy_coverage();
