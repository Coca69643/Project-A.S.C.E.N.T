// Testes de combate: arco de melee, strikeId anti multi-hit, crítico,
// i-frames, knockback, lifesteal e AoE.
import 'package:flutter_test/flutter_test.dart';

import 'package:project_ascent/game/sim/combat.dart';
import 'package:project_ascent/game/sim/config.dart';
import 'package:project_ascent/game/sim/enemy.dart';
import 'package:project_ascent/game/sim/entities.dart';
import 'package:project_ascent/game/sim/run.dart';
import 'package:project_ascent/game/sim/world.dart';

void main() {
  late GameWorld w;

  setUp(() {
    w = GameWorld(seed: 42);
    w.startGame();
    w.run.enter(GsCombat.instance);
  });

  void placePlayerAt(double x, double z) {
    w.player.body.x = x;
    w.player.body.z = z;
    w.player.body.y = 0;
  }

  Enemy spawnAt(EnemyKind kind, double x, double z) {
    final Enemy e = w.enemies.spawn(kind, x, z, 1)!;
    e.body.x = x;
    e.body.z = z;
    e.body.y = 0;
    e.lastStrikeId = 0;
    return e;
  }

  group('Melee em arco', () {
    test('acerta inimigo à frente dentro do alcance', () {
      final Enemy e = spawnAt(EnemyKind.grunt, 13, 11);
      placePlayerAt(11, 11);
      w.player.faceX = 1;
      w.player.faceZ = 0;
      final int hp0 = e.hp;
      Combat.playerMeleeSweep(w, GameConfig.combo3Range,
          GameConfig.combo3ArcCos, GameConfig.combo3Damage, 10, 1, false);
      expect(e.hp, lessThan(hp0));
      expect(e.lastStrikeId, 1);
      expect(e.body.kx, greaterThan(0));
    });

    test('mesmo strikeId não aplica dano duas vezes', () {
      final Enemy e = spawnAt(EnemyKind.grunt, 13, 11);
      placePlayerAt(11, 11);
      w.player.faceX = 1;
      w.player.faceZ = 0;
      w.player.stats.critChance = 0;
      Combat.playerMeleeSweep(w, 3, 0.2, 10, 5, 7, false);
      final int hp1 = e.hp;
      Combat.playerMeleeSweep(w, 3, 0.2, 10, 5, 7, false);
      expect(e.hp, hp1);
    });

    test('inimigo atrás do facing não é atingido', () {
      final Enemy e = spawnAt(EnemyKind.grunt, 9.5, 11);
      placePlayerAt(11, 11);
      w.player.faceX = 1;
      w.player.faceZ = 0;
      final int hp0 = e.hp;
      Combat.playerMeleeSweep(w, 3, 0.2, 10, 5, 9, false);
      expect(e.hp, hp0);
    });

    test('fora do alcance não é atingido', () {
      final Enemy e = spawnAt(EnemyKind.grunt, 20, 11);
      placePlayerAt(11, 11);
      w.player.faceX = 1;
      w.player.faceZ = 0;
      final int hp0 = e.hp;
      Combat.playerMeleeSweep(w, 3, 0.2, 10, 5, 11, false);
      expect(e.hp, hp0);
    });
  });

  group('Crítico', () {
    test('critChance 0 nunca critica; 1 sempre critica', () {
      final Enemy e = spawnAt(EnemyKind.grunt, 13, 11);
      placePlayerAt(11, 11);
      w.player.faceX = 1;
      w.player.faceZ = 0;
      w.player.stats.damageMultiplier = 1.0;

      w.player.stats.critChance = 0;
      final int hp0 = e.hp;
      Combat.playerMeleeSweep(w, 3, 0.2, GameConfig.combo1Damage, 5, 1, false);
      final int dealtNormal = hp0 - e.hp;
      expect(dealtNormal, (GameConfig.combo1Damage + 0.5).floor());

      e.hp = e.maxHp;
      e.lastStrikeId = 0;
      w.player.stats.critChance = 1;
      final int hp1 = e.hp;
      Combat.playerMeleeSweep(w, 3, 0.2, GameConfig.combo1Damage, 5, 2, false);
      final int dealtCrit = hp1 - e.hp;
      expect(
        dealtCrit,
        (GameConfig.combo1Damage * w.player.stats.critMultiplier + 0.5)
            .floor(),
      );
      expect(dealtCrit, greaterThan(dealtNormal));
    });
  });

  group('Defesa do jogador', () {
    test('i-frames (misericórdia pós-hit) bloqueiam dano', () {
      w.player.invulnerableTimer = 1.0;
      final int hp0 = w.player.hp;
      expect(Combat.applyDamageToPlayer(w, 20, 1, 0), isFalse);
      expect(w.player.hp, hp0);
    });

    test('dash concede i-frames', () {
      w.player.setState(StDash.instance);
      final int hp0 = w.player.hp;
      expect(Combat.applyDamageToPlayer(w, 20, 1, 0), isFalse);
      expect(w.player.hp, hp0);
    });

    test('dano aplicado reduz hp, gera knockback e misericórdia', () {
      final int hp0 = w.player.hp;
      expect(Combat.applyDamageToPlayer(w, 20, 2, 0), isTrue);
      expect(w.player.hp, hp0 - 20);
      expect(w.player.body.kx, greaterThan(0));
      expect(w.player.invulnerableTimer, greaterThan(0));
      expect(w.run.stats.damageTaken, 20);
    });
  });

  group('Lifesteal e morte', () {
    test('lifesteal cura o jogador', () {
      w.player.stats.lifesteal = 0.5;
      w.player.hp = 50;
      w.player.stats.critChance = 0;
      spawnAt(EnemyKind.grunt, 13, 11);
      placePlayerAt(11, 11);
      w.player.faceX = 1;
      w.player.faceZ = 0;
      Combat.playerMeleeSweep(w, 3, 0.2, 20, 5, 3, false);
      expect(w.player.hp, greaterThan(50));
      expect(w.player.hp, lessThanOrEqualTo(w.player.maxHp));
    });

    test('hp <= 0 mata o inimigo e conta o kill', () {
      final Enemy e = spawnAt(EnemyKind.grunt, 13, 11);
      final int kills0 = w.run.stats.kills;
      Combat.applyDamageToEnemy(w, e, 9999, 0, 0);
      expect(identical(e.state, StDead.instance), isTrue);
      expect(w.run.stats.kills, kills0 + 1);
    });

    test('dano causado é contabilizado', () {
      final Enemy e = spawnAt(EnemyKind.grunt, 13, 11);
      w.player.stats.critChance = 0;
      final int dealt0 = w.run.stats.damageDealt;
      Combat.applyDamageToEnemy(w, e, 10, 0, 0);
      expect(w.run.stats.damageDealt, dealt0 + 10);
    });
  });

  group('AoE', () {
    test('atinge todos no raio independente do facing', () {
      final Enemy a = spawnAt(EnemyKind.grunt, 13, 11);
      final Enemy b = spawnAt(EnemyKind.sniper, 9, 13);
      placePlayerAt(11, 11);
      w.player.faceX = 1;
      w.player.faceZ = 0;
      w.player.stats.critChance = 0;
      final int hpA = a.hp;
      final int hpB = b.hp;
      Combat.playerAoeBlast(w, 11, 11, 4, 20, 8, 5);
      expect(a.hp, lessThan(hpA));
      expect(b.hp, lessThan(hpB));
    });

    test('fora do raio não é atingido', () {
      final Enemy a = spawnAt(EnemyKind.grunt, 20, 11);
      placePlayerAt(11, 11);
      final int hpA = a.hp;
      Combat.playerAoeBlast(w, 11, 11, 4, 20, 8, 5);
      expect(a.hp, hpA);
    });
  });

  group('Golpe do inimigo', () {
    test('grunt acerta o jogador à frente', () {
      final Enemy e = spawnAt(EnemyKind.grunt, 13, 11);
      e.faceX = -1;
      e.faceZ = 0;
      placePlayerAt(11.5, 11);
      w.player.invulnerableTimer = 0;
      final int hp0 = w.player.hp;
      Combat.enemyMeleeSweep(w, e, 2.0, GameConfig.gruntArcCos, 10, 4, 21);
      expect(w.player.hp, hp0 - 10);
    });
  });
}
