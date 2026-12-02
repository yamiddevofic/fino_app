-- El informe puede ser de un mes ("2026-11") o de un rango de meses
-- ("2026-09_2026-11"). La columna month guarda esa clave del periodo; cada
-- periodo tiene su propio cupo de generaciones.
alter table public.ai_reports drop constraint ai_reports_month_check;
alter table public.ai_reports add constraint ai_reports_month_check
  check (month ~ '^\d{4}-\d{2}(_\d{4}-\d{2})?$');
