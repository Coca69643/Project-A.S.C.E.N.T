// Project A.S.C.E.N.T — resolução de combate.
//
// Sweeps de hitbox em arco (melee), explosão AoE e aplicação de dano com
// crítico, i-frames, knockback, lifesteal e números de dano flutuantes.
// Tudo roda dentro do passo fixo de 1/60 s — determinístico e sem alocação.
library;

import 'package:project_ascent/game/core/events.dart';
import 'package:project_ascent/game/core/mathx.dart';
import 'package:project_ascent/game/sim/config.dart';
import 'package:project_ascent/game/sim/effects.dart';
import 'package:project_ascent/game/sim/enemy.dart';
import 'package:project_ascent/game/sim/entities.dart';
import 'package:project_ascent/game/sim/player.dart';
import 'package:project_ascent/game/sim/world.dart';

abstract final class Combat {
  /// Varredura de hitbox em arco do jogador contra todos os inimigos.
  /// [arcCos] é o cosseno do meio-ângulo do arco (pré-calculado em tempo de
  /// compilação — nada de trigonometria em runtime na simulação).
  static void playerMeleeSweep(
    GameWorld w,
    double range,
    double arcCos,
    double baseDamage,
    double knock,
    int strikeId,
    bool verticalPop,
  ) {
    final Player p = w.player;
    for (int i = 0; i < w.enemies.items.length; i++) {
      final Enemy e = w.enemies.items[i];
      if (!e.active || e.state == StDead.instance) continue;
      final double dx = e.x - p.x;
      final double dz = e.z - p.z;
      final double distSq = dx * dx + dz * dz;
      final double reachSq = (range + e.body.radius) * (range + e.body.radius);
      if (distSq > reachSq) continue;
      // Direção do alvo relativa ao facing do atacante (dot em vetores unitários).
      double dirX = p.faceX;
      double dirZ = p.faceZ;
      final double len = Mathx.sqrtD(distSq);
      if (len > Mathx.epsilon) {
        dirX = dx / len;
        dirZ = dz / len;
      }
      final double dot = p.faceX * dirX + p.faceZ * dirZ;
      if (dot < arcCos) continue;
      if (e.lastStrikeId == strikeId) continue; // 1 acerto por golpe
      e.lastStrikeId = strikeId;
      applyDamageToEnemy(w, e, baseDamage, dirX * knock, dirZ * knock,
          verticalPop: verticalPop);
    }
  }

  /// Golpe de melee de um inimigo contra o jogador (arco em torno do facing).
  static void enemyMeleeSweep(
    GameWorld w,
    Enemy attacker,
    double range,
    double arcCos,
    double damage,
    double knock,
    int strikeId,
  ) {
    final Player p = w.player;
    if (p.hp <= 0) return;
    final double dx = p.x - attacker.x;
    final double dz = p.z - attacker.z;
    final double distSq = dx * dx + dz * dz;
    final double reachSq = (range + p.body.radius) * (range + p.body.radius);
    if (distSq > reachSq) return;
    double dirX = attacker.faceX;
    double dirZ = attacker.faceZ;
    final double len = Mathx.sqrtD(distSq);
    if (len > Mathx.epsilon) {
      dirX = dx / len;
      dirZ = dz / len;
    }
    final double dot = attacker.faceX * dirX + attacker.faceZ * dirZ;
    if (dot < arcCos) return;
    if (p.lastStrikeId == strikeId) return;
    p.lastStrikeId = strikeId;
    applyDamageToPlayer(w, damage, dirX * knock, dirZ * knock);
  }

  /// Explosão AoE do jogador: atinge todos os inimigos no raio, sem arco.
  static void playerAoeBlast(
    GameWorld w,
    double x,
    double z,
    double radius,
    double damage,
    double knock,
    int strikeId,
  ) {
    for (int i = 0; i < w.enemies.items.length; i++) {
      final Enemy e = w.enemies.items[i];
      if (!e.active || e.state == StDead.instance) continue;
      final double dx = e.x - x;
      final double dz = e.z - z;
      final double distSq = dx * dx + dz * dz;
      final double reachSq = (radius + e.body.radius) * (radius + e.body.radius);
      if (distSq > reachSq) continue;
      final double len = Mathx.sqrtD(distSq);
      double dirX = 0;
      double dirZ = 1;
      if (len > Mathx.epsilon) {
        dirX = dx / len;
        dirZ = dz / len;
      } else {
        dirX = w.player.faceX;
        dirZ = w.player.faceZ;
      }
      if (e.lastStrikeId == strikeId) continue;
      e.lastStrikeId = strikeId;
      applyDamageToEnemy(w, e, damage, dirX * knock, dirZ * knock);
    }
  }

