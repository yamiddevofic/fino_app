// Informe financiero con IA (OpenRouter) de un mes o de un rango de meses,
// uno por cuenta y por periodo.
//
// La app envia solo un resumen de estadisticas (totales, categorias,
// alertas), nunca los registros. La IA devuelve el contenido en JSON y esta
// funcion lo pone en una plantilla HTML; todo el texto se escapa, asi que la
// IA no puede inyectar codigo. El informe queda guardado en ai_reports (la
// columna month guarda la clave del periodo: "2026-11" o "2026-09_2026-11")
// y, si ya existe, se devuelve sin volver a llamar a la IA, salvo que se
// pida regenerarlo (hasta MAX_GENERATIONS veces por periodo).
//
// Secretos de la funcion (Supabase > Edge Functions > Secrets):
//   OPENROUTER_API_KEY  clave de OpenRouter (obligatoria)
//   OPENROUTER_MODEL    modelo a usar (opcional)

import { createClient } from "npm:@supabase/supabase-js@2";

const DEFAULT_MODEL = "google/gemini-2.5-flash";
const MAX_STATS_CHARS = 20000;
/// Veces que se puede generar el informe de un periodo, contando la primera.
const MAX_GENERATIONS = 3;
/// Meses que puede abarcar un informe.
const MAX_PERIOD_MONTHS = 12;
/// Hasta cuantos meses atras se puede pedir un informe, contando el actual.
const MAX_MONTHS_BACK = 24;
/// Un informe "pendiente" mas viejo que esto se considera fallido.
const STALE_PENDING_MS = 3 * 60 * 1000;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

/// Mes actual en Colombia, "AAAA-MM".
function currentMonth(): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Bogota",
    year: "numeric",
    month: "2-digit",
  }).formatToParts(new Date());
  const get = (t: string) => parts.find((p) => p.type === t)!.value;
  return `${get("year")}-${get("month")}`;
}

interface Period {
  from: string;
  to: string;
  months: number;
  /// Clave en ai_reports.
  key: string;
}

/// Indice de un mes "AAAA-MM" para comparar y contar meses.
function monthIndex(month: string): number {
  const [y, m] = month.split("-").map(Number);
  return y * 12 + m - 1;
}

