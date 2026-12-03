// Project A.S.C.E.N.T — inimigos: Grunt (bruiser) e Sniper (atirador).
//
//  * Grunt: perseguição com steering behaviors (seek + separação + desvio
//    de obstáculos por whiskers em ±40°), golpe telegrafado em AttackWindup
//    e knockback real ao ser atingido.
//  * Sniper: mantém banda de distância, orbita, desenha linha de mira
//    telegráfica no chão durante o windup (travando a mira a 65%) e dispara
//    um projétil do pool.
//
// Toda a IA usa apenas aritmética determinística (sem libm) e recálculo
// de steering throttled para entidades distantes da câmera.
library;

import 'dart:typed_data';

import 'package:project_ascent/game/core/events.dart';
import 'package:project_ascent/game/core/mathx.dart';
import 'package:project_ascent/game/physics/masks.dart';
import 'package:project_ascent/game/sim/combat.dart';
import 'package:project_ascent/game/sim/config.dart';
import 'package:project_ascent/game/sim/effects.dart';
import 'package:project_ascent/game/sim/entities.dart';
import 'package:project_ascent/game/sim/world.dart';

final class Enemy extends Combatant {
  bool active = false;
  int id = 0;
  EnemyKind kind = EnemyKind.grunt;

  double faceX = 0;
  double faceZ = 1;

  // Tuning escalado por andar, definido no spawn.
  double moveSpeed = 3.1;
  double attackDamage = 10;
  double attackRange = 1.65;
  double windupDuration = 0.5;
  double activeDuration = 0.12;
  double attackCooldown = 1.0;
  double attackKnock = 4.0;
  double attackArcCos = GameConfig.gruntArcCos;

  double attackTimer = 0;
  int activeStrikeId = 0;

  // Steering com desvio de obstáculos (whiskers pré-alocados).
  double steerX = 0;
  double steerZ = 0;
  int lastSteerTick = -999;
  double orbitSign = 1;
  final Float64List _probeStraight = Float64List(2);
  final Float64List _probeLeft = Float64List(2);
  final Float64List _probeRight = Float64List(2);

  void spawnAs(EnemyKind newKind, double x, double z, int floor) {
    kind = newKind;
    final double scale = GameConfig.floorScale(floor);
    if (kind == EnemyKind.grunt) {
      moveSpeed = Mathx.clamp(
        GameConfig.gruntSpeed + GameConfig.gruntSpeedPerFloor * (floor - 1),
        0,
        GameConfig.gruntMaxSpeed,
      );
      attackDamage = GameConfig.gruntBaseDamage * scale;
      attackRange = GameConfig.gruntAttackRange;
      windupDuration = GameConfig.gruntWindup;
      activeDuration = GameConfig.gruntAttackActive;
      attackCooldown = GameConfig.gruntCooldown;
      attackKnock = GameConfig.gruntKnock;
      attackArcCos = GameConfig.gruntArcCos;
      final int maxHp = (GameConfig.gruntBaseHp * scale + 0.5).floor();
      resetForFloor(x, z, maxHp, Masks.enemy, GameConfig.enemyStepHeight);
    } else {
      moveSpeed = GameConfig.sniperSpeed;
      attackDamage = GameConfig.sniperBaseDamage * scale;
      attackRange = GameConfig.sniperPrefMaxRange;
      windupDuration = GameConfig.sniperWindup;
      activeDuration = GameConfig.sniperAttackActive;
      attackCooldown = GameConfig.sniperCooldown;
      attackKnock = 0;
      attackArcCos = 1.0;
      final int maxHp = (GameConfig.sniperBaseHp * scale + 0.5).floor();
      resetForFloor(x, z, maxHp, Masks.enemy, GameConfig.enemyStepHeight);
    }
    faceX = 0;
    faceZ = 1;
    attackTimer = 0;
    activeStrikeId = 0;
    steerX = 0;
    steerZ = 0;
    lastSteerTick = -999;
    active = true;
    orbitSign = 1;
  }

  void deactivate() {
    active = false;
  }

