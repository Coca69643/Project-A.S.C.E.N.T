// Project A.S.C.E.N.T — câmera isométrica (~45°) com smooth damp,
// antecipação de movimento (lookahead) e tremor de impacto (shake).
//
// Camada de apresentação: usa amortecimento exponencial independente de
// framerate e apenas aritmética determinística (Mathx). Extrai os 6 planos
// do frustum da View-Projection a cada frame para o Perfect Culling.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:project_ascent/game/core/mathx.dart';
import 'package:vector_math/vector_math_64.dart';

final class CameraRig {
  final FrustumPlanes frustum = FrustumPlanes();
  final Matrix4 view = Matrix4.identity();
  final Matrix4 proj = Matrix4.identity();
  final Matrix4 vp = Matrix4.identity();
  final Vector3 eye = Vector3.zero();
  final Vector3 center = Vector3.zero();
  final Vector3 up = Vector3(0, 1, 0);

  // Posição suavizada do foco.
  double camX = 0;
  double camZ = 0;

  double yawDeg = 45.0;
  double pitchDeg = 40.0;
  double distance = 13.5;
  double fovDeg = 33.0;
  double lookahead = 0.22;

  double _shake = 0;
  double shakeX = 0;
  double shakeY = 0;
  double shakeZ = 0;

  void snapTo(double x, double z) {
    camX = x;
    camZ = z;
  }

  void addShake(double amount) {
    if (amount > _shake) _shake = amount;
  }

  /// Atualiza câmera, View-Projection e frustum para este frame de render.
  void update({
    required double dt,
    required double targetX,
    required double targetZ,
    required double velX,
    required double velZ,
    required double aspect,
    required double renderTime,
    required double nearPlane,
    required double farPlane,
  }) {
    final double lx = targetX + velX * lookahead;
    final double lz = targetZ + velZ * lookahead;
    camX = Mathx.damp(camX, lx, 8.0, dt);
    camZ = Mathx.damp(camZ, lz, 8.0, dt);

    _shake = Mathx.damp(_shake, 0.0, 7.0, dt);
    if (_shake > 0.0005) {
      shakeX = Mathx.sinApprox(renderTime * 47.0) * _shake;
      shakeZ = Mathx.sinApprox(renderTime * 53.0 + 1.7) * _shake;
      shakeY = Mathx.sinApprox(renderTime * 41.0 + 0.9) * _shake * 0.6;
    } else {
      _shake = 0;
      shakeX = 0;
      shakeY = 0;
      shakeZ = 0;
    }

    final double yaw = yawDeg * math.pi / 180.0;
    final double pitch = pitchDeg * math.pi / 180.0;
    final double horiz = distance * math.cos(pitch);
    final double height = distance * math.sin(pitch);

    eye.setValues(
      camX + horiz * math.cos(yaw) + shakeX,
      height + 0.6 + shakeY,
      camZ + horiz * math.sin(yaw) + shakeZ,
    );
    center.setValues(camX, 1.0, camZ);

    setViewMatrix(view, eye, center, up);
    _setPerspective(fovDeg * math.pi / 180.0, aspect, nearPlane, farPlane, proj);
    vp.setFrom(proj);
    vp.multiply(view);
    frustum.updateFrom(vp);
  }

  /// Perspectiva OpenGL clássica escrita direto no storage column-major
  /// (sem alocação por frame).
  static void _setPerspective(
    double fovY,
    double aspect,
    double near,
    double far,
    Matrix4 m,
  ) {
    final Float64List s = m.storage;
    for (int i = 0; i < 16; i++) {
      s[i] = 0;
    }
    final double f = 1.0 / math.tan(fovY * 0.5);
    s[0] = f / aspect;
    s[5] = f;
    s[10] = (far + near) / (near - far);
    s[11] = -1.0;
    s[14] = (2.0 * far * near) / (near - far);
  }

  /// Base da câmera em coordenadas de mundo (linhas da view) — usada para
  /// billboards (partículas, projéteis, fantasmas de dash).
  final Float64List rightVec = Float64List(3);
  final Float64List upVec = Float64List(3);

  void refreshBasis() {
    final Float64List s = view.storage;
    rightVec[0] = s[0];
    rightVec[1] = s[4];
    rightVec[2] = s[8];
    upVec[0] = s[1];
    upVec[1] = s[5];
    upVec[2] = s[9];
  }
}
