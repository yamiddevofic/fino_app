import 'package:fino_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

// convertHtml está marcado como obsoleto porque no funciona en todas las
// plataformas, pero en Android e iOS (donde se usa este archivo) convierte el
// HTML con el WebView del sistema. Así el informe tiene un solo diseño, el
// de la plantilla HTML del servidor.
// ignore_for_file: deprecated_member_use

/// Informe convertido a PDF, con botones para imprimir, guardar o
/// compartir.
class ReportView extends StatelessWidget {
  const ReportView({super.key, required this.html, required this.fileName});

  final String html;

  /// Nombre del PDF exportado.
  final String fileName;

  /// En el celular el visor ya trae sus propios botones de exportar.
  static const hasOwnExport = true;

  static Future<void> exportPdf(String html, String fileName) =>
      Printing.layoutPdf(name: fileName, onLayout: _toPdf(html));

  // El plugin de Android convierte mal el margen izquierdo (lo multiplica
  // por 1000 en vez de por 1000/72). Con los 2 cm del A4 que usa la vista
  // previa el margen queda mas ancho que la pagina y la conversion nunca
  // termina. Los margenes ya los pone la plantilla HTML, asi que se piden en
  // cero; el limite de tiempo evita un indicador de carga eterno.
  static LayoutCallback _toPdf(String html) =>
      (format) => Printing.convertHtml(
        format: format.copyWith(
          marginLeft: 0,
          marginTop: 0,
          marginRight: 0,
          marginBottom: 0,
        ),
        html: html,
      ).timeout(const Duration(seconds: 40));

  @override
  Widget build(BuildContext context) {
    return PdfPreview(
      build: _toPdf(html),
      pdfFileName: '$fileName.pdf',
      canChangePageFormat: false,
      canChangeOrientation: false,
      canDebug: false,
      onError: (context, error) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Este dispositivo no puede mostrar el informe. Ábrelo desde el '
            'celular o el navegador.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTokens.of(context).textMuted),
          ),
        ),
      ),
    );
  }
}
