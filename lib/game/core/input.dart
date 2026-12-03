// Project A.S.C.E.N.T — estado de entrada (joystick + botões).
//
// A camada de UI escreve aqui; a simulação lê e consome no passo fixo.
// Objeto único mutável — nenhuma alocação entre frames.
library;

import 'package:project_ascent/game/core/mathx.dart';

final class InputState {
  /// Vetor analógico do joystick, normalizado [-1, 1] com zona morta aplicada.
  double moveX = 0;
  double moveY = 0;

  bool _attackPressed = false;
  bool _aoePressed = false;
  bool _dashPressed = false;

  void pressAttack() => _attackPressed = true;
  void pressAoe() => _aoePressed = true;
  void pressDash() => _dashPressed = true;

  bool consumeAttack() {
    final bool v = _attackPressed;
    _attackPressed = false;
    return v;
  }

  bool consumeAoe() {
    final bool v = _aoePressed;
    _aoePressed = false;
    return v;
  }

  bool consumeDash() {
    final bool v = _dashPressed;
    _dashPressed = false;
    return v;
  }

  /// Aplica zona morta radial e limita o módulo a 1.
  void setMove(double x, double y, double deadZone) {
    final double lenSq = x * x + y * y;
    if (lenSq <= deadZone * deadZone || lenSq < Mathx.epsilon) {
      moveX = 0;
      moveY = 0;
      return;
    }
    final double len = Mathx.sqrtD(lenSq);
    // Normaliza sempre que passa de 1 (pastas de overlay analógico).
    final double inv = len > 1.0 ? 1.0 / len : 1.0;
    moveX = x * inv;
    moveY = y * inv;
  }

  void release() {
    moveX = 0;
    moveY = 0;
  }
}