  void tick(GameWorld w, double dt) {
    if (!active) return;
    if (hitFlash > 0) hitFlash -= dt;
    if (attackTimer > 0) attackTimer -= dt;

    switch (state) {
      case StIdle():
        _tickIdle(w, dt);
      case StMove():
        _tickMove(w, dt);
      case StAttackWindup():
        _tickWindup(w, dt);
      case StAttackActive():
        _tickActive(w, dt);
      case StStagger():
        body.vx = 0;
        body.vz = 0;
        if (stateTime >= GameConfig.enemyStaggerTime) {
          setState(StMove.instance);
        }
      case StDash():
        // Inimigos não usam dash no MVP — tratado como Move.
        setState(StMove.instance);
      case StDead():
        // Corpo afunda e some; devolvido ao pool ao final do fade.
        stateTime += dt;
        if (stateTime >= 1.1) {
          deactivate();
        }
        return; // sem física durante o fade
    }

    w.physics.moveBody(body, dt);
  }

  // ------------------------------------------------------------------
  void _tickIdle(GameWorld w, double dt) {
    body.vx = 0;
    body.vz = 0;
    stateTime += dt;
    if (!w.combatActive) return;
    final double dx = w.player.x - body.x;
    final double dz = w.player.z - body.z;
    final double distSq = dx * dx + dz * dz;
    final double aggro =
        kind == EnemyKind.grunt ? GameConfig.gruntAggroRange : 20.0;
    if (distSq > aggro * aggro) return;
    if (!w.physics.hasLineOfSight(body.x, body.z, w.player.x, w.player.z, 1.0)) {
      return;
    }
    setState(StMove.instance);
  }

  // ------------------------------------------------------------------
  void _tickMove(GameWorld w, double dt) {
    stateTime += dt;
    if (!w.combatActive) {
      body.vx = 0;
      body.vz = 0;
      setState(StIdle.instance);
      return;
    }
    final double px = w.player.x;
    final double pz = w.player.z;
    double dx = px - body.x;
    double dz = pz - body.z;
    final double dist = Mathx.sqrtD(dx * dx + dz * dz);
    if (dist > Mathx.epsilon) {
      dx /= dist;
      dz /= dist;
    }

    // Steering por kind (completo só quando perto da câmera/jogador).
    if (dist <= GameConfig.aiNearDistance) {
      if (kind == EnemyKind.grunt) {
        _steerGrunt(w, dx, dz, dist);
      } else {
        _steerSniper(w, dx, dz, dist);
      }
    } else if (w.tickCount - lastSteerTick >= GameConfig.aiFarTickDivisor) {
      // Distance Culling da IA: recálculo throttled quando longe.
      lastSteerTick = w.tickCount;
      if (kind == EnemyKind.grunt) {
        _steerGrunt(w, dx, dz, dist);
      } else {
        _steerSniper(w, dx, dz, dist);
      }
    }

    if (dist > GameConfig.aiFarDistance) {
      body.vx = 0;
      body.vz = 0; // IA suspensa: só física/knockback
    } else {
      body.vx = steerX * moveSpeed;
      body.vz = steerZ * moveSpeed;
    }

    // Face segue o movimento (grunt) ou o alvo (sniper).
    double targetFx = steerX;
    double targetFz = steerZ;
    if (kind == EnemyKind.sniper) {
      targetFx = dx;
      targetFz = dz;
    }
    final double faceLen = Mathx.sqrtD(targetFx * targetFx + targetFz * targetFz);
    if (faceLen > Mathx.epsilon) {
      faceX = targetFx / faceLen;
      faceZ = targetFz / faceLen;
    }

    // Gatilho de ataque.
    if (attackTimer <= 0) {
      if (kind == EnemyKind.grunt) {
        final bool inRange = dist <= attackRange;
        final bool los = w.physics
            .hasLineOfSight(body.x, body.z, px, pz, 1.0);
        if (inRange && los) {
          body.vx = 0;
          body.vz = 0;
          setState(StAttackWindup.instance);
        }
      } else {
        final bool inBand =
            dist >= GameConfig.sniperPrefMinRange - 0.5 &&
                dist <= GameConfig.sniperPrefMaxRange + 1.0;
        final bool los =
            w.physics.hasLineOfSight(body.x, body.z, px, pz, 1.0);
        if (inBand && los) {
          body.vx = 0;
          body.vz = 0;
          setState(StAttackWindup.instance);
        }
      }
    }

    // Deaggro.
    if (dist > GameConfig.deaggroRange) {
      setState(StIdle.instance);
    }
  }

