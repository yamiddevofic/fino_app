import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:flutter/material.dart';

/// Campo grande para escribir un monto en pesos, con el color de [accent].
/// Valida que sea un número mayor que cero.
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.controller,
    required this.accent,
    this.autofocus = false,
    this.label,
  });

  final TextEditingController controller;
  final Color accent;
  final bool autofocus;
  final String? label;

  /// Texto inicial del campo para [amount]: "20.000" sin el signo.
  static String initialText(double? amount) =>
      amount == null ? '' : formatCop(amount).replaceAll(r'$', '').trim();

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return TextFormField(
      controller: controller,
      autofocus: autofocus,
      cursorColor: accent,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      style: textTheme.headlineMedium?.copyWith(
        color: accent,
        fontFeatures: tabularFigures,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: '0',
        prefixText: r'$ ',
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
        prefixStyle: textTheme.headlineMedium?.copyWith(
          color: tokens.textMuted,
        ),
      ),
      validator: (value) {
        final amount = parseAmount(value ?? '');
        if (amount == null || amount <= 0) {
          return 'Ingresa un monto mayor que cero';
        }
        return null;
      },
    );
  }
}

/// Botón principal ancho de los formularios en hoja inferior.
class SheetSubmitButton extends StatelessWidget {
  const SheetSubmitButton({
    super.key,
    required this.label,
    required this.accent,
    required this.onPressed,
  });

  final String label;
  final Color accent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: accent,
      foregroundColor: onColor(accent),
      minimumSize: const Size.fromHeight(54),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: const TextStyle(
        fontFamily: 'Poppins',
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    ),
    onPressed: onPressed,
    child: Text(label),
  );
}
