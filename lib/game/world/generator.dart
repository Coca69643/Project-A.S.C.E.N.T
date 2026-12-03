// Project A.S.C.E.N.T — gerador procedural da torre (TowerFloorGenerator).
//
// Cada andar é uma arena em grade (22×22 m) com paredes de borda, pilares,
// caixas, plataformas baixas (subíveis) e decor. Regras de colocação com
// reserva de vizinhança garantem corredores navegáveis; um BFS de validação
// confirma que spawn → portal/elevador sempre tem caminho livre.
//
// Divisão em 3×3 setores alimenta o Room Culling do renderer.
// 100% determinístico dado (floorNumber, seed).
library;

import 'dart:typed_data';

import 'package:project_ascent/game/core/mathx.dart';
import 'package:project_ascent/game/physics/masks.dart';
import 'package:project_ascent/game/physics/world.dart';
import 'package:project_ascent/game/sim/config.dart';
import 'package:project_ascent/game/sim/entities.dart';
import 'package:project_ascent/game/world/floor.dart';

abstract final class TowerFloorGenerator {
  // Células da grade de ocupação.
  static const int _cellFree = 0;
  static const int _cellObstacle = 1;
  static const int _cellProtected = 2; // spawn/portal/candidatos de inimigo
  static const int _cellReserved = 3; // vizinhança reservada / plataforma

  static const List<double> _candidateX = <double>[
    5.5, 11.0, 16.5, 11.0, 5.5, 16.5, 5.5, 16.5,
  ];
  static const List<double> _candidateZ = <double>[
    11.0, 5.5, 11.0, 16.5, 5.5, 5.5, 16.5, 16.5,
  ];

