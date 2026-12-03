// Project A.S.C.E.N.T — jogador.
//
// FSM selada: Idle ⇄ Move ⇄ AttackWindup → AttackActive → (combo window)
// → Dash / Stagger / Dead. Combo de 3 golpes com encadeamento por janela,
// habilidade AoE com cooldown e dash com i-frames. Zero alocação por tick.
library;

import 'package:project_ascent/game/core/events.dart';
import 'package:project_ascent/game/core/mathx.dart';
import 'package:project_ascent/game/physics/masks.dart';
import 'package:project_ascent/game/sim/combat.dart';
import 'package:project_ascent/game/sim/config.dart';
import 'package:project_ascent/game/sim/effects.dart';
import 'package:project_ascent/game/sim/entities.dart';
import 'package:project_ascent/game/sim/stats.dart';
import 'package:project_ascent/game/sim/world.dart';

final class Player extends Combatant {
  final PlayerStats stats = PlayerStats();

  /// Facing como vetor unitário (sem trigonometria na simulação).
  double faceX = 0.70710678;
  double faceZ = 0.70710678;

  // --- Combo ---
  int comboIndex = 0; // próximo golpe do combo (0..2)
  double comboWindowTimer = 0;
  double recoveryTimer = 0;
  bool bufferedAttack = false;
  int currentStrikeId = 0;
  int attackKind = AttackKind.melee1;

  // --- Dash ---
  double dashCooldownTimer = 0;
  double dashDirX = 1;
  double dashDirZ = 0;

  // --- AoE ---
  double aoeCooldownTimer = 0;

  // --- Defesa ---
  double invulnerableTimer = 0;

  void resetRun() {
    stats.reset();
    faceX = 0.70710678;
    faceZ = 0.70710678;
    comboIndex = 0;
    comboWindowTimer = 0;
    recoveryTimer = 0;
    bufferedAttack = false;
    currentStrikeId = 0;
    attackKind = AttackKind.melee1;
    dashCooldownTimer = 0;
    dashDirX = 1;
    dashDirZ = 0;
    aoeCooldownTimer = 0;
    invulnerableTimer = 0;
    resetForFloor(
      0,
      0,
      GameConfig.playerBaseHp,
      Masks.player,
      GameConfig.playerStepHeight,
    );
  }

  void tick(GameWorld w, double dt) {
    if (hitFlash > 0) hitFlash -= dt;
    if (invulnerableTimer > 0) invulnerableTimer -= dt;
    if (dashCooldownTimer > 0) dashCooldownTimer -= dt;
    if (aoeCooldownTimer > 0) aoeCooldownTimer -= dt;
    if (comboWindowTimer > 0) {
      comboWindowTimer -= dt;
      if (comboWindowTimer <= 0) comboIndex = 0;
    }
    if (recoveryTimer > 0) recoveryTimer -= dt;

    switch (state) {
      case StIdle():
      case StMove():
        _tickGroundControl(w, dt);
      case StDash():
        _tickDash(w, dt);
      case StAttackWindup():
        _tickAttackWindup(w, dt);
      case StAttackActive():
        _tickAttackActive(w, dt);
      case StStagger():
        stateTime += dt;
        body.vx = 0;
        body.vz = 0;
        if (stateTime >= GameConfig.hurtInvulnerability) {
          _setMoveOrIdle(w);
        }
      case StDead():
        body.vx = 0;
        body.vz = 0;
    }

    final bool wasGrounded = body.grounded;
    w.physics.moveBody(body, dt);
    if (body.grounded && !wasGrounded && body.lastFallSpeed < -9.0) {
      w.events.push(EvType.land, body.x, body.y, body.z, body.lastFallSpeed);
    }
  }

  // ------------------------------------------------------------------
  // Controle em Idle/Move: input analógico + pedidos de ação.
  // ------------------------------------------------------------------
  void _tickGroundControl(GameWorld w, double dt) {
    if (!w.combatActive) {
      // Durante Boot/FloorIntro o input é ignorado (drop-in cinematográfico).
      body.vx = 0;
      body.vz = 0;
      w.input.release();
      return;
    }
    final double mx = w.input.moveX;
    final double mz = w.input.moveY;
    final bool hasInput = mx != 0 || mz != 0;

    if (hasInput) {
      final double len = Mathx.sqrtD(mx * mx + mz * mz);
      if (len > Mathx.epsilon) {
        faceX = mx / len;
        faceZ = mz / len;
      }
    }

    final double speedMul =
        recoveryTimer > 0 ? GameConfig.playerAttackSlow : 1.0;
    body.vx = mx * stats.moveSpeed * speedMul;
    body.vz = mz * stats.moveSpeed * speedMul;

    _setMoveOrIdle(w);

    // Prioridade: dash > AoE > ataque.
    if (w.input.consumeDash() && dashCooldownTimer <= 0) {
      _startDash(w, hasInput, mx, mz);
      return;
    }
    if (w.input.consumeAoe() && aoeCooldownTimer <= 0 && recoveryTimer <= 0) {
      _startAttack(w, AttackKind.aoe);
      return;
    }
    final bool pressed = w.input.consumeAttack();
    final bool wantAttack = pressed || bufferedAttack;
    if (wantAttack) {
      if (recoveryTimer <= 0) {
        bufferedAttack = false;
        _startNextCombo(w);
      } else {
        // Buffer de input: encadeia o próximo golpe assim que a recovery abrir.
        bufferedAttack = true;
      }
    }
  }

  void _setMoveOrIdle(GameWorld w) {
    final EntityState target =
        (w.input.moveX != 0 || w.input.moveY != 0)
            ? StMove.instance
            : StIdle.instance;
    if (!identical(state, target)) {
      setState(target);
    }
  }

