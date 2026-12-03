// Project A.S.C.E.N.T — máscaras de colisão (bitmasks inteiras).
//
// Camadas separadas para ambiente, personagens, hitboxes de dano e gatilhos.
// As consultas de broadphase combinam `layer` (quem o corpo É) e
// `collidesWith` (com quem ele colide) via operações de bits — zero alocação.
library;

abstract final class Masks {
  /// Geometria estática do andar (chão, paredes, pilares, caixas).
  static const int environment = 1 << 0; // 1

  /// Corpo do jogador.
  static const int player = 1 << 1; // 2

  /// Corpos de inimigos.
  static const int enemy = 1 << 2; // 4

  /// Hitbox ofensiva do jogador (atinge `enemy`).
  static const int playerHitbox = 1 << 3; // 8

  /// Hitbox ofensiva de inimigos e projéteis (atinge `player`).
  static const int enemyHitbox = 1 << 4; // 16

  /// Gatilhos de gameplay (portal/elevador de saída do andar).
  static const int trigger = 1 << 5; // 32
}
