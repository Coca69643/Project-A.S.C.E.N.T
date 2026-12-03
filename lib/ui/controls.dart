// Project A.S.C.E.N.T — controles touch mobile.
//
// Esquerda: joystick virtual flutuante (aparece onde o dedo toca) com zona
// morta radial e mapeamento para o espaço da câmera isométrica (yaw 45°).
// Direita: 3 botões de ação — Ataque (combo de 3 golpes), Habilidade AoE
// (com anel de cooldown) e Dash (com i-frames). Zero rebuild por frame:
// os anéis de cooldown usam `repaint:` no FrameTick.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:project_ascent/game/core/clock.dart';
import 'package:project_ascent/game/core/input.dart';
import 'package:project_ascent/game/sim/world.dart';

/// Mapeamento fixo joystick→mundo para yaw de câmera 45°:
/// screen-up = para longe da câmera; screen-right = direita da tela.
const double _kCamMap00 = 0.70710678;
const double _kJoystickRadius = 62.0;
const double _kDeadZone = 0.16;

final class Controls extends StatelessWidget {
  const Controls({super.key, required this.world, required this.frame});

  final GameWorld world;
  final FrameTick frame;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: FractionallySizedBox(
            widthFactor: 0.42,
            child: VirtualJoystick(input: world.input),
          ),
        ),
        Positioned(
          right: 26,
          bottom: 26,
          child: ActionButtons(world: world, frame: frame),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Joystick virtual flutuante
// ---------------------------------------------------------------------
final class VirtualJoystick extends StatefulWidget {
  const VirtualJoystick({super.key, required this.input});

  final InputState input;

  @override
  State<VirtualJoystick> createState() => _VirtualJoystickState();
}

final class _VirtualJoystickState extends State<VirtualJoystick> {
  int _pointerId = -1;
  double _baseX = 0;
  double _baseY = 0;
  double _knobX = 0;
  double _knobY = 0;
  bool _active = false;

  void _onDown(PointerDownEvent event) {
    if (_pointerId != -1) return;
    _pointerId = event.pointer;
    _baseX = event.localPosition.dx;
    _baseY = event.localPosition.dy;
    _knobX = 0;
    _knobY = 0;
    _active = true;
    setState(() {});
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer != _pointerId) return;
    double dx = event.localPosition.dx - _baseX;
    double dy = event.localPosition.dy - _baseY;
    final double len = math.sqrt(dx * dx + dy * dy);
    if (len > _kJoystickRadius) {
      final double inv = _kJoystickRadius / len;
      dx *= inv;
      dy *= inv;
    }
    _knobX = dx;
    _knobY = dy;
    final double jx = dx / _kJoystickRadius;
    final double jy = dy / _kJoystickRadius;
    // Mundo = right * jx + forward * (−jy), com yaw 45°:
    //   worldX = 0.7071·(jx + jy)   worldZ = 0.7071·(jy − jx)
    widget.input
        .setMove(_kCamMap00 * (jx + jy), _kCamMap00 * (jy - jx), _kDeadZone);
    setState(() {});
  }

  void _onUp(PointerUpEvent event) {
    if (event.pointer != _pointerId) return;
    _release();
  }

  void _onCancel(PointerCancelEvent event) {
    if (event.pointer != _pointerId) return;
    _release();
  }

  void _release() {
    _pointerId = -1;
    _active = false;
    _knobX = 0;
    _knobY = 0;
    widget.input.release();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onCancel,
      behavior: HitTestBehavior.opaque,
      child: CustomPaint(
        painter: _JoystickPainter(
          active: _active,
          baseX: _baseX,
          baseY: _baseY,
          knobX: _knobX,
          knobY: _knobY,
        ),
      ),
    );
  }
}

final class _JoystickPainter extends CustomPainter {
  _JoystickPainter({
    required this.active,
    required this.baseX,
    required this.baseY,
    required this.knobX,
    required this.knobY,
  });

  final bool active;
  final double baseX;
  final double baseY;
  final double knobX;
  final double knobY;

