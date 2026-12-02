// El informe se muestra distinto según la plataforma: en el navegador como
// HTML embebido; en el celular como PDF, que se puede guardar o compartir.
export 'report_view_io.dart'
    if (dart.library.js_interop) 'report_view_web.dart';
