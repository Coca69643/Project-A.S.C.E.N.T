// Project A.S.C.E.N.T — relógio de timestep fixo.
//
// A simulação roda sempre em passos de exatamente 1/60 s, desacoplada da
// taxa de renderização. O acumulador consome o delta do Ticker em passos
// discretos; um limite de passos evita a "espiral da morte" quando o app
// volta do background com um delta gigante.
library;

import 'package:flutter/foundation.dart';

final class FixedStepClock {
  FixedStepClock({
    this.stepTime = 1 / 60,
    this.maxSteps = 6,
  });

  /// Duração fixa de um passo de simulação (1/60 s).
  final double stepTime;

  /// Máximo de passos executados por frame de render.
  final int maxSteps;

  double _accumulator = 0;
  int ticks = 0;

  /// Consome [deltaSeconds] e devolve quantos passos fixos devem rodar.
  int advance(double deltaSeconds) {
    if (deltaSeconds <= 0) return 0;
    _accumulator += deltaSeconds;
    int steps = 0;
    while (_accumulator >= stepTime && steps < maxSteps) {
      _accumulator -= stepTime;
      steps++;
      ticks++;
    }
    if (_accumulator > stepTime * maxSteps) {
      // Espiral da morte: descarta o excedente para manter o jogo responsivo.
      _accumulator = 0;
    }
    return steps;
  }

  /// Fração [0,1) do próximo passo ainda não simulada (interpolação visual).
  double get alpha {
    final double a = _accumulator / stepTime;
    if (a < 0) return 0;
    if (a > 1) return 1;
    return a;
  }

  void reset() {
    _accumulator = 0;
    ticks = 0;
  }
}

/// Notificador leve por frame: HUD e botões reagem via `repaint:` do
/// CustomPaint, sem rebuild da árvore de widgets a cada frame. Também
/// carrega o contexto do frame (tempo de render e delta) para os painters.
final class FrameTick extends ChangeNotifier {
  double renderTime = 0;
  double frameDt = 1 / 60;
  double alpha = 0;

  void bump() => notifyListeners();
}
