// Project A.S.C.E.N.T — página principal do jogo.
//
// Estrutura: CustomPaint do renderer 3D (RepaintBoundary isolado) + HUD em
// canvas + controles touch (joystick virtual + 3 botões) + overlays de
// estado (boot/draft/gameover/vitória). O Ticker alimenta o relógio de
// timestep fixo; NUNCA chama setState por frame (rebuild zero em combate).
library;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'package:project_ascent/game/core/clock.dart';
import 'package:project_ascent/game/sim/world.dart';
import 'package:project_ascent/render/renderer.dart';
import 'package:project_ascent/ui/controls.dart';
import 'package:project_ascent/ui/hud.dart';
import 'package:project_ascent/ui/overlays.dart';

final class GamePage extends StatefulWidget {
  const GamePage({super.key});

  @override
  State<GamePage> createState() => _GamePageState();
}

final class _GamePageState extends State<GamePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final GameWorld _world;
  late final SceneRenderer _renderer;
  late final Ticker _ticker;
  late final FixedStepClock _clock;
  final FrameTick _frame = FrameTick();
  double _lastElapsed = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _world = GameWorld();
    _renderer = SceneRenderer();
    _clock = FixedStepClock();
    _ticker = createTicker(_onTick);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _ticker.muted = true;
    } else if (state == AppLifecycleState.resumed) {
      _ticker.muted = false;
    }
  }

  void _onTick(Duration elapsed) {
    final double t = elapsed.inMicroseconds / 1e6;
    double dt = t - _lastElapsed;
    _lastElapsed = t;
    if (dt < 0) dt = 0;
    if (dt > 0.25) dt = 0.25; // volta de background: descarta o excedente

    _frame.renderTime += dt;
    _frame.frameDt = dt;
    final int steps = _clock.advance(dt);
    for (int i = 0; i < steps; i++) {
      _world.tick();
    }
    _frame.alpha = _clock.alpha;
    _frame.bump();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0F14),
        body: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return Stack(
              children: <Widget>[
                // Camada 3D isolada em RepaintBoundary.
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size(constraints.maxWidth, constraints.maxHeight),
                      painter: _GamePainter(_world, _renderer, _frame),
                    ),
                  ),
                ),
                // HUD em canvas (HP, andar, inimigos, banner de andar).
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size(constraints.maxWidth, constraints.maxHeight),
                      painter: HudPainter(_world, _frame),
                    ),
                  ),
                ),
                // Controles touch.
                Positioned.fill(
                  child: Controls(world: _world, frame: _frame),
                ),
                // Overlays de estado (boot/draft/gameover/vitória).
                Positioned.fill(
                  child: Overlays(world: _world),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Painter da cena 3D: repinta por frame via `repaint:` (FrameTick), sem
/// rebuildar widgets.
final class _GamePainter extends CustomPainter {
  _GamePainter(this._world, this._renderer, this._frame)
      : super(repaint: _frame);

  final GameWorld _world;
  final SceneRenderer _renderer;
  final FrameTick _frame;

  @override
  void paint(Canvas canvas, Size size) {
    _renderer.draw(
      canvas,
      _world,
      size.width,
      size.height,
      _frame.renderTime,
      _frame.frameDt,
    );
  }

  @override
  bool shouldRepaint(_GamePainter oldDelegate) => false;
}
