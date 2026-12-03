// Testes do TowerFloorGenerator: invariantes, conectividade (BFS
// independente), setores completos, spawns válidos e determinismo.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:project_ascent/game/physics/masks.dart';
import 'package:project_ascent/game/physics/world.dart';
import 'package:project_ascent/game/sim/config.dart';
import 'package:project_ascent/game/sim/entities.dart';
import 'package:project_ascent/game/world/floor.dart';
import 'package:project_ascent/game/world/generator.dart';

/// BFS independente rasterizando os obstáculos sólidos (pilares/caixas).
bool isReachable(FloorLayout f) {
  final int cells = f.size.toInt();
  final Uint8List blocked = Uint8List(cells * cells);
  for (final BoxCollider b in f.colliders) {
    if (b.kindTag == ObstacleTag.pillar || b.kindTag == ObstacleTag.crate) {
      final int cx = ((b.minX + b.maxX) * 0.5).round();
      final int cz = ((b.minZ + b.maxZ) * 0.5).round();
      if (cx >= 0 && cz >= 0 && cx < cells && cz < cells) {
        blocked[cz * cells + cx] = 1;
      }
    }
  }
  final Uint8List visited = Uint8List(cells * cells);
  final List<int> queue = <int>[2 * cells + 2];
  visited[2 * cells + 2] = 1;
  int head = 0;
  while (head < queue.length) {
    final int cell = queue[head++];
    if (cell == (cells - 3) * cells + (cells - 3)) return true;
    final int cx = cell % cells;
    final int cz = cell ~/ cells;
    // Vizinhos: (-1,0) (1,0) (0,-1) (0,1) com guarda de borda.
    if (cx > 0) _visit(visited, queue, cell - 1, blocked);
    if (cx < cells - 1) _visit(visited, queue, cell + 1, blocked);
    if (cz > 0) _visit(visited, queue, cell - cells, blocked);
    if (cz < cells - 1) _visit(visited, queue, cell + cells, blocked);
  }
  return false;
}

void _visit(Uint8List visited, List<int> queue, int n, Uint8List blocked) {
  if (visited[n] == 0 && blocked[n] == 0) {
    visited[n] = 1;
    queue.add(n);
  }
}

/// Obstáculo sólido (pilar/caixa) que bloqueia totalmente a célula?
bool pointInsideSolidObstacle(FloorLayout f, double px, double pz) {
  for (final BoxCollider b in f.colliders) {
    if (b.kindTag == ObstacleTag.wall || b.kindTag == ObstacleTag.platform) {
      continue; // paredes ficam na borda; plataforma é subível
    }
    if (px >= b.minX - 0.05 &&
        px <= b.maxX + 0.05 &&
        pz >= b.minZ - 0.05 &&
        pz <= b.maxZ + 0.05) {
      return true;
    }
  }
  return false;
}

void main() {
  test('60 layouts (12 andares × 5 seeds) passam em todas as invariantes',
      () {
    for (int floor = 1; floor <= GameConfig.maxFloors; floor++) {
      for (int seed = 0; seed < 5; seed++) {
        final FloorLayout f =
            TowerFloorGenerator.generate(floor, seed * 31 + floor);

        // Obstáculos dentro da arena.
        for (final BoxCollider b in f.colliders) {
          if (b.kindTag == ObstacleTag.wall) continue;
          expect(b.minX, greaterThanOrEqualTo(-0.01),
              reason: 'floor $floor seed $seed');
          expect(b.minZ, greaterThanOrEqualTo(-0.01));
          expect(b.maxX, lessThanOrEqualTo(f.size + 0.01));
          expect(b.maxZ, lessThanOrEqualTo(f.size + 0.01));
          expect(b.minY, 0);
          expect(b.maxY, greaterThan(0));
          expect(b.mask & Masks.environment, Masks.environment);
        }

        // Spawn e portal livres de obstáculos sólidos.
        expect(
          pointInsideSolidObstacle(f, f.playerSpawnX, f.playerSpawnZ),
          isFalse,
          reason: 'spawn bloqueado floor $floor seed $seed',
        );
        expect(
          pointInsideSolidObstacle(f, f.portalX, f.portalZ),
          isFalse,
          reason: 'portal bloqueado floor $floor seed $seed',
        );

        // Conectividade spawn → portal.
        expect(isReachable(f), isTrue,
            reason: 'sem caminho floor $floor seed $seed');

        // Spawns de inimigos válidos e fora de obstáculos sólidos.
        expect(f.enemySpawns, isNotEmpty);
        for (final EnemySpawn s in f.enemySpawns) {
          expect(s.x, inInclusiveRange(0, f.size));
          expect(s.z, inInclusiveRange(0, f.size));
          expect(pointInsideSolidObstacle(f, s.x, s.z), isFalse,
              reason: 'spawn de inimigo em obstáculo floor $floor seed $seed');
          expect(s.delay, greaterThanOrEqualTo(0));
        }

        // 9 setores (3×3); todo colisor cai em pelo menos um setor.
        expect(f.sectors.length, 9);
        for (final BoxCollider b in f.colliders) {
          if (b.kindTag == ObstacleTag.wall) continue; // paredes ficam na borda
          final double cx = (b.minX + b.maxX) * 0.5;
          final double cz = (b.minZ + b.maxZ) * 0.5;
          bool inSome = false;
          for (final Sector s in f.sectors) {
            if (s.containsPoint(cx, cz)) {
              inSome = true;
              break;
            }
          }
          expect(inSome, isTrue,
              reason: 'colisor sem setor floor $floor seed $seed');
        }
        int rubbleTotal = 0;
        for (final Sector s in f.sectors) {
          rubbleTotal += s.rubble.length;
        }
        expect(rubbleTotal, greaterThan(0));
      }
    }
  });

  test('escalonamento: andares altos têm mais inimigos', () {
    final FloorLayout f1 = TowerFloorGenerator.generate(1, 99);
    final FloorLayout f9 = TowerFloorGenerator.generate(9, 99);
    expect(f9.enemySpawns.length, greaterThan(f1.enemySpawns.length));
  });

  test('grunts e snipers presentes no conjunto dos andares', () {
    bool grunt = false;
    bool sniper = false;
    for (int floor = 1; floor <= 6; floor++) {
      final FloorLayout f = TowerFloorGenerator.generate(floor, 41);
      for (final EnemySpawn s in f.enemySpawns) {
        if (s.kind == EnemyKind.grunt) grunt = true;
        if (s.kind == EnemyKind.sniper) sniper = true;
      }
    }
    expect(grunt, isTrue);
    expect(sniper, isTrue);
  });

  test('determinismo: mesma seed produz layout idêntico', () {
    final FloorLayout a = TowerFloorGenerator.generate(5, 12345);
    final FloorLayout b = TowerFloorGenerator.generate(5, 12345);
    expect(a.colliders.length, b.colliders.length);
    for (int i = 0; i < a.colliders.length; i++) {
      expect(a.colliders[i].minX, b.colliders[i].minX);
      expect(a.colliders[i].maxY, b.colliders[i].maxY);
      expect(a.colliders[i].kindTag, b.colliders[i].kindTag);
    }
    expect(a.enemySpawns.length, b.enemySpawns.length);
    for (int i = 0; i < a.enemySpawns.length; i++) {
      expect(a.enemySpawns[i].x, b.enemySpawns[i].x);
      expect(a.enemySpawns[i].z, b.enemySpawns[i].z);
      expect(a.enemySpawns[i].kind, b.enemySpawns[i].kind);
    }
  });
}
