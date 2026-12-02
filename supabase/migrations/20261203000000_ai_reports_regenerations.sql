-- El informe del mes se puede regenerar. generations cuenta cuantas veces
-- se genero; la funcion monthly-report lo usa para limitar el gasto en IA.
-- Los informes que ya existen cuentan como una generacion.
alter table public.ai_reports
  add column generations integer not null default 1
  check (generations >= 1);
