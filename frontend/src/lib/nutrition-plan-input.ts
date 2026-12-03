import type { NutritionPlanFormValues } from "@/components/nutrition-plan-form";
import type { NutritionPlans_Insert_Input } from "@/gql/graphql";

export function nutritionPlanInsert(values: NutritionPlanFormValues): NutritionPlans_Insert_Input {
  const object: NutritionPlans_Insert_Input = {
    name: values.name,
    description: values.description || null,
  };
  const meals = values.entries.flatMap((entry) =>
    entry.kind === "meal"
      ? [
          {
            mealId: entry.mealId,
            slotTime: entry.slotTime,
            label: entry.label || null,
            position: entry.position,
          },
        ]
      : [],
  );
  const foods = values.entries.flatMap((entry) =>
    entry.kind === "food"
      ? [
          {
            foodId: entry.foodId,
            grams: entry.grams,
            slotTime: entry.slotTime,
            label: entry.label || null,
            position: entry.position,
          },
        ]
      : [],
  );
  // Constellation rejects nested data: []. A plan may contain just one kind of entry.
  if (meals.length > 0) {
    object.nutritionPlanMeals = { data: meals };
  }
  if (foods.length > 0) {
    object.nutritionPlanFoods = { data: foods };
  }
  return object;
}
