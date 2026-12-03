// Project A.S.C.E.N.T — ProceduralMeshBuilder.
//
// Gera TODA a geometria 3D por código (nenhum .glb externo):
//  * personagens low-poly (jogador, Grunt, Sniper) com paleta estilizada;
//  * bake estático do andar por setor (chão xadrez, grid, paredes, pilares,
//    caixas, plataformas, decor e pedestal do portal/elevador) com
//    iluminação Lambert pré-aplicada por face.
//
// Personagens são modelados com forward = +X local; o renderer monta a
// matriz de modelo diretamente do vetor facing (fx, fz), sem trigonometria.
library;

import 'dart:typed_data';

import 'package:project_ascent/game/physics/world.dart' show BoxCollider;
import 'package:project_ascent/game/sim/config.dart';
import 'package:project_ascent/game/world/floor.dart';
import 'package:project_ascent/render/mesh.dart';
import 'package:project_ascent/render/palette.dart';

abstract final class ProceduralMeshBuilder {
  // ------------------------------------------------------------------
  // Personagens
  // ------------------------------------------------------------------

  /// Sentinela (jogador): armadura teal com detalhes dourados e espada.
  static MeshData buildPlayer() {
    final MeshBuilder b = MeshBuilder();
    final Float64List dark = Float64List(3);
    final Float64List armor = Float64List(3);
    final Float64List gold = Float64List(3);
    final Float64List steel = Float64List(3);
    final Float64List cyan = Float64List(3);
    Palettes.unpack(0x1C2931, dark, 0);
    Palettes.unpack(0x2FA8A0, armor, 0);
    Palettes.unpack(0xEFC94C, gold, 0);
    Palettes.unpack(0xD2E4EE, steel, 0);
    Palettes.unpack(0x8CF2E4, cyan, 0);

    // Pernas e quadril
    b.addBox(-0.05, 0.28, 0.11, 0.09, 0.28, 0.09, dark[0], dark[1], dark[2]);
    b.addBox(-0.05, 0.28, -0.11, 0.09, 0.28, 0.09, dark[0], dark[1], dark[2]);
    b.addBox(-0.02, 0.62, 0, 0.17, 0.10, 0.16, dark[0], dark[1], dark[2]);
    // Torso + peitoral com faixa dourada
    b.addBox(0, 0.98, 0, 0.24, 0.26, 0.18, armor[0], armor[1], armor[2]);
    b.addBox(0.24, 1.05, 0, 0.015, 0.12, 0.05, gold[0], gold[1], gold[2]);
    // Ombros e braços
    b.addBox(-0.02, 1.18, 0.26, 0.10, 0.07, 0.10, gold[0], gold[1], gold[2]);
    b.addBox(-0.02, 1.18, -0.26, 0.10, 0.07, 0.10, gold[0], gold[1], gold[2]);
    b.addBox(0.04, 0.94, 0.27, 0.20, 0.07, 0.065, armor[0], armor[1], armor[2]);
    b.addBox(0.04, 0.94, -0.27, 0.20, 0.07, 0.065, armor[0], armor[1], armor[2]);
    // Cabeça com visor
    b.addBox(0.06, 1.42, 0, 0.15, 0.15, 0.15, dark[0], dark[1], dark[2]);
    b.addBox(0.20, 1.44, 0, 0.02, 0.045, 0.11, cyan[0], cyan[1], cyan[2]);
    // Mochila
    b.addBox(-0.20, 1.02, 0, 0.08, 0.16, 0.14, dark[0], dark[1], dark[2]);
    // Espada (mão direita, apontando para frente)
    b.addBox(0.42, 0.92, 0.30, 0.42, 0.035, 0.055, steel[0], steel[1], steel[2]);
    b.addBox(0.06, 0.92, 0.30, 0.045, 0.09, 0.08, gold[0], gold[1], gold[2]);
    b.addBox(-0.02, 0.92, 0.30, 0.05, 0.03, 0.03, dark[0], dark[1], dark[2]);
    return b.finish();
  }

  /// Grunt: bruiser enferrujado com braços de clava e olhos brilhantes.
  static MeshData buildGrunt() {
    final MeshBuilder b = MeshBuilder();
    final Float64List body = Float64List(3);
    final Float64List dark = Float64List(3);
    final Float64List eye = Float64List(3);
    Palettes.unpack(0x9F4634, body, 0);
    Palettes.unpack(0x3A211C, dark, 0);
    Palettes.unpack(0xFF7A3C, eye, 0);

    b.addBox(0, 0.24, 0.13, 0.11, 0.24, 0.10, dark[0], dark[1], dark[2]);
    b.addBox(0, 0.24, -0.13, 0.11, 0.24, 0.10, dark[0], dark[1], dark[2]);
    b.addBox(0, 0.56, 0, 0.20, 0.10, 0.18, dark[0], dark[1], dark[2]);
    b.addBox(0, 0.92, 0, 0.28, 0.26, 0.21, body[0], body[1], body[2]);
    b.addBox(0.10, 1.34, 0, 0.16, 0.14, 0.16, body[0], body[1], body[2]);
    b.addBox(0.24, 1.36, 0, 0.03, 0.04, 0.10, eye[0], eye[1], eye[2]);
    b.addBox(0.06, 0.86, 0.30, 0.24, 0.10, 0.10, body[0], body[1], body[2]);
    b.addBox(0.06, 0.86, -0.30, 0.24, 0.10, 0.10, body[0], body[1], body[2]);
    b.addBox(0.30, 0.80, 0.30, 0.08, 0.08, 0.08, dark[0], dark[1], dark[2]);
    b.addBox(0.30, 0.80, -0.30, 0.08, 0.08, 0.08, dark[0], dark[1], dark[2]);
    return b.finish();
  }

