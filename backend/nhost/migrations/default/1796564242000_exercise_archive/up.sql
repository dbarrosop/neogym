ALTER TABLE public.exercises
  ADD COLUMN archived boolean NOT NULL DEFAULT false,
  ADD CONSTRAINT exercises_private_archive_check CHECK (NOT archived OR NOT is_public);
