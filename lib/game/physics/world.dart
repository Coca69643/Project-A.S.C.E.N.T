// Project A.S.C.E.N.T — motor físico cinemático 3D determinístico.
//
// Características exigidas pelo design arcade-tactical:
//  * Gravidade acelerada com multiplicador de queda rápida (fast-fall):
//    pulos/quedas respondem rápido, sem "efeito lua".
//  * Cápsula (círculo em XZ + altura) vs AABB com resolução por eixo
//    (X depois Z): Wall Slide limpo, sem travar em quinas.
//  * Step-up para subir plataformas baixas (0.55 m) com checagem de headroom.
//  * Knockback em canal separado com amortecimento exponencial por tick.
//  * Broadphase em grade uniforme reconstruída por andar — consultas sem
//    alocação (buffers pre-alocados + dedup por carimbo).
//  * Toda a matemática usa apenas aritmética IEEE + sqrt determinístico,
//    garantindo replay idêntico entre x86 e ARM64.
library;

import 'dart:typed_data';

import 'package:project_ascent/game/core/mathx.dart';
import 'package:project_ascent/game/physics/masks.dart';

/// Caixa AABB estática do cenário. [kindTag] identifica a forma para o
/// renderer (ver `ObstacleTag` em game/world/floor.dart).
final class BoxCollider {
  double minX, minY, minZ, maxX, maxY, maxZ;
  final int mask;
  final int kindTag;

  BoxCollider(
    this.minX,
    this.minY,
    this.minZ,
    this.maxX,
    this.maxY,
    this.maxZ,
    this.mask, {
    this.kindTag = 0,
  });
}

/// Corpo cinemático em cápsula vertical (círculo de raio [radius] em XZ,
/// altura [height] a partir dos pés em [y]).
final class Body {
  double x = 0, y = 0, z = 0;

  /// Velocidade de controle (input do jogador / steering da IA).
  double vx = 0, vz = 0;

  /// Canal de knockback com amortecimento exponencial.
  double kx = 0, kz = 0;

  /// Velocidade vertical — gravidade customizada atua aqui.
  double vy = 0;

  double radius = 0.35;
  double height = 1.6;

  /// Degrau máximo que o corpo sobe automaticamente (0 = não sobe nada).
  double stepHeight = 0;

  int layer = Masks.player;

  bool grounded = false;
  bool hitWall = false;

  /// Velocidade vertical no instante do último pouso (para FX de impacto).
  double lastFallSpeed = 0;

  void addKnockback(double ix, double iz) {
    kx += ix;
    kz += iz;
  }

  void addVerticalPop(double iy) {
    vy += iy;
    grounded = false;
  }
}

final class PhysicsWorld {
  final List<BoxCollider> colliders = <BoxCollider>[];

  // --- Configuração arcade ---
  static const double gravity = 24.0;
  static const double fastFallMultiplier = 2.4;
  static const double knockbackDampPerTick = 0.90; // aplicado por tick 1/60
  static const double skin = 0.02;
  static const int _maxRayBoxes = 96;

  // --- Grade uniforme (broadphase) ---
  final double _cellSize = 2.0;
  double _gridMinX = 0, _gridMinZ = 0;
  int _gridW = 0, _gridH = 0;
  Int32List _head = Int32List(0); // cabeça da lista encadeada por célula
  Int32List _next = Int32List(0); // próximo colisor na lista

  // Buffers de consulta reutilizados (zero alocação).
  final Int32List _candidates = Int32List(128);
  final Int32List _rayScratch = Int32List(_maxRayBoxes);
  Int32List _stamp = Int32List(0);
  int _stampCounter = 0;
  int _candidateCount = 0;

  /// Limpa o mundo e reconstrói a grade para a lista de colisores do andar.
  void rebuild(List<BoxCollider> boxes, double minX, double minZ, double maxX, double maxZ) {
    colliders.clear();
    colliders.addAll(boxes);
    _gridMinX = minX;
    _gridMinZ = minZ;
    final double spanX = (maxX - minX).abs();
    final double spanZ = (maxZ - minZ).abs();
    _gridW = (spanX / _cellSize).ceil() + 2;
    _gridH = (spanZ / _cellSize).ceil() + 2;
    _head = Int32List(_gridW * _gridH);
    _next = Int32List(colliders.length + 1);
    _stamp = Int32List(colliders.length + 1);
    _stampCounter = 0;

    for (int i = 0; i < _head.length; i++) {
      _head[i] = -1;
    }
    for (int i = 0; i < colliders.length; i++) {
      final BoxCollider b = colliders[i];
      final int cx0 = _cellOf(b.minX - _gridMinX);
      final int cz0 = _cellOf(b.minZ - _gridMinZ);
      final int cx1 = _cellOf(b.maxX - _gridMinX);
      final int cz1 = _cellOf(b.maxZ - _gridMinZ);
      for (int cz = cz0; cz <= cz1; cz++) {
        for (int cx = cx0; cx <= cx1; cx++) {
          final int cell = cz * _gridW + cx;
          if (cell < 0 || cell >= _head.length) continue;
          _next[i] = _head[cell];
          _head[cell] = i;
        }
      }
    }
  }

