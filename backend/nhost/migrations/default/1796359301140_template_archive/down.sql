ALTER TABLE public.nutrition_plans DROP COLUMN archived;

ALTER TABLE public.workouts
  DROP CONSTRAINT workouts_private_archive_check,
  DROP COLUMN archived;
