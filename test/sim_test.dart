// Testes de simulação de alto nível: FSM do jogo, spawn queue, pooling,
// portal/CardDraft/GameOver, stats por andar e input gating.
import 'package:flutter_test/flutter_test.dart';

import 'package:project_ascent/game/sim/combat.dart';
import 'package:project_ascent/game/sim/enemy.dart';
import 'package:project_ascent/game/sim/entities.dart';
import 'package:project_ascent/game/sim/run.dart';
import 'package:project_ascent/game/sim/world.dart';

GameWorld fresh() {
  final GameWorld w = GameWorld(seed: 7);
  w.startGame();
  return w;
}

/// Avança [n] ticks mantendo o jogador vivo (o teste fica parado; sem o
/// top-up os inimigos o matariam em esperas longas e mudariam o estado).
void runTicks(GameWorld w, int n) {
  for (int i = 0; i < n; i++) {
    w.player.hp = w.player.maxHp;
    w.tick();
  }
}

/// Mata todos os inimigos vivos (dano letal direto pelo sistema de combate).
void killAll(GameWorld w) {
  for (int i = 0; i < w.enemies.items.length; i++) {
    final Enemy e = w.enemies.items[i];
    if (e.active && e.state != StDead.instance) {
      Combat.applyDamageToEnemy(w, e, 99999, 0, 0);
    }
  }
}

/// Teleporta o jogador para o centro do portal e deixa o trigger agir.
void stepIntoPortal(GameWorld w) {
  w.player.body.x = w.currentFloor.portalX;
  w.player.body.z = w.currentFloor.portalZ;
  w.player.body.y = 0;
  w.tick();
}