  /// Sniper: atirador esguio de ardósia com fuzil longo e mira violeta.
  static MeshData buildSniper() {
    final MeshBuilder b = MeshBuilder();
    final Float64List body = Float64List(3);
    final Float64List dark = Float64List(3);
    final Float64List accent = Float64List(3);
    final Float64List steel = Float64List(3);
    Palettes.unpack(0x66788F, body, 0);
    Palettes.unpack(0x232E3B, dark, 0);
    Palettes.unpack(0x9E6BE0, accent, 0);
    Palettes.unpack(0x333A44, steel, 0);

    b.addBox(0, 0.26, 0.09, 0.08, 0.26, 0.07, dark[0], dark[1], dark[2]);
    b.addBox(0, 0.26, -0.09, 0.08, 0.26, 0.07, dark[0], dark[1], dark[2]);
    b.addBox(0, 0.60, 0, 0.15, 0.09, 0.13, dark[0], dark[1], dark[2]);
    b.addBox(0, 0.92, 0, 0.20, 0.24, 0.15, body[0], body[1], body[2]);
    b.addBox(0.06, 1.38, 0, 0.13, 0.13, 0.13, dark[0], dark[1], dark[2]);
    b.addBox(0.17, 1.40, 0, 0.02, 0.04, 0.09, accent[0], accent[1], accent[2]);
    b.addBox(0.04, 0.98, 0.24, 0.18, 0.06, 0.05, body[0], body[1], body[2]);
    b.addBox(0.04, 0.98, -0.20, 0.18, 0.06, 0.05, body[0], body[1], body[2]);
    b.addBox(0.42, 1.00, 0.24, 0.44, 0.03, 0.04, steel[0], steel[1], steel[2]);
    b.addBox(0.30, 1.07, 0.24, 0.10, 0.03, 0.03, accent[0], accent[1], accent[2]);
    return b.finish();
  }

  // ------------------------------------------------------------------
  // Bake estático do andar (um MeshData por setor)
  // ------------------------------------------------------------------

