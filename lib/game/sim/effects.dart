// Project A.S.C.E.N.T — pools de efeitos de combate.
//
// Pré-alocados na inicialização com reciclagem por cursor circular:
// quando um pool está cheio, o efeito mais antigo é sobrescrito. Nenhuma
// alocação de objeto acontece durante o combate.
library;

import 'package:project_ascent/game/core/mathx.dart';
import 'package:project_ascent/game/sim/config.dart';

enum FxType { impactFlash, dashGhost, aoeRing, shotFlash }

/// Marcadores de cor das partículas (o render resolve a paleta).
abstract final class ParticleColor {
  static const int sparkWhite = 0;
  static const int sparkGold = 1;
  static const int dustGray = 2;
  static const int emberOrange = 3;
  static const int enemyRed = 4;
  static const int portalCyan = 5;
  static const int bloodTeal = 6;
}

/// Marcadores de cor dos números de dano flutuantes.
abstract final class DamageColor {
  static const int normal = 0;
  static const int crit = 1;
  static const int playerHurt = 2;
}

final class FxInstance {
  FxType type = FxType.impactFlash;
  double x = 0, y = 0, z = 0;
  double t = 0, ttl = 0;
  double r0 = 0, r1 = 0;
  double intensity = 1;
  bool active = false;

  void spawn(
    FxType newType,
    double nx,
    double ny,
    double nz,
    double newTtl,
    double newR0,
    double newR1,
    double newIntensity,
  ) {
    type = newType;
    x = nx;
    y = ny;
    z = nz;
    t = 0;
    ttl = newTtl;
    r0 = newR0;
    r1 = newR1;
    intensity = newIntensity;
    active = true;
  }
}

final class FxPool {
  final List<FxInstance> items;
  int _cursor = 0;

  FxPool() : items = List<FxInstance>.generate(
      GameConfig.fxPoolSize,
      (_) => FxInstance(),
      growable: false,
    );

  FxInstance? spawn(
    FxType type,
    double x,
    double y,
    double z,
    double ttl,
    double r0,
    double r1,
    double intensity,
  ) {
    // Procura um slot livre; em último caso sobrescreve o mais antigo.
    FxInstance? slot;
    for (int i = 0; i < items.length; i++) {
      final FxInstance f = items[(_cursor + i) % items.length];
      if (!f.active) {
        slot = f;
        _cursor = (_cursor + i + 1) % items.length;
        break;
      }
    }
    slot ??= items[_cursor];
    _cursor = (_cursor + 1) % items.length;
    slot.spawn(type, x, y, z, ttl, r0, r1, intensity);
    return slot;
  }

  void tick(double dt) {
    for (int i = 0; i < items.length; i++) {
      final FxInstance f = items[i];
      if (!f.active) continue;
      f.t += dt;
      if (f.t >= f.ttl) f.active = false;
    }
  }

  void clear() {
    for (int i = 0; i < items.length; i++) {
      items[i].active = false;
    }
    _cursor = 0;
  }
}

final class Particle {
  double x = 0, y = 0, z = 0;
  double vx = 0, vy = 0, vz = 0;
  double t = 0, ttl = 0, life0 = 0;
  double size = 0.1;
  int colorTag = ParticleColor.sparkWhite;
  bool active = false;
}

final class ParticlePool {
  final List<Particle> items;
  int _cursor = 0;

  ParticlePool()
      : items = List<Particle>.generate(
          GameConfig.particlePoolSize,
          (_) => Particle(),
          growable: false,
        );

  void spawnBurst(
    Rng rng,
    double x,
    double y,
    double z,
    int count,
    double speed,
    double upBias,
    int colorTag,
    double size,
    double ttl,
  ) {
    for (int i = 0; i < count; i++) {
      final Particle p = items[_cursor];
      _cursor = (_cursor + 1) % items.length;
      final double angle = rng.nextDouble() * 6.2831853;
      final double power = speed * (0.35 + rng.nextDouble() * 0.65);
      p.x = x;
      p.y = y;
      p.z = z;
      p.vx = Mathx.cosApprox(angle) * power;
      p.vy = upBias * (0.5 + rng.nextDouble());
      p.vz = Mathx.sinApprox(angle) * power;
      p.t = 0;
      p.ttl = ttl * (0.6 + rng.nextDouble() * 0.4);
      p.life0 = p.ttl;
      p.size = size * (0.6 + rng.nextDouble() * 0.8);
      p.colorTag = colorTag;
      p.active = true;
    }
  }

  void tick(double dt) {
    for (int i = 0; i < items.length; i++) {
      final Particle p = items[i];
      if (!p.active) continue;
      p.t += dt;
      if (p.t >= p.ttl) {
        p.active = false;
        continue;
      }
      p.vy -= 14.0 * dt; // gravidade leve para detritos
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.z += p.vz * dt;
      p.vx *= 0.94;
      p.vz *= 0.94;
      if (p.y < 0.05) {
        p.y = 0.05;
        p.vy = -p.vy * 0.35; // quica fraquinho
        p.vx *= 0.7;
        p.vz *= 0.7;
      }
    }
  }

  void clear() {
    for (int i = 0; i < items.length; i++) {
      items[i].active = false;
    }
    _cursor = 0;
  }
}

final class DamageText {
  double x = 0, y = 0, z = 0;
  int value = 0;
  int colorTag = DamageColor.normal;
  double t = 0;
  double ttl = 0.8;
  bool active = false;
}

final class DamageTextPool {
  final List<DamageText> items;
  int _cursor = 0;

  DamageTextPool()
      : items = List<DamageText>.generate(
          GameConfig.damageTextPoolSize,
          (_) => DamageText(),
          growable: false,
        );

  void spawnDamage(
    double x,
    double y,
    double z,
    int value,
    int colorTag,
  ) {
    final DamageText d = items[_cursor];
    _cursor = (_cursor + 1) % items.length; // sempre sobrescreve o mais antigo
    d.x = x;
    d.y = y;
    d.z = z;
    d.value = value;
    d.colorTag = colorTag;
    d.t = 0;
    d.ttl = colorTag == DamageColor.crit ? 1.0 : 0.8;
    d.active = true;
  }

  void tick(double dt) {
    for (int i = 0; i < items.length; i++) {
      final DamageText d = items[i];
      if (!d.active) continue;
      d.t += dt;
      if (d.t >= d.ttl) d.active = false;
    }
  }

  void clear() {
    for (int i = 0; i < items.length; i++) {
      items[i].active = false;
    }
    _cursor = 0;
  }
}
