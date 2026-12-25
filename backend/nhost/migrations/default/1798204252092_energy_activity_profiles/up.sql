-- One rolling summary per account, not daily observations or HealthKit samples.
-- Index 0 is the full day's expected activity; index 24 is midnight.
CREATE FUNCTION public.valid_remaining_kcal(curve jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
  point jsonb;
  previous numeric := 30000;
  kcal numeric;
BEGIN
  IF jsonb_typeof(curve) <> 'array' THEN RETURN false; END IF;
  IF jsonb_array_length(curve) <> 25 THEN RETURN false; END IF;
  FOR point IN SELECT value FROM jsonb_array_elements(curve) LOOP
    IF jsonb_typeof(point) <> 'number' THEN RETURN false; END IF;
    kcal := point::numeric;
    IF kcal < 0 OR kcal >= 30000 OR kcal > previous THEN RETURN false; END IF;
    previous := kcal;
  END LOOP;
  RETURN previous = 0 AND (curve->0)::numeric > 0;
END;
$$;

CREATE TABLE public.energy_activity_profiles (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON UPDATE CASCADE ON DELETE CASCADE,
  profile_on date NOT NULL,
  day_count integer NOT NULL,
  remaining_kcal jsonb NOT NULL,
  CONSTRAINT energy_activity_profiles_days_check CHECK (day_count BETWEEN 7 AND 28),
  CONSTRAINT energy_activity_profiles_curve_check CHECK (public.valid_remaining_kcal(remaining_kcal))
);
