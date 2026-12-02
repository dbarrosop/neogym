import { useMutation, useQueryClient } from "@tanstack/react-query";
import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { toast } from "sonner";
import { NutritionPlanForm, type NutritionPlanFormValues } from "@/components/nutrition-plan-form";
import { FormPage } from "@/components/patterns/form-page";
import { graphql } from "@/gql";
import { gqlRequest } from "@/lib/graphql";
import { nutritionPlanInsert } from "@/lib/nutrition-plan-input";

const CreateNutritionPlanMutation = graphql(`
  mutation CreateNutritionPlan($object: nutritionPlans_insert_input!) {
    insertNutritionPlan(object: $object) {
      id
    }
  }
`);

export const Route = createFileRoute("/_authed/nutrition/plans/new")({
  component: NewNutritionPlanRoute,
});

const EMPTY_PLAN: NutritionPlanFormValues = {
  name: "",
  description: "",
  entries: [],
};

function NewNutritionPlanRoute() {
  const navigate = useNavigate();
  const queryClient = useQueryClient();

  const createMutation = useMutation({
    mutationFn: (values: NutritionPlanFormValues) =>
      gqlRequest(CreateNutritionPlanMutation, {
        object: nutritionPlanInsert(values),
      }),
    onSuccess: (data) => {
      queryClient.invalidateQueries({ queryKey: ["nutrition", "plans"] });
      queryClient.invalidateQueries({ queryKey: ["nutrition", "days"] });
      toast.success("Plan created");
      const id = data.insertNutritionPlan?.id;
      if (id) {
        navigate({ to: "/nutrition/plans/$planId", params: { planId: id }, replace: true });
      } else {
        navigate({ to: "/nutrition/plans", replace: true });
      }
    },
    onError: (error) => {
      toast.error(`Failed to create plan: ${error.message}`);
    },
  });

  return (
    <FormPage title="New plan" width="wide" layout="sections">
      <NutritionPlanForm
        initialValues={EMPTY_PLAN}
        submitLabel="Create plan"
        isSubmitting={createMutation.isPending}
        onSubmit={(values) => createMutation.mutate(values)}
        onCancel={() => navigate({ to: "/nutrition/plans", replace: true })}
      />
    </FormPage>
  );
}
