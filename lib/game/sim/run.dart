// Project A.S.C.E.N.T — FSM da run (fluxo de partida).
//
// Hierarquia selada com singletons pré-alocados: Boot → FloorIntro →
// Combat → CardDraft → (próximo andar) … → Victory | GameOver.
// Dispatch por switch com exaustividade garantida pelo compilador.
library;

import 'package:flutter/foundation.dart';

import 'package:project_ascent/game/sim/upgrades.dart';

sealed class GameState {
  const GameState();
}

final class GsBoot extends GameState {
  const GsBoot._();
  static const GsBoot instance = GsBoot._();
}

/// Drop-in dos combatentes + banner "ANDAR N" (input bloqueado).
final class GsFloorIntro extends GameState {
  const GsFloorIntro._();
  static const GsFloorIntro instance = GsFloorIntro._();
}

/// Simulação completa (player, IA, projéteis, combate).
final class GsCombat extends GameState {
  const GsCombat._();
  static const GsCombat instance = GsCombat._();
}

/// Andar limpo; aguardando a escolha de uma carta (sim pausada).
final class GsCardDraft extends GameState {
  const GsCardDraft._();
  static const GsCardDraft instance = GsCardDraft._();
}

/// Torre conquistada.
final class GsVictory extends GameState {
  const GsVictory._();
  static const GsVictory instance = GsVictory._();
}

/// Jogador derrotado.
final class GsGameOver extends GameState {
  const GsGameOver._();
  static const GsGameOver instance = GsGameOver._();
}

/// Estatísticas acumuladas da run (exibidas no GameOver/Vitória).
final class RunStats {
  int floorsCleared = 0;
  int kills = 0;
  int damageDealt = 0;
  int damageTaken = 0;
  double timeInCombat = 0;

  void reset() {
    floorsCleared = 0;
    kills = 0;
    damageDealt = 0;
    damageTaken = 0;
    timeInCombat = 0;
  }
}

final class RunMachine extends ChangeNotifier {
  GameState state = GsBoot.instance;
  double stateTime = 0;
  int floorNumber = 1;
  final RunStats stats = RunStats();

  /// 3 cartas sorteadas para o Draft atual (preenchidas ao abrir o draft).
  final List<UpgradeDef?> draftChoices =
      List<UpgradeDef?>.filled(3, null, growable: false);

  void enter(GameState s) {
    state = s;
    stateTime = 0;
    notifyListeners();
  }

  void advanceTime(double dt) {
    stateTime += dt;
  }

  void reset() {
    state = GsBoot.instance;
    stateTime = 0;
    floorNumber = 1;
    stats.reset();
    draftChoices[0] = null;
    draftChoices[1] = null;
    draftChoices[2] = null;
    notifyListeners();
  }
}
