import { useQueryClient } from "@tanstack/react-query";

export function useInvalidateExerciseReads() {
  const queryClient = useQueryClient();
  return (editing: boolean) => {
    const keys = ["exercises", "exercise-picker"];
    if (editing) {
      keys.push("sessions", "workouts", "today", "progress");
    }
    for (const key of keys) {
      void queryClient.invalidateQueries({ queryKey: [key] });
    }
  };
}
