# FINO - Tu Asistente de Finanzas Personales

**FINO** es una aplicación multiplataforma desarrollada con Flutter para registrar tus ingresos, gastos, deudas y compras, y ver en todo momento cuánto dinero te queda. Guarda primero en el dispositivo con [Hive](https://pub.dev/packages/hive), así que funciona sin internet, y sincroniza con [Supabase](https://supabase.com) para tener los mismos datos en el celular y en el navegador.

## Características Principales

- **Resumen**: Balance general (`ingresos − gastos`) con un anillo que indica qué parte de los ingresos ya se gastó, balance proyectado tras pagar lo pendiente, desglose por sección, gráfica de los últimos 6 meses y movimientos recientes.
- **Ingresos, gastos, deudas y compras**: Cada registro tiene monto, descripción, categoría, fecha y una nota opcional. Toca un registro para editarlo; deslízalo hacia cualquier lado para borrarlo, como en Gmail (con opción de deshacer).
- **Deudas y compras pendientes**: No afectan el balance mientras estén pendientes. Al tocar su icono para marcarlas como pagadas o compradas se registra el gasto automáticamente (categoría «Deudas» o «Compras»); si se desmarcan, ese gasto se elimina. Es la misma lógica de apps como Money Lover o Wallet.
- **Compras sin precio**: Se pueden registrar con «precio por definir»; al marcarlas como compradas la app pide el precio.
- **Categorías propias**: Crea categorías desde el formulario con «+ Nueva». «Organizar» abre las categorías de la sección con cuántos registros usa cada una: puedes renombrarlas, fusionarlas o eliminarlas, y sus registros se mueven con ellas. Los nombres se comparan sin tildes ni mayúsculas para no crear duplicados.
- **Organizar automáticamente**: Un modelo de decisión rápido («Sistema 1») propone juntar categorías redundantes, poner categoría a los registros que no tienen, sacar de Suscripciones los pagos por uso (créditos, tokens, recargas) a una categoría propia como «Consumo IA» para ponerles un tope, y quitar las que nadie usa; tú revisas y aplicas. Funciona en el dispositivo, sin internet ni IA generativa: combina nombres parecidos, un léxico de conceptos y un clasificador Naive Bayes entrenado con tus propios registros, y se abstiene cuando no está seguro. Al escribir la descripción de un registro también sugiere su categoría.
- **Cuenta y sincronización**: Inicia sesión una vez por dispositivo con correo y contraseña; la app sube tus cambios a Supabase y baja los de tus otros dispositivos. Sin conexión sigue funcionando y sincroniza al volver la red. El icono de nube de la barra superior muestra el estado y permite sincronizar o cerrar sesión. También se puede usar sin cuenta.
- **PIN**: Tras iniciar sesión la app pide un PIN de 4 dígitos para abrirse, también al volver después de más de un minuto en segundo plano. Si lo olvidas, «¿Olvidaste tu PIN?» pide la contraseña de la cuenta para crear uno nuevo.
- **Estadísticas**: El icono de gráfica de la barra superior abre un análisis del mes, 3 meses, 6 meses o el año: ingresos, gastos, tasa de ahorro y cambio frente al período anterior; alertas para decidir (si gastas más de lo que ganas, la proyección del mes, categorías que se dispararon, gastos hormiga, ingresos concentrados); en qué se va el dinero, gastos que se repiten cada mes, gasto por día de la semana, tendencia de 6 meses y cuántos meses cubre tu saldo. Todo se calcula en el dispositivo.
- **Informe mensual con IA**: Desde Estadísticas, con cuenta, se genera un informe del mes, o de varios meses, con [OpenRouter](https://openrouter.ai): consejos personalizados con sus cifras (por qué, pasos concretos y ahorro estimado al mes), puntaje de salud financiera y diagnóstico. Se elige el mes o un rango de hasta 12 meses; uno por período, que se puede regenerar hasta completar 3 (lo controla el servidor) y a la IA se envía el resumen de estadísticas, no los registros. Se ve como HTML embebido y se exporta a PDF.
- **Fip, asistente con IA**: Un robot abajo a la derecha abre un chat para preguntar por tus finanzas o pedir consejo. Fip ve el resumen de estadísticas del mes, los últimos 3 y los últimos 12 meses, no los registros; la conversación no se guarda. Necesita cuenta y tiene un cupo de 30 mensajes al día.
- **Planificación**: Pestaña propia del menú («Plan» en la barra inferior). Resume lo que cuestan las suscripciones al mes y lo gastado en los topes, un calendario de cobros (cada día con cobros se marca: de color si viene, rojo si venció, gris si ya se pagó; se pasa de mes y al tocar un día se ven sus cobros) y el avance de cada tope, y abre Suscripciones y Topes de gasto. En pantallas anchas usa dos columnas.
- **Suscripciones**: Desde la pestaña Planificación. Arriba tiene el mismo calendario de cobros. Se detectan solas en los gastos: un mismo nombre que se cobra cada mes, trimestre o año con un monto parecido y que sigue vigente (una mensual pide tres cobros, o dos con el mismo monto). Basta un cobro si el gasto está en una categoría de suscripciones o es un servicio conocido (Netflix, Spotify, Claude...), salvo los pagos por uso (créditos, tokens, recargas); el ciclo sale de las fechas, del nombre ("x3 meses", "anual") o es mensual. Cada una se puede revisar y guardar, editar o quitar (no se vuelve a sugerir); también se pueden agregar a mano. Muestra el costo mensual y anual y los cobros de los próximos 7 días. Al registrar el pago se crea el gasto y la suscripción pasa al cobro siguiente; registrar el gasto a mano también la pone al día. Mientras tanto no afecta el balance. La detección está en `lib/provider/subscription_detector.dart`.
- **Topes de gasto**: Un límite mensual por categoría de gastos, con su barra de avance. Avisa al registrar un gasto que deja la categoría por encima del 80 % del tope o lo supera.
- **Exportar e importar datos**: Desde el menú de la barra superior (⋮) guarda un respaldo en un archivo JSON con todos los registros (ingresos, gastos, deudas y compras) y tus categorías propias. Al importar se muestra el contenido del respaldo y se elige entre **Combinar** (agrega lo que falta y omite los registros y categorías que ya existen, así que importar dos veces el mismo archivo no duplica nada) o **Reemplazar** (borra los datos actuales). En ambos casos las deudas y compras pagadas siguen enlazadas con su gasto.
- **Buscador**: La lupa de la barra superior busca en las cuatro secciones con frases como «netflix», «comida este mes», «gastos de octubre de más de 50 mil», «entre 10k y 50k», «deudas pendientes» o «compras sin precio». Entiende secciones, meses y fechas relativas, montos y estados, y busca el resto en el nombre, la categoría y la nota, sin importar tildes y con tolerancia a errores de escritura. Muestra los filtros que entendió, cuánto suman los resultados por sección, y cada resultado se abre para editarlo. Funciona en el dispositivo, sin IA ni internet (`lib/provider/record_search.dart`).
- **Filtro por mes**: Cada sección muestra el total del mes elegido.
- **Montos en pesos colombianos**: Acepta `1.500.000`, `1500,50` o `$ 20.000`.
- **Modo oscuro por defecto**: La app empieza en modo oscuro; puedes cambiar a claro desde la barra superior y la elección se recuerda.
- **Diseño para móvil y escritorio**: En el celular, navegación inferior; en ventanas de 840 px o más (por ejemplo, la versión web en un computador), menú lateral y pantallas a dos columnas: el resumen reparte balance y desglose junto a la gráfica y más movimientos recientes, y cada sección muestra el total, el filtro por mes y el reparto por categoría al lado de la lista. Fondo animado sutil e ilustraciones SVG; las animaciones se desactivan si el sistema pide reducir el movimiento.

## Hoja de Ruta

Ideas que aún **no** están implementadas:

- Registrar abonos parciales a una deuda.
- Elegir un icono para las categorías propias.
- Exportar a CSV para abrir los datos en una hoja de cálculo.

## Capturas de Pantalla

*Próximamente.*

## Instalación

Necesitas Flutter 3.35 o superior (el CI usa 3.47.6), Java 17 y un dispositivo, emulador o navegador. Comprueba el entorno con `flutter doctor`.

```bash
git clone https://github.com/yamiddevofic/fino_app.git
cd fino_app
flutter pub get
flutter run
```

Para elegir un dispositivo concreto usa `flutter devices` y `flutter run -d <device-id>`. Para generar la APK: `flutter build apk --release` (queda en `build/app/outputs/flutter-apk/`).

El icono (una F con los colores de ingresos, deudas y compras y una alcancía) se genera desde `assets/branding/` con `dart run flutter_launcher_icons`; el logo de la barra superior es la misma marca en `assets/svg/logo.svg`.

## Desarrollo

```bash
dart format lib test   # formato
flutter analyze        # análisis estático
flutter test           # pruebas
```

GitHub Actions ejecuta estos tres pasos en cada push, compila la versión web y genera una APK que se descarga desde la pestaña **Actions** (artefacto `fino-apk`).

Consulta `AGENTS.md` para conocer las convenciones de trabajo del repositorio.

### Estructura

```text
lib/
  main.dart            # Hive, providers, tema y navegación
  models/              # FinanceRecord y su adaptador, un modelo por sección,
                       # RecordKind (textos, colores, categorías) y ajustes
  provider/            # RecordProvider<T>, genérico sobre una caja de Hive
  screen/              # Inicio y la pantalla común de las cuatro secciones
  theme/, widgets/     # Sistema de diseño, gráficas y componentes animados
  utils/               # Formato y lectura de montos en COP
test/                  # Pruebas de providers, montos, datos antiguos e interfaz
assets/                # Ilustraciones SVG, tipografía Poppins y fuente
                       # del icono (assets/branding, no se empaqueta)
```

### Persistencia

| Caja | Modelo | typeId |
| --- | --- | --- |
| `expensesBox` | `Expense` | 0 |
| `incomesBox` | `Income` | 1 |
| `buysBox` | `Buy` | 2 |
| `debtBox` | `Debt` | 3 |
| `settingsBox` | `Settings` | 5 |
| `categoriesBox` | Lista de textos por sección | — |
| `syncOutbox` | Cambios pendientes de subir | — |
| `syncState` | Cuenta y cursores de la sincronización | — |
| `securityBox` | Hash del PIN | — |

### Versión web

La carpeta `deploy/` publica Fino en https://fino.yamid.dev con nginx y Cloudflare Tunnel; los pasos están en `deploy/README.md`.

### Supabase

El informe con IA lo genera la función `supabase/functions/monthly-report`, que guarda cada informe en la tabla `ai_reports`. Necesita el secreto `OPENROUTER_API_KEY` (y, opcional, `OPENROUTER_MODEL`; por defecto `google/gemini-2.5-flash`) en Supabase → Edge Functions → Secrets.

El chat de Fip usa la función `supabase/functions/fip-chat`, con los mismos secretos, y cuenta los mensajes del día en la tabla `ai_chat_usage`.

El proyecto y la clave publicable están en `lib/config.dart`; la clave puede ir en la app porque las políticas de seguridad por filas (RLS) limitan cada cuenta a sus datos. El esquema está en `supabase/migrations/`: tablas `records`, `categories` y `user_items` (suscripciones y topes, como JSON), con `updated_at` fijado por el servidor como cursor de sincronización y `deleted_at` para propagar los borrados. La lógica está en `lib/provider/sync_service.dart` y `lib/provider/sync_outbox.dart`.

Los adaptadores de los registros están escritos a mano en `lib/models/finance_record.dart`; la tabla de campos está documentada ahí. Al agregar un campo, usa un número nuevo y nunca reutilices uno existente: los datos guardados por versiones anteriores deben poder leerse (hay pruebas en `test/legacy_data_test.dart`).

## Limitaciones Conocidas

- Si el mismo registro se edita en dos dispositivos sin conexión, al sincronizar gana el último que se sube.
- Importar el mismo respaldo en dos dispositivos distintos duplica los registros en la cuenta: impórtalo solo en uno y deja que se sincronice.
- No hay notificaciones ni recordatorios.

## Contribuciones

1. Haz fork del repositorio.
2. Crea una rama con una descripción clara del cambio.
3. Implementa el cambio respetando la arquitectura existente.
4. Ejecuta `dart format`, `flutter analyze` y `flutter test`.
5. Abre un Pull Request con el contexto, las comprobaciones ejecutadas y las limitaciones relevantes.

## Licencia

La licencia del proyecto aún no está formalizada en un archivo del repositorio.

## Contacto

- Correo Electrónico: contacto@yamid.dev
- GitHub: https://github.com/yamiddevofic/fino_app
- LinkedIn: [Yamid Horacio Rodríguez](https://www.linkedin.com/in/yamid-rodriguez)