  void _startNextCombo(GameWorld w) {
    // Encadeia o combo se dentro da janela; senão reinicia do golpe 1.
    if (comboWindowTimer > 0) {
      _startAttack(w, AttackKind.melee1 + comboIndex);
    } else {
      comboIndex = 0;
      _startAttack(w, AttackKind.melee1);
    }
  }

  void _startDash(GameWorld w, bool hasInput, double mx, double mz) {
    if (hasInput) {
      final double len = Mathx.sqrtD(mx * mx + mz * mz);
      if (len > Mathx.epsilon) {
        dashDirX = mx / len;
        dashDirZ = mz / len;
      }
    } else {
      dashDirX = faceX;
      dashDirZ = faceZ;
    }
    faceX = dashDirX;
    faceZ = dashDirZ;
    setState(StDash.instance);
    invulnerableTimer = GameConfig.dashDuration + GameConfig.dashIframeBuffer;
    w.events.push(EvType.dash, body.x, body.y, body.z, 1);
  }

  void _startAttack(GameWorld w, int kind) {
    attackKind = kind;
    w.strikeCounter++;
    currentStrikeId = w.strikeCounter;
    setState(StAttackWindup.instance);
  }

  // ------------------------------------------------------------------
  // Dash com i-frames e rastro.
  // ------------------------------------------------------------------
  void _tickDash(GameWorld w, double dt) {
    stateTime += dt;
    body.vx = dashDirX * GameConfig.dashSpeed;
    body.vz = dashDirZ * GameConfig.dashSpeed;
    if (w.tickCount % 2 == 0) {
      w.fx.spawn(
        FxType.dashGhost,
        body.x,
        body.y,
        body.z,
        0.28,
        0,
        0,
        0.55,
      );
    }
    if (stateTime >= GameConfig.dashDuration) {
      dashCooldownTimer = stats.dashCooldown;
      body.vx = 0;
      body.vz = 0;
      setState(StIdle.instance);
      _setMoveOrIdle(w);
    }
  }

  // ------------------------------------------------------------------
  // Windup do golpe (telegrafia) com pequeno avanço (lunge).
  // ------------------------------------------------------------------
  void _tickAttackWindup(GameWorld w, double dt) {
    stateTime += dt;
    body.vx = faceX * GameConfig.attackLungeSpeed;
    body.vz = faceZ * GameConfig.attackLungeSpeed;
    final double windup = _windupDuration() / stats.attackSpeed;
    if (stateTime >= windup) {
      setState(StAttackActive.instance);
    }
  }

  // ------------------------------------------------------------------
  // Janela ativa: hitbox ligada a cada tick (strikeId evita multi-hit).
  // ------------------------------------------------------------------
  void _tickAttackActive(GameWorld w, double dt) {
    stateTime += dt;
    body.vx = 0;
    body.vz = 0;

    switch (attackKind) {
      case AttackKind.melee1:
        Combat.playerMeleeSweep(w, GameConfig.combo1Range, GameConfig.combo1ArcCos,
            GameConfig.combo1Damage, GameConfig.combo1Knock, currentStrikeId, false);
      case AttackKind.melee2:
        Combat.playerMeleeSweep(w, GameConfig.combo2Range, GameConfig.combo2ArcCos,
            GameConfig.combo2Damage, GameConfig.combo2Knock, currentStrikeId, false);
      case AttackKind.melee3:
        Combat.playerMeleeSweep(w, GameConfig.combo3Range, GameConfig.combo3ArcCos,
            GameConfig.combo3Damage, GameConfig.combo3Knock, currentStrikeId, true);
      case AttackKind.aoe:
        Combat.playerAoeBlast(w, body.x, body.z, stats.aoeRadius,
            GameConfig.aoeDamage, GameConfig.aoeKnock, currentStrikeId);
        w.fx.spawn(FxType.aoeRing, body.x, 0.06, body.z, 0.45, 0.5,
            stats.aoeRadius, 1.0);
        w.events.push(EvType.aoeBlast, body.x, body.y, body.z, stats.aoeRadius);
    }

    final double activeDuration = _activeDuration() / stats.attackSpeed;
    if (stateTime >= activeDuration) {
      // Fecha o golpe: recovery + janela de combo.
      recoveryTimer = _recoverDuration() / stats.attackSpeed;
      comboWindowTimer = GameConfig.comboWindowTime;
      switch (attackKind) {
        case AttackKind.melee1:
          comboIndex = 1;
        case AttackKind.melee2:
          comboIndex = 2;
        case AttackKind.melee3:
          comboIndex = 0;
        case AttackKind.aoe:
          break; // AoE não perturba a cadeia de combo
      }
      setState(StIdle.instance);
      _setMoveOrIdle(w);
    }
  }

  double _windupDuration() {
    // attackKind é int (AttackKind não é enum) — switch não exaustivo.
    switch (attackKind) {
      case AttackKind.melee2:
        return GameConfig.combo2Windup;
      case AttackKind.melee3:
        return GameConfig.combo3Windup;
      case AttackKind.aoe:
        return GameConfig.aoeWindup;
      default:
        return GameConfig.combo1Windup;
    }
  }

  double _activeDuration() {
    switch (attackKind) {
      case AttackKind.melee2:
        return GameConfig.combo2Active;
      case AttackKind.melee3:
        return GameConfig.combo3Active;
      case AttackKind.aoe:
        return GameConfig.aoeActive;
      default:
        return GameConfig.combo1Active;
    }
  }

  double _recoverDuration() {
    switch (attackKind) {
      case AttackKind.melee2:
        return GameConfig.combo2Recover;
      case AttackKind.melee3:
        return GameConfig.combo3Recover;
      case AttackKind.aoe:
        return GameConfig.aoeRecover;
      default:
        return GameConfig.combo1Recover;
    }
  }
}
