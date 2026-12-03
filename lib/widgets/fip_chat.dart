import 'dart:math' as math;

import 'package:fino_app/models/buys_model.dart';
import 'package:fino_app/models/debts_model.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/incomes_model.dart';
import 'package:fino_app/provider/budgets.dart';
import 'package:fino_app/provider/fip_chat.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/provider/stats.dart';
import 'package:fino_app/provider/subscriptions.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/fip_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Resumen de las estadísticas que ve Fip: el mes en curso, los últimos 3 y
/// los últimos 12 meses. Solo cifras agregadas, nunca los registros.
Map<String, Object?> fipContext(BuildContext context) {
  final incomes = context.read<RecordProvider<Income>>().records;
  final expenses = context.read<RecordProvider<Expense>>().records;
  final debts = context.read<RecordProvider<Debt>>().records;
  final buys = context.read<RecordProvider<Buy>>().records;
  Map<String, Object?> period(StatsPeriod p) => FinanceStats.compute(
    incomes: incomes,
    expenses: expenses,
    debts: debts,
    buys: buys,
    period: p,
  ).toReportJson();
  final subscriptions = context.read<SubscriptionProvider>();
  final budgets = context.read<BudgetProvider>().status(expenses);
  return {
    'mes_en_curso': period(StatsPeriod.month),
    'ultimos_3_meses': period(StatsPeriod.quarter),
    'ultimos_12_meses': period(StatsPeriod.year),
    'suscripciones': {
      'costo_mensual': subscriptions.monthlyTotal.round(),
      'activas': [
        for (final s in subscriptions.active)
          {
            'nombre': s.name,
            'monto': s.amount.round(),
            'cada': s.cycle.per,
            'proximo_cobro': DateFormat('yyyy-MM-dd').format(s.nextCharge),
            if (s.detected) 'detectada_en_gastos': true,
          },
      ],
    },
    'topes_del_mes': [
      for (final b in budgets)
        {
          'categoria': b.budget.category,
          'tope': b.budget.limit.round(),
          'gastado': b.spent.round(),
        },
    ],
  };
}

/// Preguntas para empezar la conversación.
const fipSuggestions = [
  '¿Cómo voy este mes?',
  '¿En qué gasto más?',
  'Dame un consejo para ahorrar',
  '¿Tengo gastos que se repiten?',
];

/// Abre el chat con Fip: en el celular como hoja inferior y en pantallas
/// anchas como panel flotante abajo a la derecha.
Future<void> openFipChat(BuildContext context) {
  if (isWideLayout(context)) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar Fip',
      barrierColor: Colors.black.withValues(alpha: 0.18),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, _, _) {
        final height = MediaQuery.sizeOf(context).height;
        return SafeArea(
          child: Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SizedBox(
                width: 420,
                height: math.min(680, height - 48),
                child: const FipChatPanel(floating: true),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            alignment: Alignment.bottomRight,
            scale: Tween(begin: 0.94, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    showDragHandle: false,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: const FractionallySizedBox(
        heightFactor: 0.92,
        child: FipChatPanel(),
      ),
    ),
  );
}

/// Botón redondo con Fip que abre el chat. No aparece si la app no tiene
/// conexión con el servidor.
class FipLauncher extends StatelessWidget {
  const FipLauncher({super.key});

  static const size = 58.0;

  @override
  Widget build(BuildContext context) {
    if (context.watch<FipChat?>() == null) return const SizedBox.shrink();
    final brand = AppTokens.of(context).brand;
    return Tooltip(
      message: 'Habla con Fip',
      child: Semantics(
        button: true,
        label: 'Abrir el chat con Fip, tu asistente financiero',
        child: Material(
          shape: const CircleBorder(),
          elevation: 6,
          shadowColor: brand.withValues(alpha: 0.5),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('fip-launcher'),
            onTap: () => openFipChat(context),
            child: const FipAvatar(size: size, blink: true),
          ),
        ),
      ),
    );
  }
}

/// La ventana del chat con Fip.
class FipChatPanel extends StatefulWidget {
  const FipChatPanel({super.key, this.floating = false});

