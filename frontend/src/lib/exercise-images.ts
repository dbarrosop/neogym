import { graphql } from "@/gql";
import { gqlRequest } from "@/lib/graphql";
import { nhost } from "@/lib/nhost/client";
import { JPEG_LIMIT } from "@/lib/progress-photos/api";
import { preparePhoto } from "@/lib/progress-photos/prepare";

const IMAGE_TYPE = /^image\/(jpeg|png|webp)(;|$)/i;

export type ExerciseImageSlot = 1 | 2;

export const ReserveExerciseImage = graphql(`
  mutation ReserveExerciseImage($object: exerciseImageUploads_insert_input!) {
    insertExerciseImageUpload(object: $object) { id }
  }
`);

export const SetExerciseImage = graphql(`
  mutation SetExerciseImage($id: uuid!, $set: exercises_set_input!) {
    updateExercise(pk_columns: { id: $id }, _set: $set) { id }
  }
`);

function uncached(signal: AbortSignal): RequestInit {
  return { signal, cache: "no-store", redirect: "error" };
}

export async function writeExerciseImage(
  exerciseId: string,
  slot: ExerciseImageSlot,
  source: File | null,
  signal: AbortSignal,
) {
  let fileId: string | null = null;
  if (source) {
    const jpeg = await preparePhoto(source, signal);
    const reservation = await gqlRequest(
      ReserveExerciseImage,
      { object: { exerciseId, slot } },
      uncached(signal),
    );
    const id = reservation.insertExerciseImageUpload?.id;
    if (!id) {
      throw new Error("Couldn't reserve an upload for this exercise.");
    }
    const { body } = await nhost.storage.uploadFiles(
      {
        "bucket-id": "custom_exercise_images",
        "metadata[]": [{ id }],
        "file[]": [new File([jpeg], "exercise-image.jpg", { type: "image/jpeg" })],
      },
      uncached(signal),
    );
    const [uploaded] = body.processedFiles ?? [];
    if (body.processedFiles?.length !== 1 || uploaded?.id !== id || uploaded?.isUploaded !== true) {
      throw new Error("The image upload didn't finish. Try again.");
    }
    fileId = id;
  }
  signal.throwIfAborted();
  const set = slot === 1 ? { image1FileId: fileId } : { image2FileId: fileId };
  const { updateExercise } = await gqlRequest(
    SetExerciseImage,
    { id: exerciseId, set },
    uncached(signal),
  );
  if (updateExercise?.id !== exerciseId) {
    throw new Error("Couldn't update the image for this exercise.");
  }
  return fileId;
}

export async function fetchPrivateExerciseImage(id: string, signal: AbortSignal) {
  const { body, headers } = await nhost.storage.getFile(id, undefined, uncached(signal));
  if (
    body.size === 0 ||
    body.size > JPEG_LIMIT ||
    !IMAGE_TYPE.test(headers.get("Content-Type") ?? "")
  ) {
    throw new Error("Image unavailable.");
  }
  return body;
}