void main() {
  group('RunMachine — FSM selada', () {
    test('começa em FloorIntro e vai a Combat ao expirar', () {
      final GameWorld w = fresh();
      expect(w.run.state, GsFloorIntro.instance);
      runTicks(w, 120); // intro 1.5 s (90 ticks) + folga
      expect(w.run.state, GsCombat.instance);
    });

    test('reset/enter/advanceTime comportam-se como documentado', () {
      final RunMachine r = RunMachine();
      r.reset();
      expect(r.state, GsBoot.instance);
      expect(r.stateTime, 0);
      expect(r.floorNumber, 1);
      r.enter(GsCombat.instance);
      expect(r.state, GsCombat.instance);
      r.advanceTime(0.5);
      expect(r.stateTime, closeTo(0.5, 1e-12));
      r.stats.kills = 9;
      r.reset();
      expect(r.stats.kills, 0);
      expect(r.draftChoices[0], isNull);
    });
  });

  group('Spawn queue unificada (intro + combate)', () {
    test('inimigos entram já durante a FloorIntro', () {
      final GameWorld w = fresh();
      runTicks(w, 90); // spawn delay 0.15 + 0.12*i; intro 1.5 s
      expect(w.enemies.aliveCount, greaterThan(0));
      expect(w.pendingSpawnIndex, greaterThan(0));
    });

    test('todos os spawns do andar 1 acontecem', () {
      final GameWorld w = fresh();
      runTicks(w, 600);
      expect(w.pendingSpawnIndex, w.currentFloor.enemySpawns.length);
    });
  });

  group('Portal e progressão de andar', () {
    test('matar todos abre o portal de elevador', () {
      final GameWorld w = fresh();
      runTicks(w, 600);
      expect(w.run.state, GsCombat.instance);
      killAll(w);
      w.tick();
      expect(w.portalOpen, isTrue);
      expect(w.run.stats.floorsCleared, 1);
    });

    test('entrar no portal leva a CardDraft (andar < max)', () {
      final GameWorld w = fresh();
      runTicks(w, 600);
      killAll(w);
      w.tick();
      stepIntoPortal(w);
      expect(w.run.state, GsCardDraft.instance);
      // Três cartas distintas já sorteadas.
      final Set<String> ids = <String>{
        w.run.draftChoices[0]!.id.toString(),
        w.run.draftChoices[1]!.id.toString(),
        w.run.draftChoices[2]!.id.toString(),
      };
      expect(ids.length, 3);
    });

    test('12º andar limpo leva a Victory (não a Draft)', () {
      final GameWorld w = fresh();
      for (int f = 1; f <= 12; f++) {
        runTicks(w, 240); // intro + todos os spawns do andar f
        killAll(w);
        w.tick();
        stepIntoPortal(w);
        if (f < 12) {
          expect(w.run.state, GsCardDraft.instance);
          expect(w.run.floorNumber, f);
          w.confirmDraft(0);
          expect(w.run.state, GsFloorIntro.instance);
        } else {
          expect(w.run.state, GsVictory.instance);
        }
      }
    });
  });

  group('CardDraft', () {
    test('confirmDraft aplica upgrade, sobe de andar e cura via drop-in',
        () {
      final GameWorld w = fresh();
      runTicks(w, 600);
      killAll(w);
      w.tick();
      stepIntoPortal(w);
      expect(w.run.state, GsCardDraft.instance);
      final int maxHp0 = w.player.maxHp;
      w.confirmDraft(0);
      expect(w.run.state, GsFloorIntro.instance);
      expect(w.run.floorNumber, 2);
      expect(w.player.maxHp, greaterThanOrEqualTo(maxHp0));
      expect(w.player.hp, w.player.maxHp); // drop-in cura para o máximo
      expect(w.portalOpen, isFalse);
    });
  });

  group('GameOver e reinício', () {
    test('hp <= 0 em Combat leva a GameOver', () {
      final GameWorld w = fresh();
      runTicks(w, 120);
      w.player.invulnerableTimer = 0;
      Combat.applyDamageToPlayer(w, 9999, 0, 0);
      expect(w.player.hp, 0);
      w.tick();
      expect(w.run.state, GsGameOver.instance);
    });

    test('startGame reseta run, stats, pools e jogador', () {
      final GameWorld w = fresh();
      runTicks(w, 120);
      w.run.stats.kills = 33;
      w.run.stats.damageTaken = 500;
      w.startGame();
      expect(w.player.hp, w.player.maxHp);
      expect(w.run.stats.kills, 0);
      expect(w.run.stats.damageTaken, 0);
      expect(w.run.state, GsFloorIntro.instance);
      expect(w.enemies.aliveCount, 0);
      expect(w.portalOpen, isFalse);
    });
  });

  group('Input gating por estado', () {
    test('input não move o jogador fora de Combat', () {
      final GameWorld w = fresh();
      w.input.setMove(1, 0, 0.16);
      final double x0 = w.player.body.x;
      for (int i = 0; i < 30; i++) {
        w.tick();
      }
      expect(w.player.body.x, x0);
      w.input.release();
      runTicks(w, 120);
      expect(w.run.state, GsCombat.instance);
      w.input.setMove(1, 0, 0.16);
      final double x1 = w.player.body.x;
      for (int i = 0; i < 10; i++) {
        w.player.hp = w.player.maxHp;
        w.tick();
      }
      expect(w.player.body.x, greaterThan(x1));
      w.input.release();
    });
  });

  group('Determinismo da simulação', () {
    test('mesma seed → mesma trajetória', () {
      final GameWorld a = GameWorld(seed: 99);
      final GameWorld b = GameWorld(seed: 99);
      a.startGame();
      b.startGame();
      for (int i = 0; i < 400; i++) {
        a.player.hp = a.player.maxHp;
        b.player.hp = b.player.maxHp;
        a.input.setMove(0.7, -0.7, 0.16);
        b.input.setMove(0.7, -0.7, 0.16);
        a.tick();
        b.tick();
        if (i % 90 == 0) {
          a.input.release();
          b.input.release();
        }
      }
      expect(a.player.body.x, b.player.body.x);
      expect(a.player.body.z, b.player.body.z);
      expect(a.enemies.aliveCount, b.enemies.aliveCount);
      expect(a.pendingSpawnIndex, b.pendingSpawnIndex);
    });
  });

  group('EnemyPool', () {
    test('spawn/deactivate recicla slots sem crescimento', () {
      final GameWorld w = fresh();
      expect(w.enemies.items.length, GameConfigPoolProbe.size);
      for (int i = 0; i < 200; i++) {
        final Enemy? e = w.enemies.spawn(
          i % 2 == 0 ? EnemyKind.grunt : EnemyKind.sniper,
          5.0 + (i % 10),
          5.0 + (i % 7),
          1,
        );
        expect(e, isNotNull, reason: 'pool deve reciclar slots inativos');
        e!.deactivate();
      }
      expect(w.enemies.aliveCount, 0);
    });

    test('spawn respeita HP escalado por andar', () {
      final GameWorld w = fresh();
      final Enemy? g1 = w.enemies.spawn(EnemyKind.grunt, 5, 5, 1);
      final int hp1 = g1!.hp;
      final Enemy? g9 = w.enemies.spawn(EnemyKind.grunt, 5, 5, 9);
      expect(g9!.hp, greaterThan(hp1));
    });
  });
}

/// Espelho do tamanho do pool para o teste não duplicar a constante.
class GameConfigPoolProbe {
  static const int size = 20;
}