  /// Baka (bake) a geometria estática do andar setor por setor.
  /// A iluminação é pré-aplicada por face; névoa é aplicada por frame.
  static List<MeshData> bakeWorld(FloorLayout floor, FloorPalette pal) {
    final List<MeshData> out = <MeshData>[];
    final Float64List cA = Float64List(3);
    final Float64List cB = Float64List(3);
    final Float64List cGrid = Float64List(3);
    final Float64List cWall = Float64List(3);
    final Float64List cWallTop = Float64List(3);
    final Float64List cPillar = Float64List(3);
    final Float64List cCrate = Float64List(3);
    final Float64List cCrateTop = Float64List(3);
    final Float64List cPlat = Float64List(3);
    final Float64List cPlatTop = Float64List(3);
    final Float64List cRubble = Float64List(3);
    final Float64List cPad = Float64List(3);
    Palettes.unpack(pal.floorA, cA, 0);
    Palettes.unpack(pal.floorB, cB, 0);
    Palettes.unpack(pal.grid, cGrid, 0);
    Palettes.unpack(pal.wall, cWall, 0);
    Palettes.unpack(pal.wallTop, cWallTop, 0);
    Palettes.unpack(pal.pillar, cPillar, 0);
    Palettes.unpack(pal.crate, cCrate, 0);
    Palettes.unpack(pal.crateTop, cCrateTop, 0);
    Palettes.unpack(pal.platform, cPlat, 0);
    Palettes.unpack(pal.platformTop, cPlatTop, 0);
    Palettes.unpack(pal.rubble, cRubble, 0);
    Palettes.unpack(0x1A2027, cPad, 0);

    final double size = floor.size;

    for (int si = 0; si < floor.sectors.length; si++) {
      final Sector sector = floor.sectors[si];
      final MeshBuilder b = MeshBuilder();
      final double x0 = sector.minX;
      final double x1 = sector.maxX;
      final double z0 = sector.minZ;
      final double z1 = sector.maxZ;

      // --- Piso xadrez (recortado aos limites do setor) ---
      int tx = x0.floor();
      while (tx < x1) {
        int tz = z0.floor();
        while (tz < z1) {
          final double qx0 = tx > x0 ? tx.toDouble() : x0;
          final double qx1 = (tx + 1) < x1 ? (tx + 1).toDouble() : x1;
          final double qz0 = tz > z0 ? tz.toDouble() : z0;
          final double qz1 = (tz + 1) < z1 ? (tz + 1).toDouble() : z1;
          final Float64List c = ((tx + tz) % 2 == 0) ? cA : cB;
          b.addQuad(
            qx0, 0, qz0,
            qx0, 0, qz1,
            qx1, 0, qz1,
            qx1, 0, qz0,
            0, 1, 0,
            c[0], c[1], c[2],
          );
          tz++;
        }
        tx++;
      }

      // --- Linhas do grid (traços finos sobre as junções dos tiles) ---
      for (double gx = (x0.ceil()).toDouble();
          gx <= x1;
          gx += 1.0) {
        if (gx <= 0 || gx >= size) continue;
        b.addQuad(
          gx - 0.022, 0.012, z0,
          gx + 0.022, 0.012, z0,
          gx + 0.022, 0.012, z1,
          gx - 0.022, 0.012, z1,
          0, 1, 0,
          cGrid[0], cGrid[1], cGrid[2],
        );
      }
      for (double gz = (z0.ceil()).toDouble();
          gz <= z1;
          gz += 1.0) {
        if (gz <= 0 || gz >= size) continue;
        b.addQuad(
          x0, 0.012, gz - 0.022,
          x1, 0.012, gz - 0.022,
          x1, 0.012, gz + 0.022,
          x0, 0.012, gz + 0.022,
          0, 1, 0,
          cGrid[0], cGrid[1], cGrid[2],
        );
      }

      // --- Colisores estáticos (paredes/pilares/caixas/plataformas) ---
      for (int i = 0; i < sector.boxes.length; i++) {
        final BoxCollider box = sector.boxes[i];
        final double cx = (box.minX + box.maxX) * 0.5;
        final double cz = (box.minZ + box.maxZ) * 0.5;
        final double hx = (box.maxX - box.minX) * 0.5;
        final double hz = (box.maxZ - box.minZ) * 0.5;
        final double cy = (box.minY + box.maxY) * 0.5;
        final double hy = (box.maxY - box.minY) * 0.5;
        switch (box.kindTag) {
          case ObstacleTag.wall:
            b.addBox(cx, cy, cz, hx, hy, hz, cWall[0], cWall[1], cWall[2]);
            _topSlab(b, box, cWallTop);
          case ObstacleTag.pillar:
            b.addBox(cx, cy, cz, hx, hy, hz, cPillar[0], cPillar[1], cPillar[2]);
            _topSlab(b, box, cWallTop);
          case ObstacleTag.crate:
            b.addBox(cx, cy, cz, hx, hy, hz, cCrate[0], cCrate[1], cCrate[2]);
            _topSlab(b, box, cCrateTop);
          case ObstacleTag.platform:
            b.addBox(cx, cy, cz, hx, hy, hz, cPlat[0], cPlat[1], cPlat[2]);
            _topSlab(b, box, cPlatTop);
          default:
            b.addBox(cx, cy, cz, hx, hy, hz, cWall[0], cWall[1], cWall[2]);
        }
      }

      // --- Decor (rubble) ---
      for (int i = 0; i < sector.rubble.length; i++) {
        final RubbleDecor r = sector.rubble[i];
        b.addRotatedBox(
          r.x, r.scale * 0.5, r.z,
          r.scale * 0.6, r.scale * 0.5, r.scale * 0.5,
          r.rotation,
          cRubble[0], cRubble[1], cRubble[2],
        );
      }

      // --- Pedestal do portal/elevador (setor que contém o centro) ---
      if (sector.containsPoint(floor.portalX, floor.portalZ)) {
        b.addCylinder(
          floor.portalX,
          0,
          floor.portalZ,
          1.30,
          0.14,
          14,
          cPad[0],
          cPad[1],
          cPad[2],
        );
        b.addCylinder(
          floor.portalX,
          0.14,
          floor.portalZ,
          1.05,
          0.10,
          14,
          cPad[0] * 1.6,
          cPad[1] * 1.6,
          cPad[2] * 1.6,
        );
      }

      out.add(b.finish());
    }
    return out;
  }

  static void _topSlab(MeshBuilder b, BoxCollider box, Float64List c) {
    final double cx = (box.minX + box.maxX) * 0.5;
    final double cz = (box.minZ + box.maxZ) * 0.5;
    final double hx = (box.maxX - box.minX) * 0.5 + 0.015;
    final double hz = (box.maxZ - box.minZ) * 0.5 + 0.015;
    final double top = box.maxY;
    b.addBox(cx, top - 0.03, cz, hx, 0.03, hz, c[0], c[1], c[2]);
  }
}
