// Project A.S.C.E.N.T — GameWorld: fachada da simulação.
//
// Possui física, RNG determinístico, pools, jogador, inimigos e a FSM da
// run. `tick()` é chamado uma vez por passo fixo (1/60 s) pelo relógio da
// camada de apresentação; a ordem de sistemas é fixa para reprodução.
library;

import 'package:project_ascent/game/core/events.dart';
import 'package:project_ascent/game/core/input.dart';
import 'package:project_ascent/game/core/mathx.dart';
import 'package:project_ascent/game/physics/masks.dart';
import 'package:project_ascent/game/physics/world.dart';
import 'package:project_ascent/game/sim/config.dart';
import 'package:project_ascent/game/sim/enemy.dart';
import 'package:project_ascent/game/sim/entities.dart';
import 'package:project_ascent/game/sim/effects.dart';
import 'package:project_ascent/game/sim/projectiles.dart';
import 'package:project_ascent/game/sim/player.dart';
import 'package:project_ascent/game/sim/run.dart';
import 'package:project_ascent/game/sim/upgrades.dart';
import 'package:project_ascent/game/world/floor.dart';
import 'package:project_ascent/game/world/generator.dart';

final class GameWorld {
  GameWorld({int seed = 20260110})
      : baseSeed = seed,
        rng = Rng(seed);

  // --- Subsistemas ---
  final PhysicsWorld physics = PhysicsWorld();
  final GameEvents events = GameEvents();
  final InputState input = InputState();
  final RunMachine run = RunMachine();
  final Player player = Player();
  final EnemyPool enemies = EnemyPool();
  final ProjectilePool projectiles = ProjectilePool();
  final FxPool fx = FxPool();
  final ParticlePool particles = ParticlePool();
  final DamageTextPool damageTexts = DamageTextPool();

  // --- Identidade determinística da run ---
  final int baseSeed;
  Rng rng;
  int runCount = 0;
  int tickCount = 0;
  int strikeCounter = 0;

  FloorLayout? floor;
  bool portalOpen = false;
  int _pendingSpawnIndex = 0;
  double _spawnClock = 0;

  /// Quantos inimigos do andar já entraram em cena (para o HUD).
  int get pendingSpawnIndex => _pendingSpawnIndex;

  /// Passo fixo da simulação (1/60 s) — usado por todos os sistemas.
  static const double dt = 1.0 / 60.0;

  bool get hasFloor => floor != null;

  FloorLayout get currentFloor {
    final FloorLayout? f = floor;
    if (f == null) {
      throw StateError('GameWorld: nenhum andar carregado.');
    }
    return f;
  }

  bool get combatActive => identical(run.state, GsCombat.instance);

  // ------------------------------------------------------------------
  // Ciclo de vida da run
  // ------------------------------------------------------------------
  void startGame() {
    runCount++;
    rng = Rng(baseSeed + runCount * 7919);
    tickCount = 0;
    strikeCounter = 0;
    portalOpen = false;
    input.release();
    events.clear();
    run.reset();
    player.resetRun();
    enemies.deactivateAll();
    projectiles.clear();
    fx.clear();
    particles.clear();
    damageTexts.clear();
    _loadFloor(1);
    run.enter(GsFloorIntro.instance);
  }

  /// Escolha de carta do Draft: aplica o upgrade e sobe para o próximo andar.
  void confirmDraft(int index) {
    if (run.state is! GsCardDraft) return;
    final UpgradeDef? def = run.draftChoices[index];
    if (def != null) {
      player.stats.apply(def);
      switch (def.id) {
        case UpgradeId.heal:
          final int heal = (player.maxHp * 0.25 + 0.5).floor();
          player.hp += heal;
          if (player.hp > player.maxHp) player.hp = player.maxHp;
        case UpgradeId.maxHp:
          // A carta de vida máxima também cura o valor ganho.
          player.hp += 25;
          if (player.hp > player.maxHp) player.hp = player.maxHp;
        default:
          break;
      }
    }
    _loadFloor(run.floorNumber + 1);
    run.enter(GsFloorIntro.instance);
  }

