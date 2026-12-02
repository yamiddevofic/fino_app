import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// Informe HTML embebido en la página con un iframe. Al exportar se abre el
/// diálogo de impresión del navegador, que permite «Guardar como PDF».
class ReportView extends StatefulWidget {
  const ReportView({super.key, required this.html, required this.fileName});

  final String html;
  final String fileName;

  static const hasOwnExport = false;

  static web.HTMLIFrameElement? _current;

  static Future<void> exportPdf(String html, String fileName) async {
    final frame = _current;
    if (frame == null) return;
    // El nombre sugerido del PDF sale del título del documento.
    frame.contentWindow?.document.title = fileName;
    frame.contentWindow?.print();
  }

  @override
  State<ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends State<ReportView> {
  late final String _viewType = 'fino-report-${identityHashCode(this)}';

  @override
  void initState() {
    super.initState();
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int _) {
      final frame = web.HTMLIFrameElement()
        ..srcdoc = widget.html.toJS
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%';
      ReportView._current = frame;
      return frame;
    });
  }

  @override
  void dispose() {
    ReportView._current = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView(viewType: _viewType);
}