  // ------------------------------------------------------------------
  // Grunt: seek + separação + desvio de obstáculos.
  // ------------------------------------------------------------------
  void _steerGrunt(GameWorld w, double dx, double dz, double dist) {
    double seekX = dx;
    double seekZ = dz;

    // Repulsão suave do jogador quando colado (mantém o ring de ataque).
    if (dist < attackRange * 0.7) {
      seekX -= dx * GameConfig.playerRepulsion;
      seekZ -= dz * GameConfig.playerRepulsion;
    }

    // Separacao dos outros inimigos.
    double sepX = 0;
    double sepZ = 0;
    final List<Enemy> all = w.enemies.items;
    for (int i = 0; i < all.length; i++) {
      final Enemy other = all[i];
      if (!other.active || identical(other, this)) continue;
      if (other.state == StDead.instance) continue;
      final double ox = body.x - other.x;
      final double oz = body.z - other.z;
      final double d2 = ox * ox + oz * oz;
      final double r = GameConfig.separationRadius;
      if (d2 > r * r || d2 < Mathx.epsilon) continue;
      final double d = Mathx.sqrtD(d2);
      final double falloff = 1.0 - d / r;
      sepX += (ox / d) * falloff;
      sepZ += (oz / d) * falloff;
    }

    double desiredX = seekX + sepX * GameConfig.separationWeight;
    double desiredZ = seekZ + sepZ * GameConfig.separationWeight;
    _applyObstacleAvoidance(w, desiredX, desiredZ);
  }

  // ------------------------------------------------------------------
  // Sniper: mantém banda de distância e orbita.
  // ------------------------------------------------------------------
  void _steerSniper(GameWorld w, double dx, double dz, double dist) {
    final double minR = GameConfig.sniperPrefMinRange;
    final double maxR = GameConfig.sniperPrefMaxRange;
    double radial = 0;
    if (dist < minR) {
      radial = -1.0; // recuar
    } else if (dist > maxR) {
      radial = 1.0; // aproximar
    }
    // Orbita perpendicular ao alvo.
    final double perpX = -dz * orbitSign;
    final double perpZ = dx * orbitSign;
    double desiredX = dx * radial * 1.2 + perpX * 0.9;
    double desiredZ = dz * radial * 1.2 + perpZ * 0.9;
    _applyObstacleAvoidance(w, desiredX, desiredZ);
  }

  // ------------------------------------------------------------------
  // Whiskers em 0° / ±40° escolhem a direção mais livre (zero alocação).
  // ------------------------------------------------------------------
  void _applyObstacleAvoidance(GameWorld w, double desiredX, double desiredZ) {
    final double len = Mathx.sqrtD(desiredX * desiredX + desiredZ * desiredZ);
    if (len < Mathx.epsilon) {
      steerX = 0;
      steerZ = 0;
      return;
    }
    final double dx = desiredX / len;
    final double dz = desiredZ / len;
    final double L = GameConfig.whiskerLength;
    final double dStraight =
        w.physics.raycastXZ(body.x, body.z, dx, dz, L, 0.8);
    if (dStraight >= L - 0.01) {
      steerX = dx;
      steerZ = dz;
      return;
    }
    // +40°
    Mathx.rotate2d(dx, dz, GameConfig.whisker40Cos, GameConfig.whisker40Sin, _probeLeft);
    final double dLeft = w.physics
        .raycastXZ(body.x, body.z, _probeLeft[0], _probeLeft[1], L, 0.8);
    // −40°
    Mathx.rotate2d(dx, dz, GameConfig.whisker40Cos, -GameConfig.whisker40Sin, _probeRight);
    final double dRight = w.physics
        .raycastXZ(body.x, body.z, _probeRight[0], _probeRight[1], L, 0.8);

    if (dLeft >= L - 0.01 && dLeft >= dRight) {
      steerX = _probeLeft[0];
      steerZ = _probeLeft[1];
    } else if (dRight >= L - 0.01) {
      steerX = _probeRight[0];
      steerZ = _probeRight[1];
    } else if (dLeft > dStraight || dRight > dStraight) {
      // Melhor lado disponível, mantendo um pouco da direção original.
      if (dLeft >= dRight) {
        steerX = dx * 0.4 + _probeLeft[0] * 0.6;
        steerZ = dz * 0.4 + _probeLeft[1] * 0.6;
      } else {
        steerX = dx * 0.4 + _probeRight[0] * 0.6;
        steerZ = dz * 0.4 + _probeRight[1] * 0.6;
      }
      final double l2 = Mathx.sqrtD(steerX * steerX + steerZ * steerZ);
      if (l2 > Mathx.epsilon) {
        steerX /= l2;
        steerZ /= l2;
      }
    } else {
      // Totalmente bloqueado: inverte suavemente.
      steerX = -dx * 0.5;
      steerZ = -dz * 0.5;
    }
  }

