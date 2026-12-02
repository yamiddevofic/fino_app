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

/// Iconos de linea (24x24, trazo del color del texto), los mismos que usa
/// la app para cada tema.
const ICONS: Record<string, string> = {
  gastos: '<path d="M7 17 17 7M9 7h8v8"/>',
  ingresos: '<path d="M17 7 7 17m8 0H7V9"/>',
  deudas: '<path d="m3 10 9-6 9 6M5 10v8m4.7-8v8m4.6-8v8M19 10v8M3 20h18"/>',
  ahorro: '<circle cx="12" cy="12" r="9"/><path d="M12 16V8m-4 4 4-4 4 4"/>',
  habitos: '<path d="m17 2 4 4-4 4M3 11V9a3 3 0 0 1 3-3h15M7 22l-4-4 4-4m14-1v2a3 3 0 0 1-3 3H3"/>',
  tasa: '<path d="M19 5 5 19"/><circle cx="7" cy="7" r="2.5"/><circle cx="17" cy="17" r="2.5"/>',
  meta: '<path d="M5 21V4m0 0h11l-2 4 2 4H5"/>',
  bien: '<circle cx="12" cy="12" r="9"/><path d="m8 12.5 3 3 5-6"/>',
  nota: '<path d="M6 3h9l4 4v14H6zM14 3v5h5M9 13h7m-7 4h5"/>',
};

function icon(name: string, color: string): string {
  return `<span class="ic" style="--c:${color}"><svg viewBox="0 0 24 24" aria-hidden="true">${
    ICONS[name] ?? ICONS.nota
  }</svg></span>`;
}

/// Colores de la app (AppTokens y los acentos de cada seccion).
const C = {
  brand: "var(--brand)",
  income: "var(--income)",
  expense: "var(--expense)",
  debt: "var(--debt)",
  amber: "var(--amber)",
};
const TEMA_COLOR: Record<string, string> = {
  gastos: C.expense,
  ahorro: C.income,
  deudas: C.debt,
  habitos: C.brand,
  ingresos: C.income,
};
const PRIORIDAD: Record<string, [string, string]> = {
  alta: ["Prioridad alta", C.expense],
  media: ["Prioridad media", C.amber],
  baja: ["Prioridad baja", C.income],
};