  void _loadFloor(int n) {
    final int floorSeed = baseSeed + runCount * 7919 + n * 104729;
    final FloorLayout layout = TowerFloorGenerator.generate(n, floorSeed);
    floor = layout;
    run.floorNumber = n;
    portalOpen = false;
    physics.rebuild(
      layout.colliders,
      -1.0,
      -1.0,
      GameConfig.arenaSize + 1.0,
      GameConfig.arenaSize + 1.0,
    );
    enemies.deactivateAll();
    projectiles.clear();
    fx.clear();
    particles.clear();
    damageTexts.clear();

    // Jogador: drop-in de cima para baixo (a gravidade customizada faz
    // o pouso com fast-fall). Upgrades persistem entre andares.
    player.resetForFloor(
      layout.playerSpawnX,
      layout.playerSpawnZ,
      player.maxHp,
      Masks.player,
      GameConfig.playerStepHeight,
    );
    player.body.y = GameConfig.spawnDropHeight;
    player.body.vy = 0;
    if (player.hp > player.maxHp) player.hp = player.maxHp;

    _pendingSpawnIndex = 0;
    _spawnClock = 0;
  }

  // ------------------------------------------------------------------
  // Um passo fixo de simulação (dispatch pela FSM da run).
  // ------------------------------------------------------------------
  void tick() {
    switch (run.state) {
      case GsBoot():
        break; // aguardando toque na tela inicial
      case GsFloorIntro():
        _tickFloorIntro();
      case GsCombat():
        _tickCombat();
      case GsCardDraft():
        break; // simulação pausada aguardando a UI
      case GsVictory():
        break;
      case GsGameOver():
        break;
    }
  }

  /// Agenda de entrada dos inimigos (drop-in escalonado). Roda na intro E
  /// no combate — andares com muitos inimigos podem exceder a intro.
  void _updateSpawnQueue() {
    final FloorLayout f = currentFloor;
    while (_pendingSpawnIndex < f.enemySpawns.length &&
        _spawnClock >= f.enemySpawns[_pendingSpawnIndex].delay) {
      final EnemySpawn s = f.enemySpawns[_pendingSpawnIndex];
      final Enemy? e = enemies.spawn(s.kind, s.x, s.z, run.floorNumber);
      if (e != null) {
        e.body.y = GameConfig.spawnDropHeight;
        e.body.vy = 0;
        e.orbitSign = rng.chance(0.5) ? 1.0 : -1.0;
      }
      _pendingSpawnIndex++;
    }
  }

  void _tickFloorIntro() {
    run.advanceTime(dt);
    _spawnClock += dt;
    _updateSpawnQueue();

    player.tick(this, dt);
    for (int i = 0; i < enemies.items.length; i++) {
      final Enemy e = enemies.items[i];
      if (e.active) e.tick(this, dt);
    }
    fx.tick(dt);
    particles.tick(dt);
    damageTexts.tick(dt);

    if (run.stateTime >= GameConfig.floorIntroDuration) {
      run.enter(GsCombat.instance);
    }
  }

  void _tickCombat() {
    tickCount++;
    run.stats.timeInCombat += dt;
    _spawnClock += dt;
    _updateSpawnQueue();
    final FloorLayout f = currentFloor;

    player.tick(this, dt);
    for (int i = 0; i < enemies.items.length; i++) {
      final Enemy e = enemies.items[i];
      if (e.active) e.tick(this, dt);
    }
    projectiles.tick(this, dt);
    fx.tick(dt);
    particles.tick(dt);
    damageTexts.tick(dt);

    // Derrota.
    if (player.hp <= 0) {
      if (player.state != StDead.instance) {
        player.setState(StDead.instance);
      }
      run.enter(GsGameOver.instance);
      return;
    }

    // Andar limpo → portal/elevador destravado.
    if (!portalOpen &&
        enemies.aliveCount == 0 &&
        _pendingSpawnIndex >= f.enemySpawns.length) {
      portalOpen = true;
      run.stats.floorsCleared = run.floorNumber;
      events.push(EvType.portalOpen, f.portalX, 0, f.portalZ, 1);
      events.push(EvType.floorClear, 0, 0, 0, 1);
    }

    // Jogador alcançou o portal → Draft ou Vitória.
    if (portalOpen) {
      final double dx = player.x - f.portalX;
      final double dz = player.z - f.portalZ;
      if (dx * dx + dz * dz <
          GameConfig.portalRadius * GameConfig.portalRadius) {
        if (run.floorNumber >= GameConfig.maxFloors) {
          run.enter(GsVictory.instance);
        } else {
          DraftGenerator.roll(rng, run.draftChoices);
          run.enter(GsCardDraft.instance);
        }
      }
    }
  }
}
