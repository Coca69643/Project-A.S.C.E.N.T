// Project A.S.C.E.N.T — HUD em canvas (barra de vida, andar, inimigos
// restantes, banner de andar e objetivo). Repinta por frame via FrameTick
// sem rebuildar a árvore de widgets.
library;

import 'package:flutter/material.dart';

import 'package:project_ascent/game/core/clock.dart';
import 'package:project_ascent/game/sim/entities.dart';
import 'package:project_ascent/game/sim/player.dart';
import 'package:project_ascent/game/sim/run.dart';
import 'package:project_ascent/game/sim/world.dart';

final class HudPainter extends CustomPainter {
  HudPainter(this._world, this._frame) : super(repaint: _frame);

  final GameWorld _world;
  final FrameTick _frame;

  @override
  void paint(Canvas canvas, Size size) {
    if (!_world.hasFloor) return;
    final Player player = _world.player;

    // ---------- Barra de HP (topo-esquerda) ----------
    const double barX = 18;
    const double barY = 16;
    const double barW = 220;
    const double barH = 16;
    final double hpFrac =
        player.maxHp <= 0 ? 0 : (player.hp / player.maxHp).clamp(0.0, 1.0).toDouble();

    final Paint back = Paint()..color = const Color(0x66100E14);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(barX, barY, barW, barH),
        const Radius.circular(6),
      ),
      back,
    );
    final Color hpColor = hpFrac > 0.5
        ? const Color(0xFF62E8A0)
        : (hpFrac > 0.25 ? const Color(0xFFFFC94C) : const Color(0xFFFF5A4E));
    final Paint fill = Paint()..color = hpColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(barX + 2, barY + 2, (barW - 4) * hpFrac, barH - 4),
        const Radius.circular(4),
      ),
      fill,
    );
    _text(
      canvas,
      'VIDA ${player.hp}/${player.maxHp}',
      Offset(barX + 8, barY + barH + 4),
      11,
      const Color(0xCCD8E4EC),
    );

    // ---------- Andar (topo-centro) ----------
    final int floorNum = _world.run.floorNumber;
    _textCentered(
      canvas,
      'ANDAR $floorNum',
      Offset(size.width * 0.5, 18),
      20,
      const Color(0xFFE8F2F8),
      FontWeight.w800,
    );

    // ---------- Inimigos restantes (topo-direita) ----------
    final int alive = _world.enemies.aliveCount;
    final int pending = _world.currentFloor.enemySpawns.length -
        _world.pendingSpawnIndex;
    final int remaining = alive + (pending < 0 ? 0 : pending);
    _textRight(
      canvas,
      'INIMIGOS $remaining',
      Offset(size.width - 20, 20),
      14,
      const Color(0xFFFFB0A6),
    );

    // ---------- Objetivo ----------
    final Color objectiveColor =
        _world.portalOpen ? const Color(0xFF62E8DC) : const Color(0x99D8E4EC);
    final String objective = _world.portalOpen
        ? 'PORTAL ATIVO — ENTRE NO ELEVADOR'
        : 'LIMPE O ANDAR';
    _textCentered(
      canvas,
      objective,
      Offset(size.width * 0.5, 46),
      12,
      objectiveColor,
      FontWeight.w600,
    );

    // ---------- Banner de intro do andar ----------
    if (identical(_world.run.state, GsFloorIntro.instance)) {
      final double t = _world.run.stateTime;
      final double fadeIn = _smooth01(t / 0.35);
      final double fadeOut = 1.0 - _smooth01((t - 1.0) / 0.45);
      final double bannerAlpha = fadeIn * fadeOut;
      if (bannerAlpha > 0.01) {
        _textCentered(
          canvas,
          'ANDAR $floorNum',
          Offset(size.width * 0.5, size.height * 0.32),
          46 * (0.9 + 0.1 * fadeIn),
          Color.fromRGBO(
              232, 242, 248, bannerAlpha.clamp(0.0, 1.0).toDouble()),
          FontWeight.w900,
        );
        _textCentered(
          canvas,
          'SUBA A TORRE. SOBREVIVA.',
          Offset(size.width * 0.5, size.height * 0.32 + 40),
          14,
          Color.fromRGBO(98, 232, 220, bannerAlpha.clamp(0.0, 1.0).toDouble()),
          FontWeight.w600,
        );
      }
    }
  }

  double _smooth01(double v) {
    if (v <= 0) return 0;
    if (v >= 1) return 1;
    return v * v * (3.0 - 2.0 * v);
  }

  TextPainter _layout(String text, double fontSize, Color color,
      FontWeight weight) {
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: weight,
          letterSpacing: 0.5,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    tp.layout();
    return tp;
  }

  void _text(Canvas canvas, String text, Offset pos, double fontSize,
      Color color) {
    _layout(text, fontSize, color, FontWeight.w700).paint(canvas, pos);
  }

  void _textCentered(Canvas canvas, String text, Offset center,
      double fontSize, Color color, FontWeight weight) {
    final TextPainter tp = _layout(text, fontSize, color, weight);
    tp.paint(canvas, center - Offset(tp.width * 0.5, tp.height * 0.5));
  }

  void _textRight(Canvas canvas, String text, Offset rightEdge,
      double fontSize, Color color) {
    final TextPainter tp = _layout(text, fontSize, color, FontWeight.w700);
    tp.paint(canvas, rightEdge - Offset(tp.width, 0));
  }

  @override
  bool shouldRepaint(HudPainter oldDelegate) => false;
}