/// Documento HTML autocontenido (sin scripts ni recursos externos), pensado
/// para verse en la app e imprimirse en A4. Reproduce las piezas de la app:
/// la tarjeta con onda del balance, el anillo de progreso, las etiquetas de
/// seccion, las filas con icono y las barras de los topes.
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
  const scoreColor = c.puntaje >= 70 ? C.income : c.puntaje >= 40 ? C.amber : C.expense;
  const scoreWord = c.puntaje >= 70 ? "Saludable" : c.puntaje >= 40 ? "En camino" : "En riesgo";
  const savings = Number(stats.savings);
  const rate = Number(stats.savingsRate);
  const totalSavings = c.consejos.reduce((sum, t) => sum + (t.ahorro_mensual ?? 0), 0);
  const ring = 2 * Math.PI * 42;

  const numbers = [
    ["ingresos", C.income, "Ingresos", cop(stats.income), ""],
    ["gastos", C.expense, "Gastos", cop(stats.expense), ""],
    ["ahorro", savings < 0 ? C.expense : C.income, "Ahorro", cop(stats.savings),
      savings < 0 ? "neg" : "pos"],
    ["tasa", C.brand, "Tasa de ahorro", pct(stats.savingsRate), ""],
  ];

  return `<!doctype html>
<html lang="es"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>Fino · Informe de ${esc(monthName)}</title>
<style>
  :root {
    --bg: #f5f6f8; --surface: #fff; --muted-bg: #eef0f3; --border: #e3e6eb;
    --text: #0e1116; --muted: #5b6472;
    --brand: #4f46e5; --violet: #7c3aed; --income: #059669; --expense: #e11d48;
    --debt: #7c3aed; --amber: #d97706;
  }
  @media screen and (prefers-color-scheme: dark) {
    :root {
      --bg: #0a0c10; --surface: #12151b; --muted-bg: #1a1e26; --border: #232833;
      --text: #e8ebf0; --muted: #8b93a1;
      --brand: #818cf8; --violet: #a78bfa; --income: #34d399; --expense: #fb7185;
      --debt: #a78bfa; --amber: #fbbf24;
    }
  }
  @page { size: A4; margin: 12mm; }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--bg); color: var(--text);
    font: 15px/1.6 Poppins, -apple-system, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
    -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  .page { max-width: 880px; margin: 0 auto; padding: 20px 16px 40px; }
  p { margin: 0; }
  .card { background: var(--surface); border: 1px solid var(--border); border-radius: 22px;
    padding: 20px; break-inside: avoid; }
  .flush { padding: 6px 0; }
  .label { display: flex; align-items: center; justify-content: space-between; gap: 12px;
    margin: 30px 4px 12px; }
  .label h2 { margin: 0; font-size: 12px; font-weight: 600; letter-spacing: .09em;
    text-transform: uppercase; color: var(--muted); }
  .muted { color: var(--muted); }
  .num { font-variant-numeric: tabular-nums; }

  /* Icono en un cuadrado redondeado con el acento suave (AccentIcon). */
  .ic { --c: var(--brand); flex: none; width: 40px; height: 40px; border-radius: 13px;
    display: inline-grid; place-items: center; color: var(--c);
    background: color-mix(in srgb, var(--c) 13%, transparent); }
  .ic svg { width: 20px; height: 20px; fill: none; stroke: currentColor; stroke-width: 2;
    stroke-linecap: round; stroke-linejoin: round; }
  .chip { --c: var(--brand); display: inline-block; padding: 3px 11px; border-radius: 99px;
    font-size: 12px; font-weight: 600; white-space: nowrap; color: var(--c);
    background: color-mix(in srgb, var(--c) 13%, transparent); }

  /* Portada: tarjeta con onda y anillo de puntaje (WaveCard + ProgressRing). */
  .hero { position: relative; overflow: hidden; padding: 26px 24px 30px; }
  .hero::before { content: ""; position: absolute; inset: 0; pointer-events: none;
    background: radial-gradient(120% 90% at 100% 0%, color-mix(in srgb, var(--brand) 16%, transparent), transparent 60%); }
  .hero .wave { position: absolute; left: 0; right: 0; bottom: 0; width: 100%; height: 70px; }
  .hero > *:not(.wave) { position: relative; }
  .eyebrow { display: flex; align-items: center; gap: 10px; font-size: 13px; color: var(--muted); }
  .logo { width: 28px; height: 28px; border-radius: 9px; display: grid; place-items: center;
    color: #fff; font-weight: 700; font-size: 15px;
    background: linear-gradient(135deg, var(--brand), var(--violet)); }
  .hero-row { display: flex; gap: 24px; align-items: center; margin-top: 16px; }
  .hero h1 { margin: 0 0 8px; font-size: 26px; line-height: 1.25; letter-spacing: -.01em; }
  .hero .summary { color: var(--muted); }
  .ring { flex: none; position: relative; width: 124px; height: 124px; }
  .ring svg { width: 100%; height: 100%; transform: rotate(-90deg); }
  .ring .in { position: absolute; inset: 0; display: grid; place-content: center; text-align: center; }
  .ring b { font-size: 34px; line-height: 1; }
  .ring small { font-size: 12px; color: var(--muted); }
  .score-note { display: flex; gap: 10px; align-items: baseline; margin-top: 16px; font-size: 14px; }

  /* Filas con icono (desglose de Inicio). */
  .row { position: relative; display: flex; align-items: center; gap: 14px; padding: 12px 18px; }
  .row + .row::before { content: ""; position: absolute; top: 0; left: 72px; right: 0;
    border-top: 1px solid var(--border); }
  .row .grow { flex: 1; min-width: 0; }
  .row b { font-size: 17px; font-weight: 600; }
  .row .pos { color: var(--income); } .row .neg { color: var(--expense); }
  .rate { margin: 4px 18px 14px 72px; }

  /* Barras redondeadas (topes de gasto). */
  .bar { height: 8px; border-radius: 8px; background: var(--muted-bg); overflow: hidden; margin-top: 8px; }
  .bar i { display: block; height: 100%; border-radius: 8px; background: var(--c, var(--expense)); }

  /* Consejos. */
  .potential { --c: var(--income); }
  .tips { display: grid; gap: 14px; }
  .tip-head { display: flex; gap: 14px; align-items: flex-start; }
  .tip-head .grow { flex: 1; min-width: 0; }
  .tip h3 { margin: 2px 0 6px; font-size: 17px; line-height: 1.35; }
  .tip .chips { display: flex; flex-wrap: wrap; gap: 6px; }
  .why { margin: 14px 0 0; padding: 12px 14px; border-radius: 14px; background: var(--muted-bg);
    font-size: 14px; }
  .why span { display: block; font-size: 11px; font-weight: 600; letter-spacing: .08em;
    text-transform: uppercase; color: var(--muted); margin-bottom: 2px; }
  .steps { list-style: none; margin: 14px 0 0; padding: 0; counter-reset: s; }
  .steps li { position: relative; padding-left: 34px; margin: 10px 0; font-size: 14.5px; }
  .steps li::before { counter-increment: s; content: counter(s); position: absolute; left: 0; top: 0;
    width: 22px; height: 22px; border-radius: 8px; display: grid; place-items: center;
    font-size: 12px; font-weight: 600; color: var(--brand);
    background: color-mix(in srgb, var(--brand) 13%, transparent); }
  .tip .save { --c: var(--income); margin-top: 14px; }

  .goal { display: flex; gap: 14px; align-items: flex-start;
    background: color-mix(in srgb, var(--brand) 9%, var(--surface));
    border-color: color-mix(in srgb, var(--brand) 25%, var(--border)); }
  .goal h3, .text h3 { margin: 0 0 4px; font-size: 16px; }
  .checks { list-style: none; margin: 0; padding: 0; }
  .checks li { display: flex; gap: 12px; align-items: flex-start; padding: 8px 0; }
  .checks li + li { border-top: 1px solid var(--border); }
  .checks .ic { width: 28px; height: 28px; border-radius: 9px; }
  .checks .ic svg { width: 16px; height: 16px; }
  .text p + p { margin-top: 8px; }
  .text ul { margin: 10px 0 0; padding-left: 20px; }
  .text li { margin: 4px 0; }
  .stack { display: grid; gap: 14px; }

  .cat { padding: 10px 0; }
  .cat + .cat { border-top: 1px solid var(--border); }
  .cat-top { display: flex; justify-content: space-between; gap: 12px; font-size: 14.5px; }

  .trend { display: flex; align-items: flex-end; gap: 10px; height: 150px; padding: 6px 4px 0;
    background: linear-gradient(var(--border) 1px, transparent 1px) 0 6px / 100% 50%; }
  .trend .m { flex: 1; display: flex; flex-direction: column; align-items: center; gap: 8px;
    font-size: 12px; color: var(--muted); }
  .trend .pair { display: flex; gap: 5px; align-items: flex-end; height: 118px; }
  .trend .pair i { width: 10px; border-radius: 10px; display: block; min-height: 3px; }
  .legend { display: flex; gap: 14px; font-size: 12px; color: var(--muted); }
  .legend i { display: inline-block; width: 8px; height: 8px; border-radius: 50%; margin-right: 6px; }

  .cols { display: grid; gap: 0 20px; }
  @media (min-width: 760px) { .cols { grid-template-columns: 1fr 1fr; } }
  footer { display: flex; gap: 10px; align-items: flex-start; font-size: 12px; color: var(--muted);
    margin: 28px 4px 0; }
  @media (max-width: 560px) {
    .hero-row { flex-direction: column-reverse; align-items: flex-start; gap: 16px; }
    .ring { width: 104px; height: 104px; } .ring b { font-size: 28px; }
    .hero h1 { font-size: 22px; }
  }
  @media print { body { background: #fff; } .page { padding: 0; max-width: none; }
    .label { margin-top: 20px; } }
</style></head>
<body><div class="page">

<header class="card hero">
  <div class="eyebrow"><span class="logo">F</span>Fino · Informe de ${esc(monthName)}</div>
  <div class="hero-row">
    <div>
      <h1>${esc(c.titulo)}</h1>
      <p class="summary">${esc(c.resumen)}</p>
    </div>
    <div class="ring" role="img" aria-label="Salud financiera: ${c.puntaje} de 100">
      <svg viewBox="0 0 100 100">
        <circle cx="50" cy="50" r="42" fill="none" stroke="var(--muted-bg)" stroke-width="9"/>
        <circle cx="50" cy="50" r="42" fill="none" stroke="${scoreColor}" stroke-width="9"
          stroke-linecap="round" stroke-dasharray="${(ring * c.puntaje / 100).toFixed(1)} ${ring.toFixed(1)}"/>
      </svg>
      <div class="in"><b class="num">${c.puntaje}</b><small>de 100</small></div>
    </div>
  </div>
  ${c.puntaje_explicacion ? `<p class="score-note"><span class="chip" style="--c:${scoreColor}">${scoreWord}</span><span class="muted">${esc(c.puntaje_explicacion)}</span></p>` : ""}
  <svg class="wave" viewBox="0 0 400 70" preserveAspectRatio="none" aria-hidden="true">
    <path d="M0 42 C 70 18 130 62 200 40 S 330 14 400 34 V70 H0Z" fill="var(--brand)" opacity=".07"/>
    <path d="M0 54 C 80 36 150 70 230 52 S 350 38 400 50 V70 H0Z" fill="var(--violet)" opacity=".07"/>
  </svg>
</header>

${c.consejos.length ? `<div class="label"><h2>Tus consejos personalizados</h2>${
    totalSavings > 0 ? `<span class="chip potential num">Hasta ${cop(totalSavings)} al mes</span>` : ""
  }</div>
