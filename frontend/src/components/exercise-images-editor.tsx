import { useEffect, useId, useRef, useState } from "react";
import { FormSection } from "@/components/patterns/form-actions";
import { StorageImage } from "@/components/storage-image";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { type ExerciseImageSlot, writeExerciseImage } from "@/lib/exercise-images";

export function ExerciseImagesEditor({
  id,
  image1,
  image2,
  disabled,
  onChange,
  onPendingChange,
}: {
  id: string;
  image1: string | null | undefined;
  image2: string | null | undefined;
  disabled: boolean;
  onChange: () => void;
  onPendingChange: (slot: ExerciseImageSlot, pending: boolean) => void;
}) {
  return (
    <FormSection
      card
      title="Exercise images"
      description="Add up to two images. Only you can see your uploads. Image changes save immediately."
    >
      <div className="grid gap-5 sm:grid-cols-2">
        <ImageSlot
          id={id}
          slot={1}
          existing={image1}
          disabled={disabled}
          onChange={onChange}
          onPendingChange={onPendingChange}
        />
        <ImageSlot
          id={id}
          slot={2}
          existing={image2}
          disabled={disabled}
          onChange={onChange}
          onPendingChange={onPendingChange}
        />
      </div>
    </FormSection>
  );
}

function ImageSlot({
  id,
  slot,
  existing,
  disabled,
  onChange,
  onPendingChange,
}: {
  id: string;
  slot: ExerciseImageSlot;
  existing: string | null | undefined;
  disabled: boolean;
  onChange: () => void;
  onPendingChange: (slot: ExerciseImageSlot, pending: boolean) => void;
}) {
  const control = useId();
  const [fileId, setFileId] = useState(existing);
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string>();
  const active = useRef<AbortController | null>(null);
  useEffect(() => () => active.current?.abort(), []);

  async function change(source: File | null) {
    if (active.current || disabled) {
      return;
    }
    const request = new AbortController();
    active.current = request;
    setError(undefined);
    setPending(true);
    onPendingChange(slot, true);
    try {
      const image = await writeExerciseImage(id, slot, source, request.signal);
      if (!request.signal.aborted) {
        setFileId(image);
        onChange();
      }
    } catch (error) {
      if (!request.signal.aborted) {
        setError(error instanceof Error ? error.message : "Couldn't change this image.");
      }
    } finally {
      active.current = null;
      if (!request.signal.aborted) {
        setPending(false);
        onPendingChange(slot, false);
      }
    }
  }

  return (
    <div className="grid content-start gap-2">
      <Label htmlFor={control}>Image {slot}</Label>
      {fileId ? (
        <StorageImage
          fileId={fileId}
          alt={`Exercise image ${slot}`}
          privateImage
          className="aspect-video w-full rounded-lg bg-background object-cover"
        />
      ) : null}
      <Input
        id={control}
        type="file"
        accept="image/jpeg,image/png,image/heic,image/heif,.heic,.heif"
        disabled={disabled || pending}
        onChange={(event) => {
          const file = event.currentTarget.files?.[0];
          event.currentTarget.value = "";
          if (file) {
            void change(file);
          }
        }}
      />
      {fileId ? (
        <Button
          type="button"
          className="justify-self-start"
          variant="outline"
          disabled={disabled || pending}
          onClick={() => void change(null)}
        >
          Remove image {slot}
        </Button>
      ) : null}
      {pending ? (
        <p role="status" className="text-sm text-muted-foreground">
          Updating image…
        </p>
      ) : null}
      {error ? (
        <p role="alert" className="text-sm text-destructive">
          {error}
        </p>
      ) : null}
    </div>
  );
}