/// Periodo pedido por la app; sin periodo, el mes actual (asi siguen
/// funcionando las versiones anteriores de la app). null si no es valido.
function parsePeriod(raw: unknown, current: string): Period | null {
  const body = (raw ?? { from: current, to: current }) as Record<string, unknown>;
  const valid = (v: unknown) =>
    typeof v === "string" && /^\d{4}-(0[1-9]|1[0-2])$/.test(v);
  if (!valid(body.from) || !valid(body.to)) return null;
  const from = body.from as string;
  const to = body.to as string;
  const months = monthIndex(to) - monthIndex(from) + 1;
  if (months < 1 || months > MAX_PERIOD_MONTHS) return null;
  if (monthIndex(to) > monthIndex(current)) return null;
  if (monthIndex(current) - monthIndex(from) >= MAX_MONTHS_BACK) return null;
  return { from, to, months, key: months === 1 ? from : `${from}_${to}` };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Método no permitido" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
  });
  const { data: { user } } = await userClient.auth.getUser();
  if (!user) return json({ error: "Inicia sesión para generar el informe." }, 401);

  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  let stats: Record<string, unknown>;
  let regenerate = false;
  let period: Period | null;
  try {
    const body = await req.json();
    stats = body?.stats;
    regenerate = body?.regenerate === true;
    period = parsePeriod(body?.period, currentMonth());
    if (!stats || typeof stats !== "object") throw new Error();
    if (JSON.stringify(stats).length > MAX_STATS_CHARS) throw new Error();
  } catch {
    return json({ error: "Datos del informe no válidos." }, 400);
  }
  if (!period) {
    return json({
      error: `Elige hasta ${MAX_PERIOD_MONTHS} meses dentro de los últimos ${MAX_MONTHS_BACK}.`,
    }, 400);
  }
  const month = period.key;

  const { data: existing } = await admin
    .from("ai_reports")
    .select("status, html, updated_at, generations")
    .eq("user_id", user.id)
    .eq("month", month)
    .maybeSingle();

  const generations: number = existing?.generations ?? 0;
  if (existing?.status === "ready") {
    if (!regenerate) {
      return json({ month, html: existing.html, cached: true, generations });
    }
    if (generations >= MAX_GENERATIONS) {
      return json({
        error: `Ya generaste este informe ${MAX_GENERATIONS} veces.`,
      }, 429);
    }
  }
  if (
    existing?.status === "pending" &&
    Date.now() - Date.parse(existing.updated_at) < STALE_PENDING_MS
  ) {
    return json({ error: "El informe se está generando. Intenta en un minuto." }, 409);
  }

  const apiKey = Deno.env.get("OPENROUTER_API_KEY");
  if (!apiKey) {
    return json({ error: "Falta configurar la clave de OpenRouter en Supabase." }, 503);
  }
  const model = Deno.env.get("OPENROUTER_MODEL") || DEFAULT_MODEL;

  // Reserva el mes antes de llamar a la IA, para no pagar dos informes si
  // llegan dos peticiones a la vez: la actualizacion solo prospera si la
  // fila sigue como se leyo. Al regenerar, el informe anterior se conserva
  // en html hasta tener el nuevo.
  const claimed = existing
    ? await admin.from("ai_reports")
      .update({
        status: "pending",
        model,
        generations: existing.status === "ready" ? generations + 1 : generations,
      })
      .eq("user_id", user.id).eq("month", month)
      .eq("status", existing.status).eq("generations", generations)
      .select("month")
    : await admin.from("ai_reports")
      .insert({ user_id: user.id, month, status: "pending", model, generations: 1 })
      .select("month");
  if (claimed.error || !claimed.data?.length) {
    return json({ error: "El informe se está generando. Intenta en un minuto." }, 409);
  }

  try {
    const content = await askModel(apiKey, model, period, stats);
    const html = renderReport(period, stats, content, model);
    await admin.from("ai_reports").update({ status: "ready", html })
      .eq("user_id", user.id).eq("month", month);
    const used = existing?.status === "ready" ? generations + 1 : Math.max(generations, 1);
    return json({ month, html, cached: false, generations: used });
  } catch (e) {
    // Un intento fallido no gasta el cupo del mes. Si habia un informe se
    // recupera tal cual; si no, se borra la reserva para poder reintentar.
    if (existing?.html) {
      await admin.from("ai_reports")
        .update({ status: "ready", generations: Math.max(generations, 1) })
        .eq("user_id", user.id).eq("month", month).eq("status", "pending");
    } else {
      await admin.from("ai_reports").delete()
        .eq("user_id", user.id).eq("month", month).eq("status", "pending");
    }
    console.error(e);
    return json({ error: "No se pudo generar el informe. Intenta más tarde." }, 502);
  }
});

interface ReportContent {
  titulo: string;
  resumen: string;
  puntaje: number;
  puntaje_explicacion: string;
  consejos: Consejo[];
  lo_que_haces_bien: string[];
  secciones: { titulo: string; parrafos: string[]; puntos: string[] }[];
  meta_del_mes: string;
}

/// El centro del informe: un consejo hecho para esta persona.
interface Consejo {
  titulo: string;
  /// El dato de la persona que motiva el consejo.
  por_que: string;
  pasos: string[];
  /// Pesos al mes que podria liberar; null si no se puede estimar.
  ahorro_mensual: number | null;
  prioridad: string;
  tema: string;
}

const TEMAS: Record<string, string> = {
  gastos: "Gastos",
  ahorro: "Ahorro",
  deudas: "Deudas",
  habitos: "Hábitos",
  ingresos: "Ingresos",
};