<div class="tips">
${c.consejos.map((t) => {
    const [prio, prioColor] = PRIORIDAD[t.prioridad] ?? PRIORIDAD.media;
    return `<article class="card tip">
  <div class="tip-head">
    ${icon(t.tema, TEMA_COLOR[t.tema] ?? C.brand)}
    <div class="grow">
      <h3>${esc(t.titulo)}</h3>
      <div class="chips"><span class="chip" style="--c:${prioColor}">${prio}</span><span class="chip" style="--c:var(--muted)">${esc(TEMAS[t.tema])}</span></div>
    </div>
  </div>
  ${t.por_que ? `<p class="why"><span>Por qué te lo digo</span>${esc(t.por_que)}</p>` : ""}
  ${t.pasos.length ? `<ol class="steps">${t.pasos.map((p) => `<li>${esc(p)}</li>`).join("")}</ol>` : ""}
  ${t.ahorro_mensual ? `<span class="chip save num">Hasta ${cop(t.ahorro_mensual)} al mes</span>` : ""}
</article>`;
  }).join("\n")}
</div>` : ""}

${c.meta_del_mes ? `<div class="label"><h2>Tu meta del próximo mes</h2></div>
<section class="card goal">${icon("meta", C.brand)}<p>${esc(c.meta_del_mes)}</p></section>` : ""}

<div class="cols">
  <div>
    <div class="label"><h2>Tus números</h2><span class="muted" style="font-size:12px">${esc(monthName)}</span></div>
    <section class="card flush">
      ${numbers.map(([ic, color, name, value, cls]) => `<div class="row">${icon(ic, color)}<span class="grow">${name}</span><b class="num ${cls}">${value}</b></div>`).join("")}
      ${Number.isFinite(rate) ? `<div class="rate"><div class="bar" style="--c:${rate < 0 ? C.expense : C.brand}"><i style="width:${Math.round(Math.min(1, Math.max(0, rate)) * 100)}%"></i></div></div>` : ""}
    </section>
  </div>
  ${c.lo_que_haces_bien.length ? `<div>
    <div class="label"><h2>Lo que estás haciendo bien</h2></div>
    <section class="card"><ul class="checks">${c.lo_que_haces_bien.map((p) => `<li>${icon("bien", C.income)}<span>${esc(p)}</span></li>`).join("")}</ul></section>
  </div>` : ""}
</div>

${c.secciones.length ? `<div class="label"><h2>Diagnóstico</h2></div>
<div class="stack">${c.secciones.map((s) => `<section class="card text"><h3>${esc(s.titulo)}</h3>
  ${s.parrafos.map((p) => `<p>${esc(p)}</p>`).join("")}
  ${s.puntos.length ? `<ul>${s.puntos.map((p) => `<li>${esc(p)}</li>`).join("")}</ul>` : ""}
</section>`).join("\n")}</div>` : ""}

<div class="cols">
${categories.length ? `<div>
  <div class="label"><h2>En qué se fue tu dinero</h2></div>
  <section class="card">${categories.map((x) => `<div class="cat">
    <div class="cat-top"><span>${esc(x.name)} <span class="muted">· ${pct(x.share)}</span></span><b class="num">${cop(x.total)}</b></div>
    <div class="bar"><i style="width:${Math.max(2, Math.round((Number(x.total) || 0) / topCategory * 100))}%"></i></div>
  </div>`).join("")}</section>
</div>` : ""}
${trend.length ? `<div>
  <div class="label"><h2>Tus últimos meses</h2><span class="legend"><span><i style="background:var(--income)"></i>Ingresos</span><span><i style="background:var(--expense)"></i>Gastos</span></span></div>
  <section class="card"><div class="trend">${trend.map((t) => `<div class="m"><div class="pair">
    <i style="height:${Math.round((Number(t.income) || 0) / topTrend * 100)}%;background:var(--income)"></i>
    <i style="height:${Math.round((Number(t.expense) || 0) / topTrend * 100)}%;background:var(--expense)"></i>
  </div>${esc(t.label)}</div>`).join("")}</div></section>
</div>` : ""}
</div>

<footer>${icon("nota", "var(--muted)")}<span>Generado por Fino con IA (${esc(model)}) a partir del resumen de tus estadísticas.
Es orientativo y no reemplaza la asesoría de un profesional.</span></footer>
</div></body></html>`;
}
