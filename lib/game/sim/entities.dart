// Project A.S.C.E.N.T — entidades e FSM selada de estados por entidade.
//
// `EntityState` é uma hierarquia selada (sealed) de singletons pré-alocados:
// transições apenas trocam a referência + zeram o relógio do estado —
// zero alocação durante o combate, dispatch por `switch` com exaustividade
// verificada em tempo de compilação (ideal para AOT ARM64).
library;

import 'package:project_ascent/game/physics/masks.dart';
import 'package:project_ascent/game/physics/world.dart';

/// Estados selados das entidades (jogador e inimigos).
sealed class EntityState {
  const EntityState();
}

final class StIdle extends EntityState {
  const StIdle._();
  static const StIdle instance = StIdle._();
}

final class StMove extends EntityState {
  const StMove._();
  static const StMove instance = StMove._();
}

/// Preparação telegrafada do golpe (janela de reação do oponente).
final class StAttackWindup extends EntityState {
  const StAttackWindup._();
  static const StAttackWindup instance = StAttackWindup._();
}

/// Janela ativa em que a hitbox do golpe está ligada.
final class StAttackActive extends EntityState {
  const StAttackActive._();
  static const StAttackActive instance = StAttackActive._();
}

/// Investida com i-frames.
final class StDash extends EntityState {
  const StDash._();
  static const StDash instance = StDash._();
}

/// Interrupção por dano (knockback + flinch).
final class StStagger extends EntityState {
  const StStagger._();
  static const StStagger instance = StStagger._();
}

/// Morte com fade-out; corpo volta ao pool ao final.
final class StDead extends EntityState {
  const StDead._();
  static const StDead instance = StDead._();
}

/// Tipos de ataque do jogador durante Windup/Active.
abstract final class AttackKind {
  static const int melee1 = 0;
  static const int melee2 = 1;
  static const int melee3 = 2;
  static const int aoe = 3;
}

enum EnemyKind { grunt, sniper }

/// Base comum de combatente: corpo físico + estado FSM + timers de combate.
abstract base class Combatant {
  final Body body = Body();
  int hp = 100;
  int maxHp = 100;

  EntityState state = StIdle.instance;
  double stateTime = 0;

  /// Flash branco quando recebe dano (decai por tick; leitura no render).
  double hitFlash = 0;

  /// Último strikeId que já acertou este combatente (1 hit por golpe).
  int lastStrikeId = 0;

  double get x => body.x;
  double get y => body.y;
  double get z => body.z;

  void setState(EntityState s) {
    state = s;
    stateTime = 0;
  }

  void resetForFloor(
    double spawnX,
    double spawnZ,
    int newMaxHp,
    int maskLayer,
    double stepHeight,
  ) {
    body.x = spawnX;
    body.y = 0;
    body.z = spawnZ;
    body.vx = 0;
    body.vz = 0;
    body.kx = 0;
    body.kz = 0;
    body.vy = 0;
    body.radius = 0.35;
    body.height = 1.6;
    body.stepHeight = stepHeight;
    body.layer = maskLayer;
    body.grounded = false;
    body.hitWall = false;
    body.lastFallSpeed = 0;
    maxHp = newMaxHp;
    hp = newMaxHp;
    state = StIdle.instance;
    stateTime = 0;
    hitFlash = 0;
    lastStrikeId = 0;
  }
}

/// Máscara conveniente: camada de colisão física do jogador.
const int playerLayerMask = Masks.player;

/// Máscara conveniente: camada de colisão física de inimigos.
const int enemyLayerMask = Masks.enemy;
