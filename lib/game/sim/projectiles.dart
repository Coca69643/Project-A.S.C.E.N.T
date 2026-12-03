// Project A.S.C.E.N.T — pool de projéteis (francotirador).
//
// Integração por passo fixo, colisão com ambiente via pointBlocked e
// teste de acerto contra o jogador. Zero alocação por tick.
library;

import 'package:project_ascent/game/core/mathx.dart';
import 'package:project_ascent/game/sim/combat.dart';
import 'package:project_ascent/game/sim/config.dart';
import 'package:project_ascent/game/sim/effects.dart';
import 'package:project_ascent/game/sim/world.dart';

final class Projectile {
  bool active = false;
  double x = 0, y = 1.0, z = 0;
  double vx = 0, vz = 0;
  double ttl = 0;
  double damage = 12;
  double radius = 0.22;
  double trailX = 0, trailZ = 0;
  int lastTrailTick = -1;
}

final class ProjectilePool {
  final List<Projectile> items;

  ProjectilePool()
      : items = List<Projectile>.generate(
          GameConfig.projectilePoolSize,
          (_) => Projectile(),
          growable: false,
        );

  Projectile? spawn(
    double x,
    double y,
    double z,
    double dirX,
    double dirZ,
    double speed,
    double damage,
    int currentTick,
  ) {
    for (int i = 0; i < items.length; i++) {
      final Projectile p = items[i];
      if (p.active) continue;
      p.active = true;
      p.x = x;
      p.y = y;
      p.z = z;
      final double len = Mathx.sqrtD(dirX * dirX + dirZ * dirZ);
      if (len < Mathx.epsilon) {
        p.vx = 0;
        p.vz = speed;
      } else {
        p.vx = dirX / len * speed;
        p.vz = dirZ / len * speed;
      }
      p.ttl = 3.0;
      p.damage = damage;
      p.radius = 0.22;
      p.trailX = x;
      p.trailZ = z;
      p.lastTrailTick = currentTick;
      return p;
    }
    return null; // pool cheio: projétil descartado
  }

  void tick(GameWorld w, double dt) {
    for (int i = 0; i < items.length; i++) {
      final Projectile p = items[i];
      if (!p.active) continue;

      p.ttl -= dt;
      if (p.ttl <= 0) {
        p.active = false;
        continue;
      }

      p.trailX = p.x;
      p.trailZ = p.z;
      p.x += p.vx * dt;
      p.z += p.vz * dt;

      // Oclusão com o ambiente (paredes, pilares, caixas).
      if (w.physics.pointBlocked(p.x, p.y, p.z, p.radius)) {
        w.particles.spawnBurst(
          w.rng,
          p.x,
          p.y,
          p.z,
          5,
          2.2,
          1.4,
          ParticleColor.dustGray,
          0.09,
          0.35,
        );
        p.active = false;
        continue;
      }

      // Acerto no jogador (distância XZ + faixa vertical).
      final double dx = w.player.x - p.x;
      final double dz = w.player.z - p.z;
      final double hitRadius = p.radius + w.player.body.radius;
      if (dx * dx + dz * dz < hitRadius * hitRadius &&
          p.y > w.player.y &&
          p.y < w.player.y + w.player.body.height + p.radius) {
        final bool landed = Combat.applyDamageToPlayer(w, p.damage, p.vx * 0.35, p.vz * 0.35);
        w.particles.spawnBurst(
          w.rng,
          p.x,
          p.y,
          p.z,
          6,
          2.6,
          1.6,
          landed ? ParticleColor.bloodTeal : ParticleColor.sparkWhite,
          0.08,
          0.3,
        );
        p.active = false;
        continue;
      }

      // Rastro luminoso a cada 2 ticks.
      if (w.tickCount - p.lastTrailTick >= 2) {
        p.lastTrailTick = w.tickCount;
        w.fx.spawn(
          FxType.shotFlash,
          p.x,
          p.y,
          p.z,
          0.14,
          0.0,
          0.0,
          0.55,
        );
      }
    }
  }

  void clear() {
    for (int i = 0; i < items.length; i++) {
      items[i].active = false;
    }
  }
}
