// Testes de matemática determinística, RNG, frustum e clock.
import 'package:flutter_test/flutter_test.dart';

import 'package:project_ascent/game/core/clock.dart';
import 'package:project_ascent/game/core/mathx.dart';
import 'package:project_ascent/render/camera_rig.dart';

void main() {
  group('Rng', () {
    test('determinístico entre instâncias com a mesma seed', () {
      final Rng a = Rng(1337);
      final Rng b = Rng(1337);
      for (int i = 0; i < 200; i++) {
        expect(a.nextDouble(), b.nextDouble());
        expect(a.nextInt(97), b.nextInt(97));
      }
    });

    test('intervalos respeitados', () {
      final Rng r = Rng(7);
      for (int i = 0; i < 500; i++) {
        final double d = r.nextDouble();
        expect(d >= 0 && d < 1, isTrue);
        final int n = r.nextInt(10);
        expect(n >= 0 && n < 10, isTrue);
      }
    });

    test('seeds diferentes produzem sequências diferentes', () {
      final Rng a = Rng(1);
      final Rng b = Rng(2);
      bool differ = false;
      for (int i = 0; i < 32; i++) {
        if (a.nextDouble() != b.nextDouble()) {
          differ = true;
          break;
        }
      }
      expect(differ, isTrue);
    });
  });

  group('Mathx', () {
    test('clamp/lerp/inverseLerp', () {
      expect(Mathx.clamp(5, 0, 1), 1);
      expect(Mathx.clamp(-3, 0, 1), 0);
      expect(Mathx.clamp(0.5, 0, 1), 0.5);
      expect(Mathx.lerp(0, 10, 0.25), 2.5);
      expect(Mathx.inverseLerp(0, 10, 2.5), 0.25);
      expect(Mathx.inverseLerp(0, 0, 1), 0);
    });

    test('sqrtD converge com boa precisão', () {
      expect(Mathx.sqrtD(2.0), closeTo(1.41421356, 1e-7));
      expect(Mathx.sqrtD(0.0), 0);
      expect(Mathx.sqrtD(-1.0), 0);
    });

    test('damp (expFast) no domínio usado pela câmera', () {
      // rate*dt = 0.6 → exp(-0.6) ≈ 0.5488116
      final double v = Mathx.damp(0, 10, 6, 0.1);
      expect(v, closeTo(10 * (1 - 0.5488116), 1e-3));
      expect(Mathx.damp(5, 5, 8, 0.016), 5);
    });

    test('atan2Approx dentro de 5e-3 rad nos quadrantes', () {
      expect(Mathx.atan2Approx(0, 1), closeTo(0, 1e-9));
      expect(Mathx.atan2Approx(1, 1), closeTo(0.7853982, 5e-3));
      expect(Mathx.atan2Approx(1, 0), closeTo(1.5707963, 5e-3));
      expect(Mathx.atan2Approx(-1, -1), closeTo(-2.3561945, 5e-3));
      expect(Mathx.atan2Approx(0, 0), 0);
    });

    test('sin/cos aproximados com erro < 0.1', () {
      expect(Mathx.sinApprox(0), closeTo(0, 0.1));
      expect(Mathx.cosApprox(0), closeTo(1, 0.1));
      expect(Mathx.sinApprox(1.5707963), closeTo(1, 0.1));
    });
  });

  group('FixedStepClock', () {
    test('acumula passos fixos de 1/60', () {
      final FixedStepClock c = FixedStepClock();
      expect(c.advance(1 / 60), 1);
      expect(c.advance(1 / 60), 1);
      expect(c.advance(1 / 30), 2);
      expect(c.ticks, 4);
    });

    test('alpha interpola entre 0 e 1', () {
      final FixedStepClock c = FixedStepClock();
      c.advance(1 / 120);
      expect(c.alpha, closeTo(0.5, 1e-9));
    });

    test('limita passos por frame (anti espiral da morte)', () {
      final FixedStepClock c = FixedStepClock(maxSteps: 6);
      expect(c.advance(1.0), 6);
      expect(c.alpha, 0);
    });
  });

  group('FrustumPlanes via CameraRig', () {
    late CameraRig rig;
    setUp(() {
      rig = CameraRig();
      rig.update(
        dt: 1 / 60,
        targetX: 0,
        targetZ: 0,
        velX: 0,
        velZ: 0,
        aspect: 16 / 9,
        renderTime: 0,
        nearPlane: 0.3,
        farPlane: 60,
      );
      rig.refreshBasis();
    });

    test('ponto no centro-alvo está dentro', () {
      expect(rig.frustum.containsSphere(0, 1, 0, 0.5), isTrue);
      expect(rig.frustum.distanceTo(0, 0, 1, 0), greaterThan(0));
      expect(rig.frustum.distanceTo(1, 0, 1, 0), greaterThan(0));
    });

    test('ponto atrás da câmera está fora', () {
      final double ex = rig.eye.x;
      final double ez = rig.eye.z;
      // Na direção do deslocamento da câmera (atrás dela).
      final double bx = ex * 1.6;
      final double bz = ez * 1.6;
      expect(rig.frustum.containsSphere(bx, 1, bz, 0.3), isFalse);
    });

    test('ponto além do far plane está fora', () {
      final double dx = rig.center.x - rig.eye.x;
      final double dy = rig.center.y - rig.eye.y;
      final double dz = rig.center.z - rig.eye.z;
      final double len =
          Mathx.sqrtD(dx * dx + dy * dy + dz * dz);
      final double px = rig.eye.x + dx / len * 70;
      final double py = rig.eye.y + dy / len * 70;
      final double pz = rig.eye.z + dz / len * 70;
      expect(
        rig.frustum.containsSphere(px, py, pz, 0.5),
        isFalse,
      );
    });

    test('raio grande resgata ponto fora do frustum', () {
      final double rx = rig.rightVec[0];
      final double rz = rig.rightVec[2];
      final double farRightX = rig.eye.x - rx * 30;
      final double farRightZ = rig.eye.z - rz * 30;
      expect(rig.frustum.containsSphere(farRightX, 1, farRightZ, 0.3), isFalse);
      expect(rig.frustum.containsSphere(farRightX, 1, farRightZ, 60), isTrue);
    });

    test('AABB pelo vértice positivo', () {
      expect(rig.frustum.intersectsBox(-1, 0, -1, 1, 3, 1), isTrue);
      final double rx = rig.rightVec[0];
      final double rz = rig.rightVec[2];
      final double ox = rig.eye.x - rx * 45;
      final double oz = rig.eye.z - rz * 45;
      expect(rig.frustum.intersectsBox(ox - 1, 0, oz - 1, ox + 1, 2, oz + 1),
          isFalse);
    });
  });
}
