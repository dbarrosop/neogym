ALTER TABLE public.exercises
  DROP CONSTRAINT exercises_private_archive_check,
  DROP COLUMN archived;
