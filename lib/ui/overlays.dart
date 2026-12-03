// Project A.S.C.E.N.T — overlays de estado: tela inicial, CardDraft
// (3 cartas roguelike), GameOver e Vitória. Reconstruídos apenas quando a
// FSM da run muda (ListenableBuilder no RunMachine).
library;

import 'package:flutter/material.dart';

import 'package:project_ascent/game/sim/run.dart';
import 'package:project_ascent/game/sim/upgrades.dart';
import 'package:project_ascent/game/sim/world.dart';

final class Overlays extends StatelessWidget {
  const Overlays({super.key, required this.world});

  final GameWorld world;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: world.run,
      builder: (BuildContext context, Widget? _) {
        switch (world.run.state) {
          case GsBoot():
            return BootOverlay(onStart: world.startGame);
          case GsCardDraft():
            return DraftOverlay(world: world);
          case GsGameOver():
            return ResultOverlay(
              world: world,
              victory: false,
            );
          case GsVictory():
            return ResultOverlay(
              world: world,
              victory: true,
            );
          case GsFloorIntro():
          case GsCombat():
            return const SizedBox.shrink();
        }
      },
    );
  }
}

// ---------------------------------------------------------------------
// Tela inicial
// ---------------------------------------------------------------------
final class BootOverlay extends StatelessWidget {
  const BootOverlay({super.key, required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onStart,
      child: Container(
        color: const Color(0xF20B0F14),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.trending_up, size: 64, color: Color(0xFF62E8DC)),
            const SizedBox(height: 12),
            const Text(
              'PROJECT A.S.C.E.N.T',
              style: TextStyle(
                color: Color(0xFFE8F2F8),
                fontSize: 34,
                fontWeight: FontWeight.w900,
                letterSpacing: 6,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Action Roguelike Dungeon Crawler — suba a torre andar por andar',
              style: TextStyle(
                color: Color(0x99D8E4EC),
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 28),
            const Text(
              'TOQUE PARA COMEÇAR',
              style: TextStyle(
                color: Color(0xFFFFD166),
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: 3,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Joystick esquerdo para mover · Ataque combo · AoE · Dash com i-frames',
              style: TextStyle(color: Color(0x66D8E4EC), fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// CardDraft — 3 cartas de melhoria ao limpar o andar
// ---------------------------------------------------------------------
final class DraftOverlay extends StatelessWidget {
  const DraftOverlay({super.key, required this.world});

  final GameWorld world;

  @override
  Widget build(BuildContext context) {
    final List<UpgradeDef?> choices = world.run.draftChoices;
    return Container(
      color: const Color(0xB30B0F14),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Text(
            'ANDAR CONQUISTADO',
            style: TextStyle(
              color: Color(0xFF62E8DC),
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'ESCOLHA UMA MELHORIA',
            style: TextStyle(
              color: Color(0xCCD8E4EC),
              fontSize: 13,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              _DraftCard(def: choices[0], onTap: () => world.confirmDraft(0)),
              const SizedBox(width: 18),
              _DraftCard(def: choices[1], onTap: () => world.confirmDraft(1)),
              const SizedBox(width: 18),
              _DraftCard(def: choices[2], onTap: () => world.confirmDraft(2)),
            ],
          ),
        ],
      ),
    );
  }
}

final class _DraftCard extends StatelessWidget {
  const _DraftCard({required this.def, required this.onTap});

  final UpgradeDef? def;
  final VoidCallback onTap;

  Color get _baseColor {
    switch (def?.rarity) {
      case UpgradeRarity.epic:
        return const Color(0xFFFFD166);
      case UpgradeRarity.rare:
        return const Color(0xFF9E6BE0);
      case UpgradeRarity.common:
      default:
        return const Color(0xFF62E8DC);
    }
  }

  String get _rarityLabel {
    switch (def?.rarity) {
      case UpgradeRarity.epic:
        return 'ÉPICA';
      case UpgradeRarity.rare:
        return 'RARA';
      case UpgradeRarity.common:
      default:
        return 'COMUM';
    }
  }

  IconData get _icon {
    switch (def?.id) {
      case UpgradeId.attackSpeed:
        return Icons.speed;
      case UpgradeId.damage:
        return Icons.bolt;
      case UpgradeId.moveSpeed:
        return Icons.directions_run;
      case UpgradeId.maxHp:
        return Icons.favorite;
      case UpgradeId.heal:
        return Icons.healing;
      case UpgradeId.critChance:
        return Icons.gps_fixed;
      case UpgradeId.critDamage:
        return Icons.dangerous;
      case UpgradeId.dashCooldown:
        return Icons.timer;
      case UpgradeId.aoeCooldown:
        return Icons.radio_button_checked;
      case UpgradeId.aoeRadius:
        return Icons.waves;
      case UpgradeId.knockback:
        return Icons.sports_mma;
      case UpgradeId.lifesteal:
      default:
        return Icons.water_drop;
    }
  }

  @override
  Widget build(BuildContext context) {
    final UpgradeDef? d = def;
    if (d == null) {
      return const SizedBox(width: 150, height: 210);
    }
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 150,
        height: 210,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              _baseColor.withValues(alpha: 0.22),
              const Color(0xFF10141B).withValues(alpha: 0.92),
            ],
          ),
          border: Border.all(color: _baseColor, width: 2),
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              _rarityLabel,
              style: TextStyle(
                color: _baseColor,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 10),
            Icon(_icon, size: 44, color: _baseColor),
            const SizedBox(height: 12),
            Text(
              d.title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFE8F2F8),
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              d.description,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xAAD8E4EC),
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// GameOver / Vitória
// ---------------------------------------------------------------------
final class ResultOverlay extends StatelessWidget {
  const ResultOverlay({super.key, required this.world, required this.victory});

  final GameWorld world;
  final bool victory;

  @override
  Widget build(BuildContext context) {
    final RunStats stats = world.run.stats;
    final Color accent =
        victory ? const Color(0xFFFFD166) : const Color(0xFFFF5A4E);
    return Container(
      color: const Color(0xD90B0F14),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            victory ? 'TORRE CONQUISTADA!' : 'VOCÊ CAIU',
            style: TextStyle(
              color: accent,
              fontSize: 30,
              fontWeight: FontWeight.w900,
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            victory
                ? 'O topo da torre é seu.'
                : 'A torre venceu esta vez. Suba de novo.',
            style: const TextStyle(color: Color(0x99D8E4EC), fontSize: 13),
          ),
          const SizedBox(height: 22),
          _statRow('ANDARES CONQUISTADOS', '${stats.floorsCleared}'),
          _statRow('INIMIGOS DERROTADOS', '${stats.kills}'),
          _statRow('DANO CAUSADO', '${stats.damageDealt}'),
          _statRow('DANO SOFRIDO', '${stats.damageTaken}'),
          _statRow(
              'TEMPO EM COMBATE', '${stats.timeInCombat.toStringAsFixed(1)}s'),
          const SizedBox(height: 26),
          Listener(
            onPointerDown: (PointerDownEvent _) => world.startGame(),
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 34, vertical: 14),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.16),
                border: Border.all(color: accent, width: 2),
                borderRadius: BorderRadius.circular(30),
              ),
              child: Text(
                victory ? 'SUBIR NOVAMENTE' : 'TENTAR DE NOVO',
                style: TextStyle(
                  color: accent,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 210,
            child: Text(
              label,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Color(0x99D8E4EC),
                fontSize: 12,
                letterSpacing: 1,
              ),
            ),
          ),
          const SizedBox(width: 14),
          SizedBox(
            width: 120,
            child: Text(
              value,
              style: const TextStyle(
                color: Color(0xFFE8F2F8),
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
