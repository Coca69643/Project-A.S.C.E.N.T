// Testes do motor físico cinemático: resolução AABB, wall slide,
// gravidade com fast-fall, step-up, pouso, knockback e raycast.
import 'package:flutter_test/flutter_test.dart';

import 'package:project_ascent/game/physics/masks.dart';
import 'package:project_ascent/game/physics/world.dart';

PhysicsWorld buildWorld() {
  final PhysicsWorld w = PhysicsWorld();
  final List<BoxCollider> boxes = <BoxCollider>[
    // Parede à direita (x = 10..11)
    BoxCollider(10, 0, -1, 11, 2.6, 11, Masks.environment),
    // Plataforma baixa subível (x -2..0, z 0..2)
    BoxCollider(-2, 0, 0, 0, 0.55, 2, Masks.environment),
    // Caixa alta (x 4..5, z 4..5)
    BoxCollider(4, 0, 4, 5, 1.0, 5, Masks.environment),
  ];
  w.rebuild(boxes, -5, -5, 15, 15);
  return w;
}

void main() {
  group('Resolução AABB e wall slide', () {
    test('empurra o corpo para fora da parede', () {
      final PhysicsWorld w = buildWorld();
      final Body b = Body()
        ..x = 9.0
        ..z = 5
        ..stepHeight = 0.55;
      b.vx = 5;
      for (int i = 0; i < 30; i++) {
        w.moveBody(b, 1 / 60);
      }
      expect(b.x, lessThanOrEqualTo(10 - b.radius));
      expect(b.hitWall, isTrue);
    });

    test('slide diagonal em parede: avança em Z e trava em X', () {
      final PhysicsWorld w = buildWorld();
      final Body b = Body()
        ..x = 9.0
        ..z = 2
        ..stepHeight = 0.55;
      b.vx = 5;
      b.vz = 5;
      final double z0 = b.z;
      for (int i = 0; i < 20; i++) {
        w.moveBody(b, 1 / 60);
      }
      expect(b.x, lessThanOrEqualTo(10 - b.radius));
      expect(b.z, greaterThan(z0)); // deslizou ao longo da parede
      expect(b.hitWall, isTrue);
    });

    test('canto não prende o corpo (resolução por eixo)', () {
      final PhysicsWorld w = buildWorld();
      final Body b = Body()
        ..x = 3.0
        ..z = 6.0
        ..stepHeight = 0.55;
      b.vx = 3;
      b.vz = -3;
      for (int i = 0; i < 60; i++) {
        w.moveBody(b, 1 / 60);
      }
      // Nunca penetra a caixa (4..5, 4..5)
      final double cx = b.x.clamp(4.0, 5.0);
      final double cz = b.z.clamp(4.0, 5.0);
      final double dx = b.x - cx;
      final double dz = b.z - cz;
      expect(
        dx * dx + dz * dz,
        greaterThanOrEqualTo(b.radius * b.radius - 1e-6),
      );
    });
  });

  group('Gravidade customizada e fast-fall', () {
    test('aceleração de queda maior que a inicial (fast-fall)', () {
      final PhysicsWorld w = buildWorld();
      final Body b = Body()
        ..x = 0
        ..y = 6
        ..z = 8;
      // tick 1: vy vai de 0 para -g*dt (ainda sem multiplicador)
      w.moveBody(b, 1 / 60);
      final double vy1 = b.vy;
      expect(vy1, closeTo(-PhysicsWorld.gravity / 60, 1e-9));
      // tick 2: caindo (vy<0) → multiplicador de queda rápida
      w.moveBody(b, 1 / 60);
      expect(
        b.vy,
        closeTo(
          vy1 - PhysicsWorld.gravity * PhysicsWorld.fastFallMultiplier / 60,
          1e-9,
        ),
      );
    });

    test('pouso no chão do andar com velocidade de impacto registrada', () {
      final PhysicsWorld w = buildWorld();
      // (2, 8) é livre: fora da plataforma (z 0..2), da caixa (4..5) e da
      // parede (x 10..11).
      final Body b = Body()..x = 2..z = 8..y = 2;
      for (int i = 0; i < 120; i++) {
        w.moveBody(b, 1 / 60);
      }
      expect(b.y, 0);
      expect(b.grounded, isTrue);
      expect(b.lastFallSpeed, lessThan(-9));
    });

    test('pouso no topo de uma caixa', () {
      final PhysicsWorld w = buildWorld();
      final Body b = Body()
        ..x = 4.5
        ..z = 4.5
        ..y = 3;
      for (int i = 0; i < 180; i++) {
        w.moveBody(b, 1 / 60);
      }
      expect(b.y, closeTo(1.0, 1e-9));
      expect(b.grounded, isTrue);
    });
  });

  group('Step-up e knockback', () {
    test('sobe plataforma baixa automaticamente', () {
      final PhysicsWorld w = buildWorld();
      final Body b = Body()
        ..x = -3
        ..z = 1
        ..stepHeight = 0.55
        ..grounded = true;
      b.vx = 4;
      for (int i = 0; i < 30; i++) {
        w.moveBody(b, 1 / 60);
      }
      expect(b.y, closeTo(0.55, 1e-9));
      expect(b.grounded, isTrue);
    });

    test('knockback decai exponencialmente por tick', () {
      final PhysicsWorld w = buildWorld();
      final Body b = Body()
        ..x = 2
        ..z = 8
        ..kx = 1.0;
      w.moveBody(b, 1 / 60);
      expect(b.kx, closeTo(PhysicsWorld.knockbackDampPerTick, 1e-12));
      for (int i = 0; i < 60; i++) {
        w.moveBody(b, 1 / 60);
      }
      expect(b.kx, 0); // amortecido até o corte de 0.01
    });
  });

  group('Raycast e LOS', () {
    test('LOS bloqueada por caixa alta', () {
      final PhysicsWorld w = buildWorld();
      expect(w.hasLineOfSight(2, 4.5, 7, 4.5, 1.0), isFalse);
    });

    test('LOS livre sobre plataforma baixa', () {
      final PhysicsWorld w = buildWorld();
      expect(w.hasLineOfSight(-4, 1, 4, 1, 1.0), isTrue);
    });

    test('raycast retorna a distância até a parede', () {
      final PhysicsWorld w = buildWorld();
      // z=5.5 evita a caixa (4..5) e cruza a parede (x 10..11).
      final double hit = w.raycastXZ(0, 5.5, 1, 0, 20, 1.0);
      expect(hit, closeTo(10, 1e-3));
      final double free = w.raycastXZ(0, 8, 1, 0, 5, 1.0);
      expect(free, 5);
    });
  });

  group('pointBlocked', () {
    test('deteta interior de caixas', () {
      final PhysicsWorld w = buildWorld();
      expect(w.pointBlocked(4.5, 0.5, 4.5, 0.2), isTrue);
      expect(w.pointBlocked(4.5, 1.5, 4.5, 0.2), isFalse);
      expect(w.pointBlocked(20, 0.5, 20, 0.2), isFalse);
    });
  });
}
