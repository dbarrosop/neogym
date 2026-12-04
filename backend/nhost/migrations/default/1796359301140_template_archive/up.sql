ALTER TABLE public.workouts
  ADD COLUMN archived boolean NOT NULL DEFAULT false,
  ADD CONSTRAINT workouts_private_archive_check CHECK (NOT archived OR NOT is_public);

ALTER TABLE public.nutrition_plans
  ADD COLUMN archived boolean NOT NULL DEFAULT false;
