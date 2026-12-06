DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM storage.files WHERE bucket_id = 'custom_exercise_images') THEN
    RAISE EXCEPTION 'Purge custom exercise images and verify Storage cleanup before rollback';
  END IF;
END $$;
SET LOCAL ROLE postgres;
SELECT cron.unschedule('neogym-custom-exercise-images');
RESET ROLE;
DROP FUNCTION public.cleanup_custom_exercise_images();
DROP TRIGGER validate_exercise_images ON public.exercises;
DROP FUNCTION public.validate_exercise_images();
DROP TRIGGER keep_custom_exercise_file_identity ON storage.files;
DROP FUNCTION public.keep_custom_exercise_file_identity();
DROP TRIGGER attach_custom_exercise_upload ON storage.files;
DROP FUNCTION public.attach_custom_exercise_upload();
DROP TABLE public.exercise_image_uploads;
DELETE FROM storage.buckets WHERE id = 'custom_exercise_images';