  void clear() {
    colliders.clear();
    _head = Int32List(0);
    _next = Int32List(0);
    _stamp = Int32List(0);
    _candidateCount = 0;
  }

  int _cellOf(double v) => v <= 0 ? 0 : (v / _cellSize).floor();

  /// Coleta candidatos cujas células o círculo (XZ) toca, com dedup por carimbo.
  void _collectCircle(double x, double z, double radius) {
    _candidateCount = 0;
    _stampCounter++;
    final int cx0 = _cellOf(x - radius - _gridMinX);
    final int cz0 = _cellOf(z - radius - _gridMinZ);
    final int cx1 = _cellOf(x + radius - _gridMinX);
    final int cz1 = _cellOf(z + radius - _gridMinZ);
    for (int cz = cz0; cz <= cz1; cz++) {
      for (int cx = cx0; cx <= cx1; cx++) {
        final int cell = cz * _gridW + cx;
        if (cell < 0 || cell >= _head.length) continue;
        int id = _head[cell];
        while (id != -1) {
          if (_stamp[id] != _stampCounter) {
            _stamp[id] = _stampCounter;
            if (_candidateCount < _candidates.length) {
              _candidates[_candidateCount++] = id;
            }
          }
          id = _next[id];
        }
      }
    }
  }

  /// Integra e resolve um corpo para o passo fixo atual.
  void moveBody(Body b, double dt) {
    b.hitWall = false;
    _moveVertical(b, dt);
    final double dx = (b.vx + b.kx) * dt;
    final double dz = (b.vz + b.kz) * dt;
    if (dx != 0) {
      b.x += dx;
      _resolveHorizontal(b, true);
    }
    if (dz != 0) {
      b.z += dz;
      _resolveHorizontal(b, false);
    }
    // Amortecimento exponencial do knockback — fator constante por tick
    // (dt fixo 1/60), equivalente a `k *= e^(-k_damp * dt)` sem libm.
    b.kx *= knockbackDampPerTick;
    b.kz *= knockbackDampPerTick;
    if (b.kx.abs() < 0.01) b.kx = 0;
    if (b.kz.abs() < 0.01) b.kz = 0;
  }

  void _moveVertical(Body b, double dt) {
    // Gravidade customizada: queda (vy < 0) acelerada pelo multiplicador
    // fast-fall para impactos com peso, sem sensação flutuante.
    // Preserva o estado de apoio antes de resolvê-lo: a velocidade de
    // impacto só é registrada quando o corpo estava de fato em queda.
    final bool wasGrounded = b.grounded;
    double g = gravity;
    if (b.vy < 0) g *= fastFallMultiplier;
    b.vy -= g * dt;
    if (b.vy < -40) b.vy = -40; // teto terminal de queda

    final double prevY = b.y;
    double newY = b.y + b.vy * dt;
    b.grounded = false;

    _collectCircle(b.x, b.z, b.radius);
    for (int i = 0; i < _candidateCount; i++) {
      final BoxCollider box = colliders[_candidates[i]];
      if (box.mask & Masks.environment == 0) continue;
      // Footprint do corpo sobrepõe a caixa em XZ?
      final double closestX = Mathx.clamp(b.x, box.minX, box.maxX);
      final double closestZ = Mathx.clamp(b.z, box.minZ, box.maxZ);
      final double dx = b.x - closestX;
      final double dz = b.z - closestZ;
      final double d2 = dx * dx + dz * dz;
      if (d2 > b.radius * b.radius) continue;

      // Pouso no topo da caixa: pés estavam acima e cruzaram o topo.
      if (b.vy <= 0 && prevY >= box.maxY - 0.08 && newY < box.maxY) {
        if (!wasGrounded) b.lastFallSpeed = b.vy;
        newY = box.maxY;
        b.vy = 0;
        b.grounded = true;
      } else if (b.vy > 0 &&
          prevY + b.height <= box.minY + 0.08 &&
          newY + b.height > box.minY) {
        // Batida de cabeça na base da caixa.
        newY = box.minY - b.height;
        b.vy = 0;
      }
    }

    // Chão do andar.
    if (newY <= 0) {
      if (b.vy < 0 && !wasGrounded) b.lastFallSpeed = b.vy;
      newY = 0;
      if (b.vy < 0) b.vy = 0;
      b.grounded = true;
    }
    b.y = newY;
  }

