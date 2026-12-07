-- Keep the bucket empty through the rollback, including during concurrent uploads.
LOCK TABLE storage.files IN SHARE ROW EXCLUSIVE MODE;

DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM storage.files WHERE bucket_id = 'custom_exercise_images') THEN
    RAISE EXCEPTION 'Purge custom exercise images and verify Storage cleanup before rollback';
  END IF;
END $$;
SET LOCAL ROLE postgres;
SELECT cron.unschedule('neogym-custom-exercise-images');
DROP TRIGGER keep_custom_exercise_file_identity ON storage.files;
DROP TRIGGER attach_custom_exercise_upload ON storage.files;
RESET ROLE;
DROP FUNCTION public.cleanup_custom_exercise_images();
DROP TRIGGER validate_exercise_images ON public.exercises;
DROP FUNCTION public.validate_exercise_images();
DROP FUNCTION public.keep_custom_exercise_file_identity();
DROP FUNCTION public.attach_custom_exercise_upload();
DROP TABLE public.exercise_image_uploads;
DELETE FROM storage.buckets WHERE id = 'custom_exercise_images';