  static FloorLayout generate(int floorNumber, int seed) {
    final Rng rng = Rng(seed);
    final double size = GameConfig.arenaSize;
    final int cells = size.toInt();
    final Uint8List occ = Uint8List(cells * cells);

    // --- Zonas protegidas ---
    _markRect(occ, cells, 1, 1, 4, 4, _cellProtected); // spawn do jogador
    _markRect(occ, cells, cells - 4, cells - 4, cells - 1, cells - 1,
        _cellProtected); // portal
    for (int i = 0; i < _candidateX.length; i++) {
      final int cx = _candidateX[i].floor();
      final int cz = _candidateZ[i].floor();
      _markRect(occ, cells, cx - 1, cz - 1, cx + 1, cz + 1, _cellProtected);
    }

    // --- Colisores ---
    final List<BoxCollider> colliders = <BoxCollider>[];
    final int wallTag = ObstacleTag.wall;
    const double h = GameConfig.floorWallHeight;
    // Paredes de borda (fora da área jogável [0, size]²).
    colliders.add(_box(-1.0, -1.0, 0.0, size + 1.0, h, wallTag)); // norte
    colliders.add(_box(-1.0, size, 0.0, size + 1.0, size + 1.0, wallTag)); // sul
    colliders.add(_box(-1.0, -1.0, size, 0.0, size + 1.0, wallTag)); // oeste
    colliders.add(_box(size, -1.0, 0.0, size + 1.0, size + 1.0, wallTag)); // leste

    // --- Obstáculos com reserva de vizinhança (corredores ≥ 1 célula) ---
    final List<int> obstacleCells = <int>[]; // células com obstáculo real

    final int pillarCount =
        Mathx.clamp(8.0 + floorNumber * 0.7, 8.0, 14.0).floor();
    _placeObstacles(
      rng: rng,
      occ: occ,
      cells: cells,
      colliders: colliders,
      obstacleCells: obstacleCells,
      count: pillarCount,
      half: 0.5,
      height: GameConfig.pillarHeight,
      tag: ObstacleTag.pillar,
      reserveNeighbors: true,
    );

    final int crateCount =
        Mathx.clamp((6 + floorNumber).toDouble(), 6.0, 12.0).floor();
    _placeObstacles(
      rng: rng,
      occ: occ,
      cells: cells,
      colliders: colliders,
      obstacleCells: obstacleCells,
      count: crateCount,
      half: 0.5,
      height: GameConfig.crateHeight,
      tag: ObstacleTag.crate,
      reserveNeighbors: true,
    );

    // Plataformas baixas (subíveis via step-up) — 2×2.
    final int platformCount =
        Mathx.clamp((2 + (floorNumber / 3).floor()).toDouble(), 2.0, 4.0)
            .floor();
    _placePlatforms(
      rng,
      occ,
      cells,
      colliders,
      platformCount,
    );

    // --- Decor sem colisão (rubble) ---
    // Não gera BoxCollider, então pode ocupar qualquer célula que não
    // seja obstáculo sólido (até células reservadas/protegidas).
    final List<RubbleDecor> rubble = <RubbleDecor>[];
    for (int attempt = 0; attempt < 60 && rubble.length < 10; attempt++) {
      final double rx = rng.nextDouble() * (size - 4) + 2;
      final double rz = rng.nextDouble() * (size - 4) + 2;
      final int ci = rz.floor() * cells + rx.floor();
      if (ci < 0 || ci >= occ.length) continue;
      if (occ[ci] == _cellObstacle) continue;
      rubble.add(RubbleDecor(rx, rz, 0.18 + rng.nextDouble() * 0.22,
          rng.nextDouble() * 6.2831853));
    }

    // --- Validação de conectividade (BFS spawn → portal) ---
    final int spawnCell = 2 * cells + 2;
    final int portalCell = (cells - 3) * cells + (cells - 3);
    int guard = 0;
    while (!_isReachable(occ, cells, spawnCell, portalCell) && guard++ < 40) {
      // Segurança: remove um obstáculo aleatório e revalida.
      if (obstacleCells.isEmpty) break;
      final int pick = rng.nextInt(obstacleCells.length);
      final int cell = obstacleCells.removeAt(pick);
      occ[cell] = _cellFree;
      for (int i = 0; i < colliders.length; i++) {
        final BoxCollider b = colliders[i];
        if (b.kindTag != ObstacleTag.wall &&
            (b.minX + b.maxX) * 0.5 >= (cell % cells) &&
            (b.minX + b.maxX) * 0.5 < (cell % cells) + 1 &&
            (b.minZ + b.maxZ) * 0.5 >= cell ~/ cells &&
            (b.minZ + b.maxZ) * 0.5 < cell ~/ cells + 1) {
          colliders.removeAt(i);
          break;
        }
      }
    }

    // --- Spawns de inimigos ---
    final int gruntCount =
        Mathx.clamp((3 + (floorNumber * 0.9).floor()).toDouble(), 3.0, 9.0)
            .floor();
    final int sniperCount =
        Mathx.clamp((1 + (floorNumber * 0.6).floor()).toDouble(), 1.0, 4.0)
            .floor();
    final List<EnemySpawn> spawns = <EnemySpawn>[];
    final Int32List order = Int32List(_candidateX.length);
    for (int i = 0; i < order.length; i++) {
      order[i] = i;
    }
    // Fisher-Yates determinístico.
    for (int i = order.length - 1; i > 0; i--) {
      final int j = rng.nextInt(i + 1);
      final int tmp = order[i];
      order[i] = order[j];
      order[j] = tmp;
    }
    final int total = gruntCount + sniperCount;
    for (int i = 0; i < total; i++) {
      final int cand = order[i % order.length];
      final bool isSniper = i >= gruntCount;
      final double jitterX = i < order.length
          ? 0
          : (rng.nextDouble() - 0.5) * 1.2;
      final double jitterZ = i < order.length
          ? 0
          : (rng.nextDouble() - 0.5) * 1.2;
      spawns.add(EnemySpawn(
        isSniper ? EnemyKind.sniper : EnemyKind.grunt,
        _candidateX[cand] + jitterX,
        _candidateZ[cand] + jitterZ,
        GameConfig.spawnDelayStep + 0.12 * i,
      ));
    }

    // --- Setores 3×3 para Room/Distance Culling ---
    final List<Sector> sectors = <Sector>[];
    final double ss = size / GameConfig.sectorsPerSide;
    for (int row = 0; row < GameConfig.sectorsPerSide; row++) {
      for (int col = 0; col < GameConfig.sectorsPerSide; col++) {
        sectors.add(Sector(
          col,
          row,
          col * ss,
          row * ss,
          (col + 1) * ss,
          (row + 1) * ss,
        ));
      }
    }
    for (int i = 0; i < colliders.length; i++) {
      final BoxCollider b = colliders[i];
      final double cx = Mathx.clamp((b.minX + b.maxX) * 0.5, 0, size - 0.001);
      final double cz = Mathx.clamp((b.minZ + b.maxZ) * 0.5, 0, size - 0.001);
      for (int s = 0; s < sectors.length; s++) {
        if (sectors[s].containsPoint(cx, cz)) {
          sectors[s].boxes.add(b);
          break;
        }
      }
    }
    for (int i = 0; i < rubble.length; i++) {
      final RubbleDecor r = rubble[i];
      for (int s = 0; s < sectors.length; s++) {
        if (sectors[s].containsPoint(r.x, r.z)) {
          sectors[s].rubble.add(r);
          break;
        }
      }
    }

    return FloorLayout(
      floorNumber,
      size,
      colliders,
      sectors,
      2.5,
      2.5,
      size - 2.5,
      size - 2.5,
      spawns,
    );
  }