  /// Panel flotante con todas las esquinas redondeadas (pantallas anchas);
  /// si no, hoja inferior.
  final bool floating;

  @override
  State<FipChatPanel> createState() => _FipChatPanelState();
}

class _FipChatPanelState extends State<FipChatPanel> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  int _shown = 0;

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Map<String, Object?> _context() => fipContext(context);

  void _send([String? text]) {
    final chat = context.read<FipChat>();
    final message = text ?? _input.text;
    if (message.trim().isEmpty || chat.sending) return;
    _input.clear();
    chat.send(message, _context);
    _focus.requestFocus();
  }

  /// Enter envía; Shift+Enter hace un salto de línea.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.enter &&
        !HardwareKeyboard.instance.isShiftPressed) {
      _send();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final reduce = MediaQuery.disableAnimationsOf(context);
      final end = _scroll.position.maxScrollExtent;
      if (reduce) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(
          end,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<FipChat>();
    final tokens = AppTokens.of(context);
    final messages = chat.messages;

    // Baja al final cuando llega un mensaje o empieza a escribir.
    final shown = messages.length + (chat.sending ? 1 : 0);
    if (shown != _shown) {
      _shown = shown;
      _scrollToEnd();
    }

    final radius = widget.floating
        ? BorderRadius.circular(24)
        : const BorderRadius.vertical(top: Radius.circular(24));

    return Material(
      color: tokens.surface,
      elevation: widget.floating ? 12 : 0,
      shadowColor: Colors.black.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: tokens.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (!widget.floating)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          _Header(chat: chat),
          const Divider(height: 1),
          Expanded(
            child: !chat.signedIn
                ? const _SignedOut()
                : messages.isEmpty && !chat.sending
                ? _Welcome(onPick: _send)
                : SelectionArea(
                    child: ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      itemCount: messages.length + (chat.sending ? 1 : 0),
                      itemBuilder: (context, i) => i == messages.length
                          ? const _Typing()
                          : _Bubble(message: messages[i]),
                    ),
                  ),
          ),
          if (chat.error case final error?)
            _ErrorBar(message: error, onRetry: () => chat.retry(_context)),
          if (chat.signedIn) _composer(chat, tokens),
        ],
      ),
    );
  }

  Widget _composer(FipChat chat, AppTokens tokens) {
    final textTheme = Theme.of(context).textTheme;
    final canSend = _input.text.trim().isNotEmpty && !chat.sending;
    final remaining = chat.remaining;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tokens.border)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Focus(
                    onKeyEvent: _onKey,
                    child: TextField(
                      key: const ValueKey('fip-input'),
                      controller: _input,
                      focusNode: _focus,
                      autofocus: widget.floating,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: FipChat.maxLength,
                      textCapitalization: TextCapitalization.sentences,
                      keyboardType: TextInputType.multiline,
                      decoration: const InputDecoration(
                        hintText: 'Pregúntale a Fip…',
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  key: const ValueKey('fip-send'),
                  tooltip: 'Enviar',
                  onPressed: canSend ? _send : null,
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              [
                'Fip usa IA y puede equivocarse; no es asesoría profesional.',
                if (remaining != null)
                  remaining == 1
                      ? 'Te queda 1 mensaje hoy.'
                      : 'Te quedan $remaining mensajes hoy.',
              ].join(' '),
              textAlign: TextAlign.center,
              style: textTheme.labelSmall?.copyWith(color: tokens.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.chat});

  final FipChat chat;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          const FipAvatar(size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Fip',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: chat.sending ? tokens.brand : tokens.positive,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        chat.sending
                            ? 'Escribiendo…'
                            : 'Tu asistente financiero con IA',
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Nueva conversación',
            onPressed: chat.messages.isEmpty || chat.sending
                ? null
                : chat.reset,
            icon: const Icon(Icons.add_comment_outlined),
          ),
          IconButton(
            tooltip: 'Cerrar',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
      children: [
        const Center(child: FipAvatar(size: 76, blink: true)),
        const SizedBox(height: 16),
        Text(
          'Hola, soy Fip',
          textAlign: TextAlign.center,
          style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Text(
          'Pregúntame por tus finanzas o pídeme un consejo. Veo el resumen de '
          'tus estadísticas, no tus registros.',
          textAlign: TextAlign.center,
          style: textTheme.bodyMedium?.copyWith(color: tokens.textMuted),
        ),
        const SizedBox(height: 24),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in fipSuggestions)
              ActionChip(label: Text(s), onPressed: () => onPick(s)),
          ],
        ),
      ],
    );
  }
}

