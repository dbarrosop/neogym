DROP TRIGGER normalize_energy_coverage ON public.daily_energy;
DROP FUNCTION public.normalize_energy_coverage();
ALTER TABLE public.daily_energy
  DROP COLUMN active_through,
  DROP COLUMN resting_through;