  static BoxCollider _box(
    double minX,
    double minZ,
    double maxX,
    double maxZ,
    double maxY,
    int tag,
  ) {
    return BoxCollider(
      minX,
      0,
      minZ,
      maxX,
      maxY,
      maxZ,
      Masks.environment,
      kindTag: tag,
    );
  }

  static void _markRect(
    Uint8List occ,
    int cells,
    int x0,
    int z0,
    int x1,
    int z1,
    int value,
  ) {
    for (int z = z0; z <= z1; z++) {
      for (int x = x0; x <= x1; x++) {
        if (x < 0 || z < 0 || x >= cells || z >= cells) continue;
        final int i = z * cells + x;
        if (occ[i] == _cellObstacle) continue; // não sobrescreve obstáculo
        occ[i] = value;
      }
    }
  }

  static bool _canPlace(Uint8List occ, int cells, int cx, int cz) {
    if (cx < 1 || cz < 1 || cx >= cells - 1 || cz >= cells - 1) return false;
    return occ[cz * cells + cx] == _cellFree;
  }

  static void _placeObstacles({
    required Rng rng,
    required Uint8List occ,
    required int cells,
    required List<BoxCollider> colliders,
    required List<int> obstacleCells,
    required int count,
    required double half,
    required double height,
    required int tag,
    required bool reserveNeighbors,
  }) {
    int placed = 0;
    for (int attempt = 0; attempt < count * 30 && placed < count; attempt++) {
      final int cx = rng.nextInt(cells - 2) + 1;
      final int cz = rng.nextInt(cells - 2) + 1;
      if (!_canPlace(occ, cells, cx, cz)) continue;
      final int idx = cz * cells + cx;
      occ[idx] = _cellObstacle;
      if (reserveNeighbors) {
        if (occ[idx - 1] == _cellFree) occ[idx - 1] = _cellReserved;
        if (occ[idx + 1] == _cellFree) occ[idx + 1] = _cellReserved;
        if (occ[idx - cells] == _cellFree) occ[idx - cells] = _cellReserved;
        if (occ[idx + cells] == _cellFree) occ[idx + cells] = _cellReserved;
      }
      obstacleCells.add(idx);
      colliders.add(_box(
        cx - half,
        cz - half,
        cx + half,
        cz + half,
        height,
        tag,
      ));
      placed++;
    }
  }

  static void _placePlatforms(
    Rng rng,
    Uint8List occ,
    int cells,
    List<BoxCollider> colliders,
    int count,
  ) {
    int placed = 0;
    for (int attempt = 0; attempt < count * 40 && placed < count; attempt++) {
      final int cx = rng.nextInt(cells - 5) + 1;
      final int cz = rng.nextInt(cells - 5) + 1;
      bool ok = true;
      for (int dz = 0; dz < 2 && ok; dz++) {
        for (int dx = 0; dx < 2 && ok; dx++) {
          if (occ[(cz + dz) * cells + (cx + dx)] != _cellFree) ok = false;
        }
      }
      if (!ok) continue;
      for (int dz = 0; dz < 2; dz++) {
        for (int dx = 0; dx < 2; dx++) {
          occ[(cz + dz) * cells + (cx + dx)] = _cellReserved;
        }
      }
      colliders.add(_box(
        cx - 0.5,
        cz - 0.5,
        cx + 1.5,
        cz + 1.5,
        GameConfig.platformHeight,
        ObstacleTag.platform,
      ));
      placed++;
    }
  }

  /// BFS 4-direções: células com obstáculo real (valor 1) bloqueiam;
  /// plataformas/reservadas/protegidas são navegáveis.
  static bool _isReachable(
    Uint8List occ,
    int cells,
    int from,
    int to,
  ) {
    final Uint8List visited = Uint8List(cells * cells);
    final Int32List queue = Int32List(cells * cells);
    int head = 0;
    int tail = 0;
    queue[tail++] = from;
    visited[from] = 1;
    while (head < tail) {
      final int cell = queue[head++];
      if (cell == to) return true;
      final int cx = cell % cells;
      final int cz = cell ~/ cells;
      if (cx > 0) {
        final int n = cell - 1;
        if (visited[n] == 0 && occ[n] != _cellObstacle) {
          visited[n] = 1;
          queue[tail++] = n;
        }
      }
      if (cx < cells - 1) {
        final int n = cell + 1;
        if (visited[n] == 0 && occ[n] != _cellObstacle) {
          visited[n] = 1;
          queue[tail++] = n;
        }
      }
      if (cz > 0) {
        final int n = cell - cells;
        if (visited[n] == 0 && occ[n] != _cellObstacle) {
          visited[n] = 1;
          queue[tail++] = n;
        }
      }
      if (cz < cells - 1) {
        final int n = cell + cells;
        if (visited[n] == 0 && occ[n] != _cellObstacle) {
          visited[n] = 1;
          queue[tail++] = n;
        }
      }
    }
    return false;
  }
}