  /// Aplica dano a um inimigo: rolagem de crítico, knockback, stagger,
  /// número flutuante, partículas e lifesteal. Morte transiciona para StDead.
  static void applyDamageToEnemy(
    GameWorld w,
    Enemy e,
    double baseDamage,
    double kx,
    double kz, {
    bool allowCrit = true,
    bool verticalPop = false,
  }) {
    if (e.state == StDead.instance) return;
    final Player p = w.player;
    double dmg = baseDamage * p.stats.damageMultiplier;
    bool crit = false;
    if (allowCrit && w.rng.nextDouble() < p.stats.critChance) {
      crit = true;
      dmg *= p.stats.critMultiplier;
    }
    final int amount = (dmg + 0.5).floor();
    e.hp -= amount;
    e.hitFlash = 0.12;
    final double kbMul = p.stats.knockbackMultiplier;
    e.body.addKnockback(kx * kbMul, kz * kbMul);
    if (verticalPop) {
      e.body.addVerticalPop(GameConfig.combo3VerticalPop);
    }
    w.damageTexts.spawnDamage(
      e.x,
      e.y + 1.5,
      e.z,
      amount,
      crit ? DamageColor.crit : DamageColor.normal,
    );
    w.particles.spawnBurst(
      w.rng,
      e.x,
      e.y + 0.9,
      e.z,
      crit ? 8 : 5,
      3.0,
      1.8,
      crit ? ParticleColor.sparkGold : ParticleColor.sparkWhite,
      0.09,
      0.32,
    );
    w.events.push(crit ? EvType.crit : EvType.hit, e.x, e.y, e.z, amount.toDouble());
    w.run.stats.damageDealt += amount;

    if (p.stats.lifesteal > 0 && p.hp > 0) {
      final int heal = (amount * p.stats.lifesteal + 0.5).floor();
      if (heal > 0) {
        p.hp += heal;
        if (p.hp > p.maxHp) p.hp = p.maxHp;
      }
    }

    if (e.hp <= 0) {
      killEnemy(w, e);
    } else {
      e.setState(StStagger.instance);
    }
  }

  static void killEnemy(GameWorld w, Enemy e) {
    e.hp = 0;
    e.setState(StDead.instance);
    w.run.stats.kills++;
    w.events.push(EvType.enemyDied, e.x, e.y, e.z, 1);
    w.particles.spawnBurst(
      w.rng,
      e.x,
      e.y + 0.8,
      e.z,
      14,
      4.0,
      2.4,
      e.kind == EnemyKind.sniper ? ParticleColor.portalCyan : ParticleColor.enemyRed,
      0.12,
      0.55,
    );
  }

  /// Aplica dano ao jogador. Respeita i-frames do dash e a misericórdia
  /// pós-hit. Retorna true se o dano efetivamente aterrissou.
  static bool applyDamageToPlayer(
    GameWorld w,
    double dmg,
    double kx,
    double kz,
  ) {
    final Player p = w.player;
    if (p.hp <= 0) return false;
    if (p.state == StDash.instance) return false; // i-frames do dash
    if (p.invulnerableTimer > 0) return false; // misericórdia pós-hit

    final int amount = (dmg + 0.5).floor();
    if (amount <= 0) return false;
    p.hp -= amount;
    if (p.hp <= 0) p.hp = 0;
    p.hitFlash = 0.16;
    p.invulnerableTimer = GameConfig.hurtInvulnerability;
    p.body.addKnockback(kx, kz);
    w.damageTexts.spawnDamage(
      p.x,
      p.y + 1.7,
      p.z,
      amount,
      DamageColor.playerHurt,
    );
    w.events.push(EvType.playerHurt, p.x, p.y, p.z, amount.toDouble());
    w.run.stats.damageTaken += amount;
    return true;
  }
}
