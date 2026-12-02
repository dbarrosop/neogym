import { expect, test } from "bun:test";
import { nutritionPlanInsert } from "@/lib/nutrition-plan-input";

const meal = {
  kind: "meal",
  mealId: "meal-1",
  slotTime: "08:00",
  label: "Breakfast",
  position: 0,
} as const;
const food = {
  kind: "food",
  foodId: "food-1",
  grams: 75.5,
  slotTime: "08:00",
  label: "",
  position: 1,
} as const;

test("single-kind plans omit the unused nested relationship", () => {
  expect(nutritionPlanInsert({ name: "Protein", description: "", entries: [meal] })).toEqual({
    name: "Protein",
    description: null,
    nutritionPlanMeals: {
      data: [{ mealId: "meal-1", slotTime: "08:00", label: "Breakfast", position: 0 }],
    },
  });
  expect(nutritionPlanInsert({ name: "Snack", description: "", entries: [food] })).toEqual({
    name: "Snack",
    description: null,
    nutritionPlanFoods: {
      data: [{ foodId: "food-1", grams: 75.5, slotTime: "08:00", label: null, position: 1 }],
    },
  });
});

test("mixed plans send both relationships and preserve slot positions", () => {
  const object = nutritionPlanInsert({
    name: "Mixed",
    description: "Notes",
    entries: [meal, food],
  });
  expect(object.nutritionPlanMeals?.data[0]?.position).toBe(0);
  expect(object.nutritionPlanFoods?.data[0]?.position).toBe(1);
});
