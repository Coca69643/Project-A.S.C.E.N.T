// Project A.S.C.E.N.T — estatísticas mutáveis do jogador.
//
// Os Drafts (cartas) aplicam modificações aqui. Tudo pré-alocado e mutável
// in-place: nenhum objeto é criado durante o combate.
library;

import 'package:project_ascent/game/sim/upgrades.dart';

final class PlayerStats {
  double moveSpeed = 4.6;
  double attackSpeed = 1.0; // multiplicador (>1 = golpes mais rápidos)
  double damageMultiplier = 1.0;
  double critChance = 0.05;
  double critMultiplier = 1.6;
  double dashCooldown = 1.4;
  double aoeCooldown = 8.0;
  double aoeRadius = 3.4;
  int maxHp = 100;
  double lifesteal = 0.0;
  double knockbackMultiplier = 1.0;

  void reset() {
    moveSpeed = 4.6;
    attackSpeed = 1.0;
    damageMultiplier = 1.0;
    critChance = 0.05;
    critMultiplier = 1.6;
    dashCooldown = 1.4;
    aoeCooldown = 8.0;
    aoeRadius = 3.4;
    maxHp = 100;
    lifesteal = 0.0;
    knockbackMultiplier = 1.0;
  }

  /// Aplica o efeito de uma carta do Draft (switch selado por id).
  void apply(UpgradeDef def) {
    switch (def.id) {
      case UpgradeId.attackSpeed:
        attackSpeed += 0.20;
      case UpgradeId.damage:
        damageMultiplier += 0.15;
      case UpgradeId.moveSpeed:
        moveSpeed += 0.55;
      case UpgradeId.maxHp:
        maxHp += 25;
      case UpgradeId.heal:
        // A cura é aplicada pelo chamador (precisa do HP atual).
        break;
      case UpgradeId.critChance:
        critChance += 0.10;
        if (critChance > 0.85) critChance = 0.85;
      case UpgradeId.critDamage:
        critMultiplier += 0.40;
      case UpgradeId.dashCooldown:
        dashCooldown *= 0.70;
        if (dashCooldown < 0.45) dashCooldown = 0.45;
      case UpgradeId.aoeCooldown:
        aoeCooldown *= 0.75;
        if (aoeCooldown < 2.0) aoeCooldown = 2.0;
      case UpgradeId.lifesteal:
        lifesteal += 0.04;
        if (lifesteal > 0.25) lifesteal = 0.25;
      case UpgradeId.aoeRadius:
        aoeRadius *= 1.25;
        if (aoeRadius > 7.0) aoeRadius = 7.0;
      case UpgradeId.knockback:
        knockbackMultiplier += 0.35;
    }
  }
}