  /// Resolução horizontal por eixo: círculo vs AABBs, com tentativa de
  /// step-up e empurrão apenas na componente do eixo resolvido —
  /// resultado: deslizamento limpo em paredes e quinas.
  void _resolveHorizontal(Body b, bool axisX) {
    _collectCircle(b.x, b.z, b.radius);
    for (int i = 0; i < _candidateCount; i++) {
      final BoxCollider box = colliders[_candidates[i]];
      if (box.mask & Masks.environment == 0) continue;
      // Sobreposição vertical (pés/cabeça vs faixa Y da caixa)?
      if (b.y + b.height <= box.minY + skin) continue;
      if (b.y >= box.maxY - skin) continue;

      final double closestX = Mathx.clamp(b.x, box.minX, box.maxX);
      final double closestZ = Mathx.clamp(b.z, box.minZ, box.maxZ);
      final double dx = b.x - closestX;
      final double dz = b.z - closestZ;
      final double d2 = dx * dx + dz * dz;
      final double r = b.radius;
      if (d2 >= r * r) continue; // sem penetração

      // Step-up: topo da caixa é um degrau alcançável e há espaço de cabeça.
      if (b.stepHeight > 0 &&
          b.grounded &&
          box.maxY > b.y &&
          box.maxY - b.y <= b.stepHeight) {
        if (_hasHeadroom(b.x, b.z, box.maxY, b.height, r)) {
          b.y = box.maxY;
          b.grounded = true;
          continue;
        }
      }

      b.hitWall = true;
      if (d2 > Mathx.epsilon) {
        final double dist = Mathx.sqrtD(d2);
        final double push = r - dist;
        final double inv = 1.0 / dist;
        if (axisX) {
          b.x += dx * inv * push;
        } else {
          b.z += dz * inv * push;
        }
      } else {
        // Centro dentro da caixa: expulsa pelo menor caminho no eixo atual.
        if (axisX) {
          final double leftPen = (b.x + r) - box.minX;
          final double rightPen = box.maxX - (b.x - r);
          if (leftPen < rightPen) {
            b.x = box.minX - r;
          } else {
            b.x = box.maxX + r;
          }
        } else {
          final double backPen = (b.z + r) - box.minZ;
          final double frontPen = box.maxZ - (b.z - r);
          if (backPen < frontPen) {
            b.z = box.minZ - r;
          } else {
            b.z = box.maxZ + r;
          }
        }
      }
    }
  }

  /// Existe espaço livre (altura [height]) acima de [floorY] na área do corpo?
  bool _hasHeadroom(double x, double z, double floorY, double height, double radius) {
    _collectCircle(x, z, radius);
    final double top = floorY + height;
    for (int i = 0; i < _candidateCount; i++) {
      final BoxCollider box = colliders[_candidates[i]];
      if (box.mask & Masks.environment == 0) continue;
      if (box.maxY <= floorY + skin) continue;
      if (box.minY >= top - skin) continue;
      final double closestX = Mathx.clamp(x, box.minX, box.maxX);
      final double closestZ = Mathx.clamp(z, box.minZ, box.maxZ);
      final double dx = x - closestX;
      final double dz = z - closestZ;
      if (dx * dx + dz * dz < radius * radius) return false;
    }
    return true;
  }

  /// Um ponto (com raio) está dentro de alguma geometria do ambiente?
  bool pointBlocked(double x, double y, double z, double radius) {
    _collectCircle(x, z, radius);
    for (int i = 0; i < _candidateCount; i++) {
      final BoxCollider box = colliders[_candidates[i]];
      if (box.mask & Masks.environment == 0) continue;
      if (y - radius >= box.maxY || y + radius <= box.minY) continue;
      final double closestX = Mathx.clamp(x, box.minX, box.maxX);
      final double closestZ = Mathx.clamp(z, box.minZ, box.maxZ);
      final double dx = x - closestX;
      final double dz = z - closestZ;
      if (dx * dx + dz * dz < radius * radius) return true;
    }
    return false;
  }