  @override
  void paint(Canvas canvas, Size size) {
    if (!active) return;
    final Paint ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0x33A8E8E0);
    final Paint fill = Paint()..color = const Color(0x22140F1E);
    final Paint knob = Paint()..color = const Color(0x8862E8DC);
    canvas.drawCircle(Offset(baseX, baseY), _kJoystickRadius + 14, fill);
    canvas.drawCircle(Offset(baseX, baseY), _kJoystickRadius + 14, ring);
    canvas.drawCircle(
      Offset(baseX + knobX, baseY + knobY),
      26,
      knob,
    );
  }

  @override
  bool shouldRepaint(_JoystickPainter old) =>
      old.active != active ||
      old.baseX != baseX ||
      old.baseY != baseY ||
      old.knobX != knobX ||
      old.knobY != knobY;
}

// ---------------------------------------------------------------------
// Botões de ação
// ---------------------------------------------------------------------
final class ActionButtons extends StatelessWidget {
  const ActionButtons({super.key, required this.world, required this.frame});

  final GameWorld world;
  final FrameTick frame;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        _ActionButton(
          size: 62,
          icon: Icons.fast_forward,
          iconColor: const Color(0xFF62E8DC),
          ringColor: const Color(0xFF62E8DC),
          frame: frame,
          onPress: () {
            if (world.combatActive) world.input.pressDash();
          },
          cooldownGetter: () {
            final double cd = world.player.dashCooldownTimer;
            final double max = world.player.stats.dashCooldown;
            return max <= 0 ? 0.0 : (cd / max).clamp(0.0, 1.0).toDouble();
          },
        ),
        const SizedBox(width: 14),
        _ActionButton(
          size: 62,
          icon: Icons.waves,
          iconColor: const Color(0xFF8FB2FF),
          ringColor: const Color(0xFF8FB2FF),
          frame: frame,
          onPress: () {
            if (world.combatActive) world.input.pressAoe();
          },
          cooldownGetter: () {
            final double cd = world.player.aoeCooldownTimer;
            final double max = world.player.stats.aoeCooldown;
            return max <= 0 ? 0.0 : (cd / max).clamp(0.0, 1.0).toDouble();
          },
        ),
        const SizedBox(width: 18),
        _ActionButton(
          size: 84,
          icon: Icons.flash_on,
          iconColor: const Color(0xFFFFD166),
          ringColor: const Color(0xFFFFD166),
          frame: frame,
          onPress: () {
            if (world.combatActive) world.input.pressAttack();
          },
          cooldownGetter: () => 0.0,
        ),
      ],
    );
  }
}

final class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.size,
    required this.icon,
    required this.iconColor,
    required this.ringColor,
    required this.frame,
    required this.onPress,
    required this.cooldownGetter,
  });

  final double size;
  final IconData icon;
  final Color iconColor;
  final Color ringColor;
  final FrameTick frame;
  final VoidCallback onPress;
  final double Function() cooldownGetter;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (PointerDownEvent _) => onPress(),
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ButtonPainter(
            icon: icon,
            iconColor: iconColor,
            ringColor: ringColor,
            cooldownGetter: cooldownGetter,
          ),
        ),
      ),
    );
  }
}

final class _ButtonPainter extends CustomPainter {
  _ButtonPainter({
    required this.icon,
    required this.iconColor,
    required this.ringColor,
    required this.cooldownGetter,
  });

  final IconData icon;
  final Color iconColor;
  final Color ringColor;
  final double Function() cooldownGetter;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width * 0.5, size.height * 0.5);
    final double radius = size.width * 0.5;

    final Paint bg = Paint()..color = const Color(0x55101418);
    canvas.drawCircle(center, radius - 3, bg);
    final Paint border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = ringColor.withValues(alpha: 0.75);
    canvas.drawCircle(center, radius - 3, border);

    final double cd = cooldownGetter();
    if (cd > 0.001) {
      final Paint cdPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = ringColor.withValues(alpha: 0.9);
      final double sweep = 6.2831853 * (1.0 - cd);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - 7),
        -1.5707963,
        sweep,
        false,
        cdPaint,
      );
      final Paint shade = Paint()
        ..color = const Color(0x44000000)
        ..style = PaintingStyle.fill;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - 3),
        -1.5707963,
        6.2831853 * cd,
        true,
        shade,
      );
    }

    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          fontSize: radius * 0.84,
          color: iconColor,
          package: icon.fontPackage,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    tp.layout();
    tp.paint(canvas, center - Offset(tp.width * 0.5, tp.height * 0.5));
  }

  @override
  bool shouldRepaint(_ButtonPainter old) => false;
}