  // ------------------------------------------------------------------
  // Windup: telegrafia do golpe / mira do sniper.
  // ------------------------------------------------------------------
  void _tickWindup(GameWorld w, double dt) {
    stateTime += dt;
    body.vx = 0;
    body.vz = 0;

    final double px = w.player.x;
    final double pz = w.player.z;

    if (kind == EnemyKind.grunt) {
      // Face acompanha o jogador durante os primeiros 60% do windup.
      if (stateTime < windupDuration * 0.6) {
        double dx = px - body.x;
        double dz = pz - body.z;
        final double len = Mathx.sqrtD(dx * dx + dz * dz);
        if (len > Mathx.epsilon) {
          faceX = dx / len;
          faceZ = dz / len;
        }
      }
      if (stateTime >= windupDuration) {
        setState(StAttackActive.instance);
        w.strikeCounter++;
        activeStrikeId = w.strikeCounter;
      }
      return;
    }

    // Sniper: linha de mira segue o jogador até a fração de lock.
    final double lockTime =
        windupDuration * GameConfig.sniperAimLockFraction;
    if (stateTime < lockTime) {
      double dx = px - body.x;
      double dz = pz - body.z;
      final double len = Mathx.sqrtD(dx * dx + dz * dz);
      if (len > Mathx.epsilon) {
        faceX = dx / len;
        faceZ = dz / len;
      }
    }
    if (stateTime >= windupDuration) {
      setState(StAttackActive.instance);
    }
  }

  // ------------------------------------------------------------------
  // Active: hitbox do grunt / disparo do sniper.
  // ------------------------------------------------------------------
  void _tickActive(GameWorld w, double dt) {
    stateTime += dt;
    body.vx = 0;
    body.vz = 0;

    if (kind == EnemyKind.grunt) {
      Combat.enemyMeleeSweep(w, this, attackRange, attackArcCos,
          attackDamage, attackKnock, activeStrikeId);
    } else if (stateTime <= dt * 1.5) {
      // Dispara o projétil no primeiro tick da janela ativa.
      w.projectiles.spawn(
        body.x + faceX * 0.5,
        GameConfig.sniperProjectileHeight,
        body.z + faceZ * 0.5,
        faceX,
        faceZ,
        GameConfig.sniperProjectileSpeed,
        attackDamage,
        w.tickCount,
      );
      w.fx.spawn(FxType.shotFlash, body.x + faceX * 0.6, 1.0,
          body.z + faceZ * 0.6, 0.18, 0, 0, 1.0);
      w.events.push(EvType.shotFired, body.x, body.y, body.z, 1);
    }

    if (stateTime >= activeDuration) {
      attackTimer = attackCooldown;
      setState(StMove.instance);
    }
  }
}

/// Pool de inimigos com capacidade fixa (zero alocação em combate).
final class EnemyPool {
  final List<Enemy> items;

  EnemyPool()
      : items = List<Enemy>.generate(
          GameConfig.enemyPoolSize,
          (int i) => Enemy()..id = i,
          growable: false,
        );

  Enemy? spawn(EnemyKind kind, double x, double z, int floor) {
    for (int i = 0; i < items.length; i++) {
      final Enemy e = items[i];
      if (e.active) continue;
      e.spawnAs(kind, x, z, floor);
      return e;
    }
    return null;
  }

  int get aliveCount {
    int count = 0;
    for (int i = 0; i < items.length; i++) {
      final Enemy e = items[i];
      if (e.active && e.state != StDead.instance) count++;
    }
    return count;
  }

  void deactivateAll() {
    for (int i = 0; i < items.length; i++) {
      items[i].deactivate();
    }
  }
}
