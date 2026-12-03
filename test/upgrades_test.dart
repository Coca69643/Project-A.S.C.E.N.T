// Testes de upgrade: catálogo, sorteador determinístico com 3 cartas
// distintas, distribution de raridade 8/30/62 e aplicação em PlayerStats.
import 'package:flutter_test/flutter_test.dart';

import 'package:project_ascent/game/core/mathx.dart';
import 'package:project_ascent/game/sim/stats.dart';
import 'package:project_ascent/game/sim/upgrades.dart';

List<UpgradeDef> rollWith(int seed) {
  final List<UpgradeDef?> out = List<UpgradeDef?>.filled(3, null);
  DraftGenerator.roll(Rng(seed), out);
  return <UpgradeDef>[
    out[0]!,
    out[1]!,
    out[2]!,
  ];
}

bool statsChanged(PlayerStats a, PlayerStats b) {
  return a.moveSpeed != b.moveSpeed ||
      a.attackSpeed != b.attackSpeed ||
      a.damageMultiplier != b.damageMultiplier ||
      a.critChance != b.critChance ||
      a.critMultiplier != b.critMultiplier ||
      a.dashCooldown != b.dashCooldown ||
      a.aoeCooldown != b.aoeCooldown ||
      a.aoeRadius != b.aoeRadius ||
      a.maxHp != b.maxHp ||
      a.lifesteal != b.lifesteal ||
      a.knockbackMultiplier != b.knockbackMultiplier;
}