const SYSTEM_PROMPT = `Eres un asesor financiero personal para una persona en Colombia (pesos colombianos, COP).
Recibes un resumen de estadísticas de un período, de un mes o de varios (no sus registros); se compara
con el período anterior del mismo largo. Lo más importante del informe son
los CONSEJOS PERSONALIZADOS: escritos para esta persona y no para cualquiera, en español neutro,
con un tono cálido, honesto y sin juicios morales sobre en qué gasta.

Cómo escribir cada consejo:
- Debe nacer de un dato concreto suyo: una categoría y su monto o su cambio frente al mes anterior,
  un gasto que se repite (por su nombre), los gastos hormiga, el día de la semana en que más gasta,
  su tasa de ahorro, sus meses de colchón, sus deudas o compras pendientes, o una de las alertas.
  En "por_que" cita ese dato con su cifra real.
- Prohibido el consejo genérico ("haz un presupuesto", "gasta menos") si no está atado a sus cifras.
- "pasos": 2 o 3 acciones concretas que pueda hacer esta semana (qué, cuánto, cuándo).
- "ahorro_mensual": pesos al mes que podría liberar, calculado con sus cifras y siendo prudente;
  null si el consejo no se puede medir en dinero. No sumes dos veces el mismo ahorro en dos consejos.
- Los consejos son obligatorios siempre, sea el período de un mes o de varios.
- Si el período tiene varios meses, basa los consejos en el promedio por mes y en cómo cambió de
  un mes a otro; el "ahorro_mensual" sigue siendo por mes.
- Ordénalos del de mayor impacto al de menor.
- No recomiendes productos financieros, bancos ni inversiones concretas.

Usa solo los datos recibidos; no inventes cifras. Cita montos con formato $ 1.234.567.
Responde SOLO un objeto JSON con esta forma exacta:
{"titulo": string, "resumen": string (2-3 frases),
 "puntaje": entero 0-100 (salud financiera), "puntaje_explicacion": string,
 "consejos": [{"titulo": string (imperativo y corto), "por_que": string, "pasos": [string],
   "ahorro_mensual": número | null, "prioridad": "alta"|"media"|"baja",
   "tema": "gastos"|"ahorro"|"deudas"|"habitos"|"ingresos"}] (3 a 5),
 "lo_que_haces_bien": [string] (1 a 3, con datos suyos; vacío si no hay nada que destacar),
 "secciones": [{"titulo": string, "parrafos": [string], "puntos": [string]}] (2 a 4, análisis breve),
 "meta_del_mes": string (una meta medible para el próximo mes, ligada al primer consejo)}`;

async function askModel(
  apiKey: string,
  model: string,
  period: Period,
  stats: Record<string, unknown>,
): Promise<ReportContent> {
  const messages = [
    { role: "system", content: SYSTEM_PROMPT },
    {
      role: "user",
      content: `Período del informe: ${periodName(period)} (${period.months} ${
        period.months === 1 ? "mes" : "meses"
      }).\nEstadísticas:\n${JSON.stringify(stats)}`,
    },
  ];
  // Si la respuesta no trae consejos (el centro del informe) se pide una
  // correccion; un informe sin consejos no se guarda.
  for (let attempt = 1; ; attempt++) {
    const { text, finish } = await callModel(apiKey, model, messages);
    let raw: Record<string, unknown> | null = null;
    try {
      raw = parseJson(text);
    } catch {
      // Se reintenta abajo.
    }
    const content = raw ? normalize(raw) : null;
    if (content && content.consejos.length > 0) return content;

    // Solo los nombres de las claves: nada de las cifras de la persona.
    console.warn("Respuesta sin consejos", {
      attempt,
      finish,
      keys: raw ? Object.keys(raw) : "sin JSON",
    });
    if (attempt >= 2) throw new Error("La IA no devolvió consejos");
    messages.push(
      { role: "assistant", content: text },
      {
        role: "user",
        content: "Tu respuesta no trae los consejos o no es un JSON válido. " +
          "Responde de nuevo SOLO el objeto JSON completo, con la forma exacta " +
          'pedida y con 3 a 5 elementos en "consejos".',
      },
    );
  }
}

async function callModel(
  apiKey: string,
  model: string,
  messages: { role: string; content: string }[],
): Promise<{ text: string; finish: string }> {
  const response = await fetch("https://openrouter.ai/api/v1/chat/completions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${apiKey}`,
      "Content-Type": "application/json",
      "X-Title": "Fino",
    },
    body: JSON.stringify({
      model,
      temperature: 0.4,
      max_tokens: 4500,
      response_format: { type: "json_object" },
      messages,
    }),
  });
  if (!response.ok) {
    throw new Error(`OpenRouter ${response.status}: ${await response.text()}`);
  }
  const data = await response.json();
  return {
    text: data?.choices?.[0]?.message?.content ?? "",
    finish: data?.choices?.[0]?.finish_reason ?? "",
  };
}

