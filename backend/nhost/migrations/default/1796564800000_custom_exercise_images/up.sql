INSERT INTO storage.buckets (id, cache_control, min_upload_file_size, max_upload_file_size, presigned_urls_enabled)
VALUES ('custom_exercise_images', 'private, no-store', 1, 5242880, false);

CREATE TABLE public.exercise_image_uploads (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  exercise_id uuid NOT NULL REFERENCES public.exercises(id) ON DELETE CASCADE,
  slot smallint NOT NULL CHECK (slot IN (1, 2)),
  created_at timestamptz NOT NULL DEFAULT now(),
  file_id uuid UNIQUE REFERENCES storage.files(id) ON DELETE CASCADE CHECK (file_id = id)
);
CREATE INDEX exercise_image_uploads_exercise_id_idx ON public.exercise_image_uploads (exercise_id);

CREATE FUNCTION public.attach_custom_exercise_upload() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM storage.files_to_delete WHERE id = NEW.id) THEN
    RAISE EXCEPTION 'Exercise image ID is pending Storage cleanup' USING ERRCODE = '23514';
  END IF;
  UPDATE public.exercise_image_uploads AS u SET file_id = NEW.id
  FROM public.exercises AS e
  WHERE u.id = NEW.id AND u.exercise_id = e.id AND NOT e.is_public
    AND e.user_id = NEW.uploaded_by_user_id
    AND u.file_id IS NULL AND u.created_at > clock_timestamp() - interval '1 hour';
  IF NOT FOUND OR NEW.mime_type IS DISTINCT FROM 'image/jpeg'
      OR NEW.name IS DISTINCT FROM 'exercise-image.jpg' THEN
    RAISE EXCEPTION 'Exercise image requires a current unused owner reservation and a JPEG'
      USING ERRCODE = '23514';
  END IF;
  RETURN NULL;
END;
$$;
CREATE TRIGGER attach_custom_exercise_upload AFTER INSERT ON storage.files
FOR EACH ROW WHEN (NEW.bucket_id = 'custom_exercise_images')
EXECUTE FUNCTION public.attach_custom_exercise_upload();

CREATE FUNCTION public.keep_custom_exercise_file_identity() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF ROW(NEW.id, NEW.bucket_id, NEW.uploaded_by_user_id) IS DISTINCT FROM ROW(OLD.id, OLD.bucket_id, OLD.uploaded_by_user_id)
      OR coalesce(NEW.metadata, '{}'::jsonb) <> '{}'::jsonb THEN
    RAISE EXCEPTION 'A custom exercise file cannot change its ID, bucket, uploader or metadata' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER keep_custom_exercise_file_identity
BEFORE UPDATE OF id, bucket_id, uploaded_by_user_id, metadata ON storage.files
FOR EACH ROW WHEN (OLD.bucket_id = 'custom_exercise_images' OR NEW.bucket_id = 'custom_exercise_images')
EXECUTE FUNCTION public.keep_custom_exercise_file_identity();

-- Keep existing public catalog photos usable; no other private bucket is an
-- exercise image source. For new private images, verify the exercise AND slot.
CREATE FUNCTION public.validate_exercise_images() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  refs uuid[] := ARRAY[NEW.image_1_file_id, NEW.image_2_file_id];
BEGIN
  FOR slot_no IN 1..2 LOOP
    IF refs[slot_no] IS NULL THEN CONTINUE; END IF;
    IF NOT EXISTS (
      SELECT 1 FROM storage.files AS f
      WHERE f.id = refs[slot_no] AND (f.bucket_id = 'exercise_images' OR (
        NOT NEW.is_public AND NEW.user_id = f.uploaded_by_user_id
        AND f.bucket_id = 'custom_exercise_images' AND f.is_uploaded AND EXISTS (
          SELECT 1 FROM public.exercise_image_uploads AS u
          WHERE u.file_id = f.id AND u.exercise_id = NEW.id AND u.slot = slot_no
        )
      ))
    ) THEN
      RAISE EXCEPTION 'Exercise image must be a public catalog file or an uploaded file for this exercise and slot'
        USING ERRCODE = '23514';
    END IF;
  END LOOP;
  RETURN NEW;
END;
$$;
CREATE TRIGGER validate_exercise_images BEFORE INSERT OR UPDATE OF image_1_file_id, image_2_file_id, user_id, is_public
ON public.exercises FOR EACH ROW EXECUTE FUNCTION public.validate_exercise_images();

CREATE FUNCTION public.cleanup_custom_exercise_images() RETURNS void
LANGUAGE sql SET search_path = pg_catalog, pg_temp AS $$
  -- Storage queues object removal after its metadata is deleted.
  DELETE FROM storage.files AS f
  WHERE f.bucket_id = 'custom_exercise_images' AND f.created_at <= now() - interval '1 hour'
    AND NOT EXISTS (
      SELECT 1 FROM public.exercise_image_uploads AS u JOIN public.exercises AS e ON e.id = u.exercise_id
      WHERE u.file_id = f.id AND f.is_uploaded
        AND (e.image_1_file_id = f.id OR e.image_2_file_id = f.id)
    );
  DELETE FROM public.exercise_image_uploads WHERE file_id IS NULL AND created_at <= now() - interval '1 hour';
$$;
REVOKE EXECUTE ON FUNCTION public.cleanup_custom_exercise_images() FROM PUBLIC;
SET LOCAL ROLE postgres;
SELECT cron.schedule('neogym-custom-exercise-images', '12 * * * *', 'SELECT public.cleanup_custom_exercise_images()');
RESET ROLE;
