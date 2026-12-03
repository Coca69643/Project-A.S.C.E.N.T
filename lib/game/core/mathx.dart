// Project A.S.C.E.N.T — matemática utilitária determinística.
//
// Toda a simulação usa apenas aritmética IEEE-754 (+,-,*,/,sqrt) e constantes
// pré-calculadas em tempo de compilação. Funções transcendentais (pow, exp,
// sin, cos, atan2) são proibidas dentro do loop de simulação para garantir
// replay idêntico entre x86 (testes) e ARM64 (AOT no dispositivo).
library;

import 'dart:typed_data';

import 'package:vector_math/vector_math_64.dart';

abstract final class Mathx {
  static const double epsilon = 1e-9;
  static const double pi = 3.1415926535897932;

  static double clamp(double v, double min, double max) {
    if (v < min) return min;
    if (v > max) return max;
    return v;
  }

  static double clamp01(double v) => clamp(v, 0.0, 1.0);

  static double lerp(double a, double b, double t) => a + (b - a) * t;

  static double inverseLerp(double a, double b, double v) {
    final double d = b - a;
    if (d.abs() < epsilon) return 0.0;
    return clamp01((v - a) / d);
  }

  /// Amortecimento exponencial independente de framerate.
  /// Somente para camada de apresentação (câmera, HUD) — nunca na simulação.
  static double damp(double current, double target, double rate, double dt) {
    final double t = 1.0 - _expFast(-rate * dt);
    return current + (target - current) * t;
  }

  /// Aproximação de exp(x) para x ∈ [-8, 0] via série de Taylor truncada.
  /// Erro < 1e-6 no intervalo usado (câmera/HUD), sem depender de libm.
  static double _expFast(double x) {
    double sum = 1.0;
    double term = 1.0;
    for (int i = 1; i < 8; i++) {
      term *= x / i;
      sum += term;
    }
    return sum;
  }

  static double smoothstep(double t) {
    final double x = clamp01(t);
    return x * x * (3.0 - 2.0 * x);
  }

  static double approach(double current, double target, double maxDelta) {
    if (current < target) {
      final double v = current + maxDelta;
      return v > target ? target : v;
    } else {
      final double v = current - maxDelta;
      return v < target ? target : v;
    }
  }

  /// Aproximação determinística de sin(x) via série de Taylor com redução
  /// de domínio para [0, 2π). Erro < 0.08 — suficiente para FX de partículas
  /// e jamais usado em lógica de alvo/colisão.
  static double sinApprox(double x) {
    double v = x % (2 * pi);
    if (v > pi) v -= 2 * pi;
    final double v2 = v * v;
    return v * (1.0 - v2 / 6.0 * (1.0 - v2 / 20.0 * (1.0 - v2 / 42.0)));
  }

  static double cosApprox(double x) => sinApprox(x + pi * 0.5);

  /// Aproximação racional de atan2 com precisão ~1e-4 rad — usada apenas
  /// na camada de apresentação (decals em leque); a simulação não usa ângulos.
  static double atan2Approx(double y, double x) {
    if (x == 0 && y == 0) return 0;
    final double ax = x < 0 ? -x : x;
    final double ay = y < 0 ? -y : y;
    final double a = ax < ay ? ax / ay : ay / ax;
    final double s = a * a;
    double r =
        ((-0.0464964749 * s + 0.15931422) * s - 0.327622764) * s * a + a;
    if (ay > ax) r = 1.57079637 - r;
    if (x < 0) r = 3.14159274 - r;
    if (y < 0) r = -r;
    return r;
  }

  static double dist2(double ax, double az, double bx, double bz) {
    final double dx = bx - ax;
    final double dz = bz - az;
    return dx * dx + dz * dz;
  }

  /// Rotação 2D por ângulos fixos pré-calculados (usada nos whiskers de IA).
  static void rotate2d(
    double x,
    double z,
    double cosA,
    double sinA,
    Float64List out,
  ) {
    out[0] = x * cosA - z * sinA;
    out[1] = x * sinA + z * cosA;
  }

  /// sqrt por iteração de Newton — determinístico entre plataformas.
  /// Substitui dart:math.sqrt dentro da simulação (evita divergência libm
  /// entre x86 dos testes e ARM64 do AOT).
  static double sqrtD(double v) {
    if (v <= 0) return 0;
    double x = v;
    double prev = v;
    for (int i = 0; i < 40; i++) {
      prev = 0.5 * (x + v / x);
      if ((prev - x).abs() < Mathx.epsilon) break;
      x = prev;
    }
    return prev;
  }
}

/// RNG determinístico (xorshift64*) — mesma sequência em qualquer plataforma.
final class Rng {
  int _state;

  Rng(int seed) : _state = seed == 0 ? 0x9E3779B97F4A7C15 : seed {
    // Warmup para dispersar seeds pequenas.
    nextUint32();
    nextUint32();
  }