/// El objeto JSON de la respuesta, aunque venga con texto alrededor.
function parseJson(text: string): Record<string, unknown> {
  const start = text.indexOf("{");
  const end = text.lastIndexOf("}");
  if (start < 0 || end < start) throw new Error("Respuesta sin JSON");
  const value = JSON.parse(text.slice(start, end + 1));
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new Error("Respuesta sin objeto JSON");
  }
  return value;
}

function str(v: unknown, fallback = ""): string {
  return typeof v === "string" ? v.slice(0, 2000) : fallback;
}

function strs(v: unknown, max: number): string[] {
  return Array.isArray(v) ? v.map((x) => str(x)).filter(Boolean).slice(0, max) : [];
}

/// Si la IA envolvio el informe en otra clave ({"informe": {...}}), el
/// objeto de adentro.
function unwrap(raw: Record<string, unknown>): Record<string, unknown> {
  if ("consejos" in raw || "titulo" in raw) return raw;
  const inner = Object.values(raw).filter(
    (v) => v && typeof v === "object" && !Array.isArray(v),
  ) as Record<string, unknown>[];
  return inner.length === 1 ? inner[0] : raw;
}

/// Los consejos, aunque vengan con otro nombre o con los campos del formato
/// anterior (accion, impacto).
function rawConsejos(raw: Record<string, unknown>): Record<string, unknown>[] {
  const list = [raw.consejos, raw.consejos_personalizados, raw.recomendaciones]
    .find((v) => Array.isArray(v) && v.length > 0) as unknown[] | undefined;
  return (list ?? [])
    .filter((r) => r && typeof r === "object")
    .map((r) => {
      const c = r as Record<string, unknown>;
      return { ...c, titulo: c.titulo ?? c.accion, por_que: c.por_que ?? c.impacto };
    });
}

/// La IA puede devolver campos de más, de menos o con otro tipo.
function normalize(response: Record<string, unknown>): ReportContent {
  const raw = unwrap(response);
  const puntaje = Math.round(Number(raw.puntaje));
  return {
    titulo: str(raw.titulo, "Tu informe del mes"),
    resumen: str(raw.resumen),
    puntaje: Number.isFinite(puntaje) ? Math.min(100, Math.max(0, puntaje)) : 50,
    puntaje_explicacion: str(raw.puntaje_explicacion),
    secciones: (Array.isArray(raw.secciones) ? raw.secciones : []).slice(0, 6)
      .map((s: Record<string, unknown>) => ({
        titulo: str(s?.titulo),
        parrafos: strs(s?.parrafos, 4),
        puntos: strs(s?.puntos, 8),
      })).filter((s) => s.titulo),
    consejos: rawConsejos(raw).slice(0, 6)
      .map((r) => {
        const ahorro = Math.round(Number(r?.ahorro_mensual));
        return {
          titulo: str(r?.titulo),
          por_que: str(r?.por_que),
          pasos: strs(r?.pasos, 4),
          ahorro_mensual: r?.ahorro_mensual != null && Number.isFinite(ahorro) && ahorro > 0
            ? ahorro
            : null,
          prioridad: ["alta", "media", "baja"].includes(str(r?.prioridad))
            ? str(r?.prioridad)
            : "media",
          tema: Object.hasOwn(TEMAS, str(r?.tema)) ? str(r?.tema) : "gastos",
        };
      }).filter((r) => r.titulo),
    lo_que_haces_bien: strs(raw.lo_que_haces_bien, 3),
    meta_del_mes: str(raw.meta_del_mes),
  };
}

