// Project A.S.C.E.N.T — pool de cartas do Draft roguelike.
//
// Ao limpar um andar, o `DraftGenerator` sorteia 3 cartas distintas com
// pesos por raridade, determinísticas a partir do RNG da run.
library;

import 'package:project_ascent/game/core/mathx.dart';

enum UpgradeRarity { common, rare, epic }

enum UpgradeId {
  attackSpeed,
  damage,
  moveSpeed,
  maxHp,
  heal,
  critChance,
  critDamage,
  dashCooldown,
  aoeCooldown,
  lifesteal,
  aoeRadius,
  knockback,
}

final class UpgradeDef {
  final UpgradeId id;
  final String title;
  final String description;
  final UpgradeRarity rarity;

  const UpgradeDef(
    this.id,
    this.title,
    this.description,
    this.rarity,
  );
}

abstract final class UpgradePool {
  static const List<UpgradeDef> all = <UpgradeDef>[
    UpgradeDef(UpgradeId.attackSpeed, 'Fúria Veloz', '+20% Velocidade de Ataque', UpgradeRarity.common),
    UpgradeDef(UpgradeId.damage, 'Fio Afiado', '+15% de Dano', UpgradeRarity.common),
    UpgradeDef(UpgradeId.moveSpeed, 'Passo Leve', '+12% Velocidade de Movimento', UpgradeRarity.common),
    UpgradeDef(UpgradeId.maxHp, 'Coração de Aço', '+25 de Vida Máxima (cura o mesmo valor)', UpgradeRarity.common),
    UpgradeDef(UpgradeId.heal, 'Elixir da Torre', 'Cura 25% da Vida Máxima', UpgradeRarity.common),
    UpgradeDef(UpgradeId.knockback, 'Impacto Brutal', '+35% Repulsão nos golpes', UpgradeRarity.common),
    UpgradeDef(UpgradeId.critChance, 'Olho Preciso', '+10% de Chance de Crítico', UpgradeRarity.rare),
    UpgradeDef(UpgradeId.critDamage, 'Golpe Selvagem', '+40% de Dano Crítico', UpgradeRarity.rare),
    UpgradeDef(UpgradeId.dashCooldown, 'Sombra Dupla', 'Recarga do Dash −30%', UpgradeRarity.rare),
    UpgradeDef(UpgradeId.aoeCooldown, 'Ressonância', 'Recarga da habilidade AoE −25%', UpgradeRarity.rare),
    UpgradeDef(UpgradeId.aoeRadius, 'Onda Expansiva', '+25% Raio da habilidade AoE', UpgradeRarity.rare),
    UpgradeDef(UpgradeId.lifesteal, 'Sanguessuga', '+4% Roubo de Vida', UpgradeRarity.epic),
  ];

  static UpgradeDef byId(UpgradeId id) {
    for (int i = 0; i < all.length; i++) {
      if (all[i].id == id) return all[i];
    }
    return all[0];
  }
}

abstract final class DraftGenerator {
  /// Preenche [out] (tamanho ≥ 3) com 3 cartas distintas sorteadas por peso:
  /// comum 62%, rara 30%, épica 8%.
  static void roll(Rng rng, List<UpgradeDef?> out) {
    out[0] = null;
    out[1] = null;
    out[2] = null;
    for (int slot = 0; slot < 3; slot++) {
      UpgradeDef picked = UpgradePool.all[0];
      bool duplicate = false;
      for (int attempt = 0; attempt < 48; attempt++) {
        picked = _pickByRarity(rng);
        duplicate = false;
        for (int s = 0; s < slot; s++) {
          if (out[s] != null && out[s]!.id == picked.id) {
            duplicate = true;
            break;
          }
        }
        if (!duplicate) break;
      }
      out[slot] = picked;
    }
  }

  static UpgradeDef _pickByRarity(Rng rng) {
    final double rollValue = rng.nextDouble();
    UpgradeRarity rarity = UpgradeRarity.common;
    if (rollValue < 0.08) {
      rarity = UpgradeRarity.epic;
    } else if (rollValue < 0.38) {
      rarity = UpgradeRarity.rare;
    }
    // Coleta candidatos da raridade sorteada (contagem fixa, sem alocação).
    int count = 0;
    for (int i = 0; i < UpgradePool.all.length; i++) {
      if (UpgradePool.all[i].rarity == rarity) count++;
    }
    if (count == 0) {
      // Fallback: qualquer carta.
      return UpgradePool.all[rng.nextInt(UpgradePool.all.length)];
    }
    final int target = rng.nextInt(count);
    int seen = 0;
    for (int i = 0; i < UpgradePool.all.length; i++) {
      if (UpgradePool.all[i].rarity == rarity) {
        if (seen == target) return UpgradePool.all[i];
        seen++;
      }
    }
    return UpgradePool.all[0];
  }
}
