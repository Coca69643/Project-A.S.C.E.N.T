// Testes de render: meshes procedurais (caixa/cilindro/quad), personagens,
// bake estático por setor e paletas por tema.
import 'package:flutter_test/flutter_test.dart';

import 'package:project_ascent/game/world/floor.dart';
import 'package:project_ascent/game/world/generator.dart';
import 'package:project_ascent/render/mesh.dart';
import 'package:project_ascent/render/palette.dart';
import 'package:project_ascent/render/procedural.dart';

void main() {
  group('MeshBuilder / MeshData', () {
    test('addBox produz 36 vértices não indexados (6 faces × 6)', () {
      final MeshBuilder b = MeshBuilder();
      b.addBox(0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 1, 1, 1);
      final MeshData m = b.finish();
      expect(m.vertexCount, 36);
      expect(m.triangleCount, 12);
      expect(m.positions.length, 36 * 3);
      expect(m.normals.length, 36 * 3);
      expect(m.colors.length, 36 * 3);
    });

    test('finish copia os buffers e reseta o builder', () {
      final MeshBuilder b = MeshBuilder();
      b.addQuad(
        0, 0, 0,
        0, 0, 1,
        1, 0, 1,
        1, 0, 0,
        0, 1, 0,
        1, 1, 1,
      );
      final MeshData m = b.finish();
      expect(m.vertexCount, 6);
      expect(m.triangleCount, 2);
      // Builder reutilizável: reset após finish.
      b.addBox(0, 0, 0, 1, 1, 1, 1, 1, 1);
      final MeshData m2 = b.finish();
      expect(m2.vertexCount, 36);
    });

    test('addCylinder: lateral (6 v/seg) + tampa superior fan (3 v/seg)',
        () {
      final MeshBuilder b = MeshBuilder();
      b.addCylinder(0, 0, 0, 1, 2, 12, 1, 1, 1);
      final MeshData m = b.finish();
      expect(m.vertexCount, 12 * 9);
    });

    test('luz Lambert aplicada: topo mais claro que face lateral', () {
      final MeshBuilder b = MeshBuilder();
      // Caixa centrada em (0,0.5,0) com topo em y=1.
      b.addBox(0, 0.5, 0, 0.5, 0.5, 0.5, 1, 1, 1);
      final MeshData m = b.finish();
      // Primeira face construída é o topo (+Y) — brilho máximo.
      final double topLum = m.colors[0] + m.colors[1] + m.colors[2];
      // Encontra um vértice com normal lateral (nx != 0).
      double sideLum = -1;
      for (int v = 0; v < m.vertexCount; v++) {
        if (m.normals[v * 3] != 0 || m.normals[v * 3 + 2] != 0) {
          sideLum = m.colors[v * 3] + m.colors[v * 3 + 1] + m.colors[v * 3 + 2];
          break;
        }
      }
      expect(topLum, greaterThan(sideLum));
    });

    test('builder cresce automaticamente além do buffer inicial', () {
      final MeshBuilder b = MeshBuilder();
      for (int i = 0; i < 200; i++) {
        b.addBox(i.toDouble(), 0, 0, 0.5, 0.5, 0.5, 1, 1, 1);
      }
      final MeshData m = b.finish();
      expect(m.vertexCount, 200 * 36);
    });
  });

  group('Personagens procedurais', () {
    test('player, grunt e sniper geram geometria válida e distinta', () {
      final MeshData p = ProceduralMeshBuilder.buildPlayer();
      final MeshData g = ProceduralMeshBuilder.buildGrunt();
      final MeshData s = ProceduralMeshBuilder.buildSniper();
      expect(p.vertexCount, greaterThan(60));
      expect(g.vertexCount, greaterThan(30));
      expect(s.vertexCount, greaterThan(30));
      expect(p.vertexCount == g.vertexCount && g.vertexCount == s.vertexCount,
          isFalse);
    });
  });

  group('Bake estático por setor (bakeWorld)', () {
    test('um MeshData por setor, todos com geometria', () {
      final FloorLayout floor = TowerFloorGenerator.generate(1, 5);
      final List<MeshData> sectors =
          ProceduralMeshBuilder.bakeWorld(floor, Palettes.forFloor(1));
      expect(sectors.length, floor.sectors.length);
      for (final MeshData m in sectors) {
        expect(m.vertexCount, greaterThan(0));
        expect(m.positions.length, m.vertexCount * 3);
      }
    });

    test('piso xadrez cobre a arena inteira (vértices nos 4 cantos)', () {
      final FloorLayout floor = TowerFloorGenerator.generate(3, 11);
      final List<MeshData> sectors =
          ProceduralMeshBuilder.bakeWorld(floor, Palettes.forFloor(3));
      bool hasCorner = false;
      for (final MeshData m in sectors) {
        for (int v = 0; v < m.vertexCount; v++) {
          final double x = m.positions[v * 3];
          final double y = m.positions[v * 3 + 1];
          final double z = m.positions[v * 3 + 2];
          // Vértice de piso próximo de (0,0) e de (size,size).
          if (y == 0 && x < 0.01 && z < 0.01) hasCorner = true;
          if (y == 0 && x > floor.size - 0.01 && z > floor.size - 0.01) {
            hasCorner = true;
          }
        }
      }
      expect(hasCorner, isTrue);
    });
  });

  group('Paletas por tema', () {
    test('5 temas ciclam pela torre', () {
      expect(Palettes.all.length, 5);
      expect(Palettes.forFloor(1), Palettes.all[0]);
      expect(Palettes.forFloor(5), Palettes.all[4]);
      expect(Palettes.forFloor(6), Palettes.all[0]); // ciclo
    });

    test('temas distintos têm cores distintas', () {
      final FloorPalette a = Palettes.forFloor(1);
      final FloorPalette b = Palettes.forFloor(4);
      expect(a.wallTop == b.wallTop && a.floorA == b.floorA, isFalse);
    });
  });
}