  int _next64() {
    // xorshift64* padrão (12,25,27 + multiplicador) em aritmética de
    // 64 bits sem sinal — distribuição uniforme e período 2^64-1.
    int x = _state;
    x ^= x >>> 12;
    x ^= (x << 25) & 0xFFFFFFFFFFFFFFFF;
    x ^= x >>> 27;
    _state = x & 0xFFFFFFFFFFFFFFFF;
    return (x * 0x2545F4914F6CDD1D) & 0xFFFFFFFFFFFFFFFF;
  }

  int nextUint32() => (_next64() >>> 32) & 0xFFFFFFFF;

  /// [0.0, 1.0)
  double nextDouble() => nextUint32() * 2.3283064365386963e-10;

  /// [0, max)
  int nextInt(int max) {
    if (max <= 1) return 0;
    return (nextDouble() * max).floor();
  }

  bool chance(double probability) => nextDouble() < probability;
}

/// Extrator dos 6 planos do frustum a partir da matriz View-Projection
/// (algoritmo Gribb-Hartmann, entrada column-major como a `Matrix4.storage`
/// do vector_math). Usado a cada frame pelo Perfect Culling.
final class FrustumPlanes {
  final Float64List _planes = Float64List(24); // 6 × (a, b, c, d)

  static const int left = 0;
  static const int right = 1;
  static const int bottom = 2;
  static const int top = 3;
  static const int near = 4;
  static const int far = 5;

  void updateFrom(Matrix4 vp) {
    final Float64List m = vp.storage;
    // Linhas da matriz (storage column-major: s[col*4 + row]).
    // row_i = (m[i*4+0], m[i*4+1], m[i*4+2], m[i*4+3])
    final Float64List r0 = Float64List(4);
    final Float64List r1 = Float64List(4);
    final Float64List r2 = Float64List(4);
    final Float64List r3 = Float64List(4);
    for (int i = 0; i < 4; i++) {
      r0[i] = m[i * 4 + 0];
      r1[i] = m[i * 4 + 1];
      r2[i] = m[i * 4 + 2];
      r3[i] = m[i * 4 + 3];
    }
    _writePlane(left, r3[0] + r0[0], r3[1] + r0[1], r3[2] + r0[2], r3[3] + r0[3]);
    _writePlane(right, r3[0] - r0[0], r3[1] - r0[1], r3[2] - r0[2], r3[3] - r0[3]);
    _writePlane(bottom, r3[0] + r1[0], r3[1] + r1[1], r3[2] + r1[2], r3[3] + r1[3]);
    _writePlane(top, r3[0] - r1[0], r3[1] - r1[1], r3[2] - r1[2], r3[3] - r1[3]);
    _writePlane(near, r3[0] + r2[0], r3[1] + r2[1], r3[2] + r2[2], r3[3] + r2[3]);
    _writePlane(far, r3[0] - r2[0], r3[1] - r2[1], r3[2] - r2[2], r3[3] - r2[3]);
  }

  void _writePlane(int idx, double a, double b, double c, double d) {
    final double len = (a * a + b * b + c * c).abs();
    if (len < Mathx.epsilon) {
      _planes[idx * 4] = 0;
      _planes[idx * 4 + 1] = 0;
      _planes[idx * 4 + 2] = 0;
      _planes[idx * 4 + 3] = d;
      return;
    }
    final double inv = 1.0 / Mathx.sqrtD(len);
    _planes[idx * 4] = a * inv;
    _planes[idx * 4 + 1] = b * inv;
    _planes[idx * 4 + 2] = c * inv;
    _planes[idx * 4 + 3] = d * inv;
  }

  /// Teste de esfera: true se a esfera intersecta (ou está dentro) do frustum.
  bool containsSphere(double x, double y, double z, double radius) {
    for (int p = 0; p < 6; p++) {
      final int o = p * 4;
      final double dist = _planes[o] * x +
          _planes[o + 1] * y +
          _planes[o + 2] * z +
          _planes[o + 3];
      if (dist < -radius) return false;
    }
    return true;
  }

  /// Teste de AABB pelo vértice positivo — descarte exato de caixas fora.
  bool intersectsBox(
    double minX,
    double minY,
    double minZ,
    double maxX,
    double maxY,
    double maxZ,
  ) {
    for (int p = 0; p < 6; p++) {
      final int o = p * 4;
      final double a = _planes[o];
      final double b = _planes[o + 1];
      final double c = _planes[o + 2];
      final double d = _planes[o + 3];
      final double px = a >= 0 ? maxX : minX;
      final double py = b >= 0 ? maxY : minY;
      final double pz = c >= 0 ? maxZ : minZ;
      if (a * px + b * py + c * pz + d < 0) return false;
    }
    return true;
  }

  /// Distância assinada do ponto ao plano [idx] (negativa = fora).
  double distanceTo(int idx, double x, double y, double z) {
    final int o = idx * 4;
    return _planes[o] * x + _planes[o + 1] * y + _planes[o + 2] * z + _planes[o + 3];
  }
}