function esc(value: unknown): string {
  return String(value ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

function cop(value: unknown): string {
  const n = Number(value);
  if (!Number.isFinite(n)) return "—";
  const s = Math.abs(Math.round(n)).toString().replace(/\B(?=(\d{3})+(?!\d))/g, ".");
  return `${n < 0 ? "−" : ""}$ ${s}`;
}

function pct(value: unknown): string {
  const n = Number(value);
  return Number.isFinite(n) ? `${Math.round(n * 100)} %` : "—";
}

const MONTHS = [
  "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto",
  "septiembre", "octubre", "noviembre", "diciembre",
];

/// "noviembre de 2026", "septiembre a noviembre de 2026" o "noviembre de
/// 2025 a enero de 2026".
function periodName(period: Period): string {
  const name = (month: string, withYear: boolean) => {
    const [y, m] = month.split("-").map(Number);
    return withYear ? `${MONTHS[m - 1]} de ${y}` : MONTHS[m - 1];
  };
  if (period.months === 1) return name(period.from, true);
  const sameYear = period.from.slice(0, 4) === period.to.slice(0, 4);
  return `${name(period.from, !sameYear)} a ${name(period.to, true)}`;
}

/// Documento HTML autocontenido (sin scripts ni recursos externos), pensado
/// para verse en la app e imprimirse en A4.
function renderReport(
  period: Period,
  stats: Record<string, unknown>,
  c: ReportContent,
  model: string,
): string {
  const monthName = periodName(period);
  const categories = (Array.isArray(stats.categories) ? stats.categories : [])
    .slice(0, 8) as Record<string, unknown>[];
  const topCategory = Math.max(1, ...categories.map((x) => Number(x.total) || 0));
  const trend = (Array.isArray(stats.trend) ? stats.trend : []) as Record<string, unknown>[];
  const topTrend = Math.max(
    1,
    ...trend.flatMap((t) => [Number(t.income) || 0, Number(t.expense) || 0]),
  );
  const scoreColor = c.puntaje >= 70 ? "#059669" : c.puntaje >= 40 ? "#d97706" : "#e11d48";
  const savings = Number(stats.savings);
  const totalSavings = c.consejos.reduce((sum, t) => sum + (t.ahorro_mensual ?? 0), 0);

  return `<!doctype html>
<html lang="es"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Fino · Informe de ${esc(monthName)}</title>
<style>
  @page { size: A4; margin: 14mm; }
  * { box-sizing: border-box; }
  body { margin: 0; background: #f4f4f8; color: #1f2333; font: 15px/1.55 -apple-system, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  .page { max-width: 820px; margin: 0 auto; padding: 24px 18px 40px; }
  header { background: linear-gradient(135deg, #4338ca, #7c3aed); color: #fff; border-radius: 18px; padding: 24px; }
  header .brand { font-weight: 700; letter-spacing: .08em; font-size: 12px; opacity: .85; text-transform: uppercase; }
  header h1 { margin: 6px 0 8px; font-size: 26px; line-height: 1.2; }
  header p { margin: 0; opacity: .92; }
  .score { display: flex; align-items: center; gap: 16px; margin-top: 18px; background: rgba(255,255,255,.12); border-radius: 14px; padding: 12px 14px; }
  .score b { font-size: 34px; line-height: 1; }
  .grid { display: grid; grid-template-columns: repeat(4, 1fr); gap: 10px; margin: 18px 0; }
  .kpi { background: #fff; border-radius: 14px; padding: 12px 14px; border: 1px solid #e6e6ef; }
  .kpi span { display: block; font-size: 12px; color: #6b6f80; }
  .kpi b { font-size: 18px; }
  section { background: #fff; border: 1px solid #e6e6ef; border-radius: 16px; padding: 18px 20px; margin: 14px 0; break-inside: avoid; }
  h2 { font-size: 17px; margin: 0 0 10px; color: #312e81; }
  ul { margin: 8px 0 0; padding-left: 20px; }
  li { margin: 4px 0; }
  .bar { display: grid; grid-template-columns: 150px 1fr 110px; gap: 10px; align-items: center; margin: 7px 0; font-size: 14px; }
  .bar .track { background: #eef0f6; border-radius: 6px; height: 10px; overflow: hidden; }
  .bar .fill { background: #e11d48; height: 100%; border-radius: 6px; }
  .bar .val { text-align: right; font-variant-numeric: tabular-nums; }
  .trend { display: flex; align-items: flex-end; gap: 14px; height: 140px; padding-top: 8px; }
  .trend .m { flex: 1; display: flex; flex-direction: column; align-items: center; gap: 6px; font-size: 12px; color: #6b6f80; }
  .trend .pair { display: flex; gap: 4px; align-items: flex-end; height: 110px; }
  .trend .pair i { width: 12px; border-radius: 4px 4px 0 0; display: block; }
  .legend { font-size: 12px; color: #6b6f80; margin-top: 6px; }
  .legend i { display: inline-block; width: 10px; height: 10px; border-radius: 3px; margin: 0 4px 0 10px; vertical-align: middle; }
  table { width: 100%; border-collapse: collapse; font-size: 14px; }
  td, th { text-align: left; padding: 8px 6px; border-bottom: 1px solid #eef0f6; vertical-align: top; }
  .tag { font-size: 11px; font-weight: 700; padding: 2px 8px; border-radius: 99px; text-transform: uppercase; }
  .alta { background: #ffe4e6; color: #be123c; } .media { background: #fef3c7; color: #b45309; } .baja { background: #dcfce7; color: #047857; }
  .goal { background: #eef2ff; border-color: #c7d2fe; }
  .advice { margin: 22px 0 8px; }
  .advice-head { display: flex; flex-wrap: wrap; align-items: flex-end; justify-content: space-between; gap: 10px; margin-bottom: 12px; }
  .advice-head h2 { font-size: 22px; margin: 0; color: #1f2333; }
  .advice-head p { margin: 2px 0 0; color: #6b6f80; font-size: 14px; }
  .potential { background: #dcfce7; color: #047857; border-radius: 12px; padding: 8px 12px; font-size: 13px; text-align: right; }
  .potential b { display: block; font-size: 20px; font-variant-numeric: tabular-nums; }
  .tip { display: grid; grid-template-columns: 40px 1fr; gap: 14px; background: #fff; border: 1px solid #e6e6ef; border-left: 6px solid #d97706; border-radius: 16px; padding: 18px 20px; margin: 12px 0; break-inside: avoid; }
  .tip.p-alta { border-left-color: #e11d48; } .tip.p-baja { border-left-color: #059669; }
  .tip .num { width: 36px; height: 36px; border-radius: 50%; background: linear-gradient(135deg, #4338ca, #7c3aed); color: #fff; font-weight: 700; display: flex; align-items: center; justify-content: center; }
  .tip h3 { margin: 4px 0 8px; font-size: 18px; line-height: 1.3; }
  .tip .labels { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; }
  .tip .theme { background: #eef2ff; color: #4338ca; }
  .tip .why { background: #f6f7fb; border-radius: 10px; padding: 10px 12px; margin: 10px 0 0; font-size: 14px; }
  .tip .why span { display: block; font-size: 11px; font-weight: 700; letter-spacing: .06em; text-transform: uppercase; color: #6b6f80; margin-bottom: 2px; }
  .tip ul.steps { list-style: none; padding: 0; margin: 12px 0 0; }
  .tip ul.steps li { position: relative; padding-left: 26px; margin: 6px 0; }
  .tip ul.steps li::before { content: ""; position: absolute; left: 0; top: 3px; width: 14px; height: 14px; border: 2px solid #a5b4fc; border-radius: 4px; }
  .tip .save { display: inline-block; margin-top: 10px; background: #dcfce7; color: #047857; font-weight: 700; font-size: 13px; border-radius: 99px; padding: 4px 12px; font-variant-numeric: tabular-nums; }
  .good { background: #f0fdf4; border-color: #bbf7d0; }
  .good h2 { color: #047857; }
  footer { font-size: 12px; color: #8a8ea0; text-align: center; margin-top: 18px; }
  @media (max-width: 620px) { .grid { grid-template-columns: repeat(2, 1fr); } .bar { grid-template-columns: 100px 1fr 90px; } header h1 { font-size: 22px; } .tip { grid-template-columns: 1fr; } .potential { text-align: left; } }
  @media print { body { background: #fff; } .page { padding: 0; max-width: none; } section, .kpi { border-color: #d9dbe6; } }
</style></head>
<body><div class="page">
<header>
  <div class="brand">Fino · Informe de ${esc(monthName)}</div>
  <h1>${esc(c.titulo)}</h1>
  <p>${esc(c.resumen)}</p>
  <div class="score">
    <svg width="64" height="64" viewBox="0 0 36 36" aria-hidden="true">
      <circle cx="18" cy="18" r="15.9" fill="none" stroke="rgba(255,255,255,.25)" stroke-width="3.5"/>
      <circle cx="18" cy="18" r="15.9" fill="none" stroke="${scoreColor}" stroke-width="3.5"
        stroke-dasharray="${c.puntaje} 100" stroke-linecap="round" transform="rotate(-90 18 18)"/>
    </svg>
    <div><b>${c.puntaje}</b>/100 · salud financiera<br><small>${esc(c.puntaje_explicacion)}</small></div>
  </div>
</header>

${c.consejos.length ? `<div class="advice">
<div class="advice-head">
  <div><h2>Tus consejos personalizados</h2><p>Hechos con tus cifras de ${esc(monthName)}, del más al menos importante.</p></div>
  ${totalSavings > 0 ? `<div class="potential">Podrías liberar hasta<b>${cop(totalSavings)}</b>al mes</div>` : ""}
</div>
${c.consejos.map((t, i) => `<article class="tip p-${t.prioridad}">
  <div class="num">${i + 1}</div>
  <div>
    <div class="labels"><span class="tag theme">${esc(TEMAS[t.tema])}</span><span class="tag ${t.prioridad}">Prioridad ${esc(t.prioridad)}</span></div>
    <h3>${esc(t.titulo)}</h3>
    ${t.por_que ? `<div class="why"><span>Por qué te lo digo</span>${esc(t.por_que)}</div>` : ""}
    ${t.pasos.length ? `<ul class="steps">${t.pasos.map((p) => `<li>${esc(p)}</li>`).join("")}</ul>` : ""}
    ${t.ahorro_mensual ? `<span class="save">Hasta ${cop(t.ahorro_mensual)} al mes</span>` : ""}
  </div>
</article>`).join("\n")}
</div>` : ""}

${c.meta_del_mes ? `<section class="goal"><h2>Tu meta del próximo mes</h2><p>${esc(c.meta_del_mes)}</p></section>` : ""}

<div class="grid">
  <div class="kpi"><span>Ingresos</span><b>${cop(stats.income)}</b></div>
  <div class="kpi"><span>Gastos</span><b>${cop(stats.expense)}</b></div>
  <div class="kpi"><span>Ahorro</span><b style="color:${savings < 0 ? "#e11d48" : "#059669"}">${cop(stats.savings)}</b></div>
  <div class="kpi"><span>Tasa de ahorro</span><b>${pct(stats.savingsRate)}</b></div>
</div>

${c.lo_que_haces_bien.length ? `<section class="good"><h2>Lo que estás haciendo bien</h2>
<ul>${c.lo_que_haces_bien.map((p) => `<li>${esc(p)}</li>`).join("")}</ul></section>` : ""}

${c.secciones.map((s) => `<section><h2>${esc(s.titulo)}</h2>
  ${s.parrafos.map((p) => `<p>${esc(p)}</p>`).join("")}
  ${s.puntos.length ? `<ul>${s.puntos.map((p) => `<li>${esc(p)}</li>`).join("")}</ul>` : ""}
</section>`).join("\n")}

${categories.length ? `<section><h2>En qué se fue tu dinero</h2>
${categories.map((x) => `<div class="bar"><span>${esc(x.name)} · ${pct(x.share)}</span>
  <div class="track"><div class="fill" style="width:${Math.round((Number(x.total) || 0) / topCategory * 100)}%"></div></div>
  <span class="val">${cop(x.total)}</span></div>`).join("")}
</section>` : ""}

${trend.length ? `<section><h2>Tus últimos meses</h2>
<div class="trend">${trend.map((t) => `<div class="m"><div class="pair">
  <i style="height:${Math.round((Number(t.income) || 0) / topTrend * 100)}%;background:#059669"></i>
  <i style="height:${Math.round((Number(t.expense) || 0) / topTrend * 100)}%;background:#e11d48"></i>
</div>${esc(t.label)}</div>`).join("")}</div>
<div class="legend"><i style="background:#059669"></i>Ingresos <i style="background:#e11d48"></i>Gastos</div>
</section>` : ""}

<footer>Generado por Fino con IA (${esc(model)}) a partir del resumen de tus estadísticas.
Es orientativo y no reemplaza la asesoría de un profesional.</footer>
</div></body></html>`;
}