  /// Raycast 2D (XZ) contra a geometria — DDA pela grade uniforme.
  /// Retorna a distância até a primeira oclusão, ou [maxDist] se livre.
  double raycastXZ(
    double ox,
    double oz,
    double dx,
    double dz,
    double maxDist,
    double y,
  ) {
    if (dx == 0 && dz == 0) return maxDist;
    _stampCounter++;
    int count = 0;
    final Int32List scratch = _rayScratch;

    // Marcha célula a célula (DDA).
    double cx = (ox - _gridMinX) / _cellSize;
    double cz = (oz - _gridMinZ) / _cellSize;
    final double stepX = dx > 0 ? 1 : (dx < 0 ? -1 : 0);
    final double stepZ = dz > 0 ? 1 : (dz < 0 ? -1 : 0);
    final double tDeltaX = dx != 0 ? _cellSize / dx.abs() : double.infinity;
    final double tDeltaZ = dz != 0 ? _cellSize / dz.abs() : double.infinity;
    double tMaxX = dx != 0
        ? ((stepX > 0 ? cx.floor() + 1 : cx.floor()) * _cellSize + _gridMinX - ox) / dx
        : double.infinity;
    double tMaxZ = dz != 0
        ? ((stepZ > 0 ? cz.floor() + 1 : cz.floor()) * _cellSize + _gridMinZ - oz) / dz
        : double.infinity;
    double t = 0;
    int guard = 0;
    while (t <= maxDist && guard++ < 256) {
      final int cellX = cx.floor();
      final int cellZ = cz.floor();
      final int cell = cellZ * _gridW + cellX;
      if (cell >= 0 && cell < _head.length) {
        int id = _head[cell];
        while (id != -1) {
          if (_stamp[id] != _stampCounter) {
            _stamp[id] = _stampCounter;
            if (count < scratch.length) {
              scratch[count++] = id;
            }
          }
          id = _next[id];
        }
      }
      if (tMaxX < tMaxZ) {
        t = tMaxX;
        cx += stepX;
        tMaxX += tDeltaX;
      } else {
        t = tMaxZ;
        cz += stepZ;
        tMaxZ += tDeltaZ;
      }
      if (t > maxDist) break;
    }

    // Teste segmento-vs-retângulo (slab 2D) em cada candidato.
    double best = maxDist;
    final double invLen = 1.0 / Mathx.sqrtD(dx * dx + dz * dz);
    final double ndx = dx * invLen;
    final double ndz = dz * invLen;
    // Direção normalizada ⇒ parâmetro t em unidades de mundo [0, maxDist].
    final double maxT = maxDist;
    for (int i = 0; i < count; i++) {
      final BoxCollider box = colliders[scratch[i]];
      if (box.mask & Masks.environment == 0) continue;
      if (y - 0.4 >= box.maxY || y + 0.4 <= box.minY) continue;
      double t0 = 0;
      double t1 = maxT;
      // slab X
      if (ndx.abs() < Mathx.epsilon) {
        if (ox < box.minX || ox > box.maxX) continue;
      } else {
        double ta = (box.minX - ox) / ndx;
        double tb = (box.maxX - ox) / ndx;
        if (ta > tb) {
          final double tmp = ta;
          ta = tb;
          tb = tmp;
        }
        if (ta > t0) t0 = ta;
        if (tb < t1) t1 = tb;
        if (t0 > t1) continue;
      }
      // slab Z
      if (ndz.abs() < Mathx.epsilon) {
        if (oz < box.minZ || oz > box.maxZ) continue;
      } else {
        double ta = (box.minZ - oz) / ndz;
        double tb = (box.maxZ - oz) / ndz;
        if (ta > tb) {
          final double tmp = ta;
          ta = tb;
          tb = tmp;
        }
        if (ta > t0) t0 = ta;
        if (tb < t1) t1 = tb;
        if (t0 > t1) continue;
      }
      if (t0 < 0) t0 = 0; // origem dentro da caixa: oclusão imediata
      if (t0 < best) best = t0;
    }
    return best;
  }

  /// Linha de visão livre entre dois pontos no nível [y]?
  bool hasLineOfSight(double x1, double z1, double x2, double z2, double y) {
    final double dx = x2 - x1;
    final double dz = z2 - z1;
    final double len = Mathx.sqrtD(dx * dx + dz * dz);
    if (len < Mathx.epsilon) return true;
    final double hit = raycastXZ(x1, z1, dx, dz, len, y);
    return hit >= len - Mathx.epsilon;
  }
}
