import 'package:fino_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

/// Elimina deslizando hacia cualquier lado, como en Gmail.
///
/// Mientras se arrastra, el fondo muestra la papelera en gris; al pasar el
/// punto en que soltar elimina, se vuelve rojo y el teléfono vibra. Si se
/// suelta antes, la fila vuelve a su lugar. Los lectores de pantalla, que
/// no pueden deslizar, tienen la acción «Eliminar».
class SwipeToDelete extends StatefulWidget {
  const SwipeToDelete({super.key, required this.onDelete, required this.child});

  final VoidCallback onDelete;
  final Widget child;

  @override
  State<SwipeToDelete> createState() => _SwipeToDeleteState();
}

/// Fracción del ancho que hay que arrastrar para eliminar.
const _threshold = 0.35;

class _SwipeToDeleteState extends State<SwipeToDelete> {
  bool _armed = false;

  void _onUpdate(DismissUpdateDetails details) {
    if (details.reached == _armed) return;
    setState(() => _armed = details.reached);
    if (_armed) HapticFeedback.mediumImpact();
  }

  Widget _background(Alignment alignment) {
    final tokens = AppTokens.of(context);
    final color = _armed ? tokens.negative : tokens.surfaceMuted;
    final foreground = _armed ? Colors.white : tokens.textMuted;
    final start = alignment == Alignment.centerLeft;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      color: color,
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!start) ...[
            Text(
              'Eliminar',
              style: TextStyle(color: foreground, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
          ],
          AnimatedScale(
            scale: _armed ? 1.2 : 1,
            duration: const Duration(milliseconds: 150),
            child: Icon(Icons.delete_outline_rounded, color: foreground),
          ),
          if (start) ...[
            const SizedBox(width: 8),
            Text(
              'Eliminar',
              style: TextStyle(color: foreground, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Eliminar'): widget.onDelete,
      },
      child: Dismissible(
        key: ObjectKey(widget.child),
        dismissThresholds: const {
          DismissDirection.startToEnd: _threshold,
          DismissDirection.endToStart: _threshold,
        },
        onUpdate: _onUpdate,
        background: _background(Alignment.centerLeft),
        secondaryBackground: _background(Alignment.centerRight),
        onDismissed: (_) => widget.onDelete(),
        child: widget.child,
      ),
    );
  }
}
