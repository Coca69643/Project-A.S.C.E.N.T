// Project A.S.C.E.N.T — estrutura de um andar da torre.
//
// Dados puros produzidos pelo `TowerFloorGenerator`: colisores, setores
// (para Room/Distance Culling), spawns, portal/elevador e decor sem colisão.
library;

import 'package:project_ascent/game/physics/world.dart';
import 'package:project_ascent/game/sim/entities.dart';

/// Marca visual/geométrica dos colisores estáticos (lida pelo renderer).
abstract final class ObstacleTag {
  static const int wall = 0;
  static const int pillar = 1;
  static const int crate = 2;
  static const int platform = 3;
}

final class EnemySpawn {
  final EnemyKind kind;
  final double x;
  final double z;
  final double delay;

  const EnemySpawn(this.kind, this.x, this.z, this.delay);
}

/// Decor puramente visual (sem colisão) — pedrinhas e detritos.
final class RubbleDecor {
  final double x;
  final double z;
  final double scale;
  final double rotation;

  const RubbleDecor(this.x, this.z, this.scale, this.rotation);
}

/// Setor espacial do andar: unidade de Room/Distance Culling. O renderer
/// embake a geometria de cada setor separadamente e descarta o setor inteiro
/// quando fica fora do frustum ou longe da câmera; a IA também usa os
/// setores para throttling.
final class Sector {
  final int col;
  final int row;
  final double minX;
  final double minZ;
  final double maxX;
  final double maxZ;
  final List<BoxCollider> boxes = <BoxCollider>[];
  final List<RubbleDecor> rubble = <RubbleDecor>[];

  Sector(
    this.col,
    this.row,
    this.minX,
    this.minZ,
    this.maxX,
    this.maxZ,
  );

  bool containsPoint(double x, double z) {
    return x >= minX && x <= maxX && z >= minZ && z <= maxZ;
  }
}

final class FloorLayout {
  final int floorNumber;
  final double size;
  final List<BoxCollider> colliders;
  final List<Sector> sectors;
  final double playerSpawnX;
  final double playerSpawnZ;
  final double portalX;
  final double portalZ;
  final List<EnemySpawn> enemySpawns;

  const FloorLayout(
    this.floorNumber,
    this.size,
    this.colliders,
    this.sectors,
    this.playerSpawnX,
    this.playerSpawnZ,
    this.portalX,
    this.portalZ,
    this.enemySpawns,
  );
}