class _SignedOut extends StatelessWidget {
  const _SignedOut();

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const FipAvatar(size: 64),
            const SizedBox(height: 16),
            Text(
              'Inicia sesión para hablar con Fip',
              textAlign: TextAlign.center,
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Fip necesita tu cuenta de Fino para responderte.',
              textAlign: TextAlign.center,
              style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final FipMessage message;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textStyle = Theme.of(context).textTheme.bodyMedium!;
    final user = message.fromUser;
    const big = Radius.circular(18);
    const small = Radius.circular(6);

    final bubble = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: user ? tokens.brand : tokens.surfaceMuted,
          borderRadius: BorderRadius.only(
            topLeft: big,
            topRight: big,
            bottomLeft: user ? big : small,
            bottomRight: user ? small : big,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: user
              ? Text(
                  message.text,
                  style: textStyle.copyWith(color: scheme.onPrimary),
                )
              : FipText(
                  message.text,
                  style: textStyle.copyWith(color: tokens.text),
                ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        label: user ? 'Tú' : 'Fip',
        child: Row(
          mainAxisAlignment: user
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!user) ...[const FipAvatar(size: 28), const SizedBox(width: 8)],
            Flexible(child: bubble),
          ],
        ),
      ),
    );
  }
}

/// Texto de Fip con **negrita** y listas con "- ".
class FipText extends StatelessWidget {
  const FipText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final lines = text.trim().split('\n');
    final children = <Widget>[];
    for (final raw in lines) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        if (children.isNotEmpty) children.add(const SizedBox(height: 6));
        continue;
      }
      final bullet = RegExp(r'^\s*([-*•]|\d+[.)])\s+').firstMatch(line);
      if (bullet != null) {
        final marker = bullet.group(1)!;
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 18,
                  child: Text(
                    RegExp(r'\d').hasMatch(marker) ? marker : '•',
                    style: style,
                  ),
                ),
                Expanded(
                  child: Text.rich(
                    _inline(line.substring(bullet.end)),
                    style: style,
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        children.add(Text.rich(_inline(line), style: style));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  /// Alterna normal y negrita en cada "**".
  TextSpan _inline(String line) {
    final parts = line.split('**');
    // Con un número par de partes hay un "**" sin cerrar: se deja tal cual.
    if (parts.length.isEven) return TextSpan(text: line);
    return TextSpan(
      children: [
        for (final (i, part) in parts.indexed)
          if (part.isNotEmpty)
            TextSpan(
              text: part,
              style: i.isOdd
                  ? const TextStyle(fontWeight: FontWeight.w600)
                  : null,
            ),
      ],
    );
  }
}

/// Tres puntos que suben y bajan mientras Fip escribe.
class _Typing extends StatefulWidget {
  const _Typing();

  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        label: 'Fip está escribiendo',
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const FipAvatar(size: 28),
            const SizedBox(width: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: tokens.surfaceMuted,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomRight: Radius.circular(18),
                  bottomLeft: Radius.circular(6),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < 3; i++)
                        Padding(
                          padding: EdgeInsets.only(left: i == 0 ? 0 : 5),
                          child: Transform.translate(
                            offset: Offset(0, -3 * _bounce(i)),
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: tokens.textMuted.withValues(
                                  alpha: 0.5 + 0.5 * _bounce(i),
                                ),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 0 a 1 a 0 para el punto [i], desfasado de los demás.
  double _bounce(int i) {
    final t = (_controller.value - i * 0.16) % 1;
    return t < 0.4 ? math.sin(t / 0.4 * math.pi) : 0;
  }
}

class _ErrorBar extends StatelessWidget {
  const _ErrorBar({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: tokens.negative.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: tokens.negative),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: tokens.negative),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      ),
    );
  }
}