void main() {
  group('Catálogo (UpgradePool.all)', () {
    test('12 cartas com ids únicos', () {
      expect(UpgradePool.all.length, 12);
      final Set<UpgradeId> ids = <UpgradeId>{};
      for (final UpgradeDef u in UpgradePool.all) {
        ids.add(u.id);
      }
      expect(ids.length, 12);
    });

    test('toda carta tem título/descrição e raridade válida', () {
      for (final UpgradeDef u in UpgradePool.all) {
        expect(u.title, isNotEmpty);
        expect(u.description, isNotEmpty);
        expect(u.rarity.index, inInclusiveRange(0, 2));
      }
    });

    test('byId devolve a carta correspondente', () {
      final UpgradeDef def = UpgradePool.byId(UpgradeId.lifesteal);
      expect(def.id, UpgradeId.lifesteal);
      expect(def.rarity, UpgradeRarity.epic);
    });

    test('distribution do catálogo: 6 comuns, 5 raras, 1 épica', () {
      int common = 0;
      int rare = 0;
      int epic = 0;
      for (final UpgradeDef u in UpgradePool.all) {
        switch (u.rarity) {
          case UpgradeRarity.common:
            common++;
          case UpgradeRarity.rare:
            rare++;
          case UpgradeRarity.epic:
            epic++;
        }
      }
      expect(common, 6);
      expect(rare, 5);
      expect(epic, 1);
    });
  });

  group('DraftGenerator.roll', () {
    test('sempre devolve 3 cartas não-nulas e distintas', () {
      for (int seed = 0; seed < 200; seed++) {
        final List<UpgradeDef> draft = rollWith(seed);
        final Set<UpgradeId> ids = <UpgradeId>{};
        for (final UpgradeDef u in draft) {
          ids.add(u.id);
        }
        expect(ids.length, 3, reason: 'seed $seed');
      }
    });

    test('determinístico com a mesma seed', () {
      final List<UpgradeDef> a = rollWith(31337);
      final List<UpgradeDef> b = rollWith(31337);
      for (int i = 0; i < 3; i++) {
        expect(a[i].id, b[i].id);
      }
    });

    test('distribution de raridade aproxima 62/30/8', () {
      int common = 0;
      int rare = 0;
      int epic = 0;
      final Rng r = Rng(2024);
      final List<UpgradeDef?> out = List<UpgradeDef?>.filled(3, null);
      for (int i = 0; i < 6000; i++) {
        DraftGenerator.roll(r, out);
        for (int s = 0; s < 3; s++) {
          switch (out[s]!.rarity) {
            case UpgradeRarity.common:
              common++;
            case UpgradeRarity.rare:
              rare++;
            case UpgradeRarity.epic:
              epic++;
          }
        }
      }
      final int total = common + rare + epic;
      expect(common / total, inInclusiveRange(0.55, 0.70));
      expect(rare / total, inInclusiveRange(0.24, 0.37));
      expect(epic / total, inInclusiveRange(0.04, 0.13));
    });
  });

  group('PlayerStats.apply — cada carta', () {
    test('todas exceto heal alteram ao menos um stat', () {
      for (final UpgradeDef u in UpgradePool.all) {
        final PlayerStats s = PlayerStats();
        final PlayerStats before = PlayerStats();
        s.apply(u);
        if (u.id == UpgradeId.heal) {
          // A cura em si é aplicada pelo chamador (precisa do HP atual).
          expect(statsChanged(before, s), isFalse,
              reason: 'heal não deveria alterar stats diretos');
        } else {
          expect(statsChanged(before, s), isTrue,
              reason: 'carta ${u.id} não alterou nenhum stat');
        }
      }
    });

    test('attackSpeed acumula +0.20 por carta', () {
      final PlayerStats s = PlayerStats();
      expect(s.attackSpeed, 1.0);
      s.apply(UpgradePool.byId(UpgradeId.attackSpeed));
      expect(s.attackSpeed, closeTo(1.20, 1e-12));
      s.apply(UpgradePool.byId(UpgradeId.attackSpeed));
      expect(s.attackSpeed, closeTo(1.40, 1e-12));
    });

    test('maxHp +25 e critChance cap 0.85', () {
      final PlayerStats s = PlayerStats();
      s.apply(UpgradePool.byId(UpgradeId.maxHp));
      expect(s.maxHp, 125);
      s.critChance = 0.80;
      s.apply(UpgradePool.byId(UpgradeId.critChance));
      expect(s.critChance, 0.85); // 0.90 → cap
    });

    test('dashCooldown ×0.70 com piso 0.45', () {
      final PlayerStats s = PlayerStats();
      s.apply(UpgradePool.byId(UpgradeId.dashCooldown));
      expect(s.dashCooldown, closeTo(1.4 * 0.70, 1e-12));
      s.dashCooldown = 0.5;
      s.apply(UpgradePool.byId(UpgradeId.dashCooldown));
      expect(s.dashCooldown, 0.45); // 0.35 → piso
    });

    test('aoeCooldown ×0.75 com piso 2.0 e aoeRadius cap 7.0', () {
      final PlayerStats s = PlayerStats();
      s.apply(UpgradePool.byId(UpgradeId.aoeCooldown));
      expect(s.aoeCooldown, closeTo(8.0 * 0.75, 1e-12));
      s.aoeCooldown = 2.2;
      s.apply(UpgradePool.byId(UpgradeId.aoeCooldown));
      expect(s.aoeCooldown, 2.0); // 1.65 → piso
      s.aoeRadius = 6.0;
      s.apply(UpgradePool.byId(UpgradeId.aoeRadius));
      expect(s.aoeRadius, 7.0); // 7.5 → cap
    });

    test('lifesteal acumula com cap 0.25; knockback +0.35', () {
      final PlayerStats s = PlayerStats();
      s.apply(UpgradePool.byId(UpgradeId.lifesteal));
      expect(s.lifesteal, closeTo(0.04, 1e-12));
      for (int i = 0; i < 10; i++) {
        s.apply(UpgradePool.byId(UpgradeId.lifesteal));
      }
      expect(s.lifesteal, 0.25);
      final PlayerStats k = PlayerStats();
      k.apply(UpgradePool.byId(UpgradeId.knockback));
      expect(k.knockbackMultiplier, closeTo(1.35, 1e-12));
    });

    test('reset devolve todos os defaults', () {
      final PlayerStats s = PlayerStats();
      s.apply(UpgradePool.byId(UpgradeId.maxHp));
      s.apply(UpgradePool.byId(UpgradeId.damage));
      s.damageMultiplier = 9.9;
      s.reset();
      expect(s.maxHp, 100);
      expect(s.damageMultiplier, 1.0);
      expect(s.attackSpeed, 1.0);
      expect(s.critChance, 0.05);
    });
  });
}
