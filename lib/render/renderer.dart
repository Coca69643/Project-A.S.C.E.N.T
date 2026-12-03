// Project A.S.C.E.N.T — SceneRenderer (Perfect Culling + batching).
//
// Pipeline por frame:
//  1. Câmera isométrica atualiza View-Projection e extrai os 6 planos do
//     frustum (Gribb-Hartmann).
//  2. Room Culling: setores do andar testados contra o frustum (AABB pelo
//     vértice positivo) e por distância → geometria embaked por setor é
//     enviada só se visível.
//  3. Distance/Object Culling: entidades além do raio são suspensas.
//  4. Projeção + backface culling por face, iluminação Lambert + névoa de
//     profundidade, cores quantizadas e cacheadas (zero objetos Color novos).
//  5. Painter's algorithm com counting sort em 128 bins (far→near) e
//     emissão em 2 batches `dart:ui Vertices` (opaco + alpha) — rasterização
//     acelerada por hardware via Impeller.
//  6. Textos de dano com pool de TextPainters e vinheta de dano.
//
// A simulação nunca é tocada aqui — somente leitura. Buffers pré-alocados.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show
    BlendMode,
    Canvas,
    Color,
    Gradient,
    Offset,
    Paint,
    Rect,
    TextDirection,
    VertexMode,
    Vertices;

import 'package:flutter/painting.dart' show
    FontWeight,
    Shadow,
    TextPainter,
    TextSpan,
    TextStyle;

import 'package:project_ascent/game/core/events.dart';
import 'package:project_ascent/game/core/mathx.dart';
import 'package:project_ascent/game/sim/config.dart';
import 'package:project_ascent/game/sim/effects.dart';
import 'package:project_ascent/game/sim/enemy.dart';
import 'package:project_ascent/game/sim/entities.dart';
import 'package:project_ascent/game/sim/player.dart';
import 'package:project_ascent/game/sim/projectiles.dart';
import 'package:project_ascent/game/sim/world.dart';
import 'package:project_ascent/game/world/floor.dart';
import 'package:project_ascent/render/camera_rig.dart';
import 'package:project_ascent/render/mesh.dart';
import 'package:project_ascent/render/palette.dart';
import 'package:project_ascent/render/procedural.dart';

// ---------------------------------------------------------------------
// Armazenamento de triângulos por passe (pré-alocado)
// ---------------------------------------------------------------------
final class _TriangleStore {
  final int capacity;
  final Float32List coords; // 6 floats por triângulo (x0,y0,x1,y1,x2,y2)
  final Int32List colors; // ARGB empacotado
  final Float32List depths;
  final Int32List order;
  int count = 0;

  _TriangleStore(this.capacity)
      : coords = Float32List(capacity * 6),
        colors = Int32List(capacity),
        depths = Float32List(capacity),
        order = Int32List(capacity);

  void reset() {
    count = 0;
  }

  bool get isFull => count >= capacity;
}

final class _VertexBatch {
  final List<Offset> positions;
  final List<Color> colors;
  int used = 0;

  _VertexBatch(int maxVertices)
      : positions = List<Offset>.filled(
            maxVertices, Offset.zero, growable: false),
        colors = List<Color>.filled(
            maxVertices, const Color(0x00000000), growable: false);

  void reset() {
    used = 0;
  }

  void addTriangle(
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    Color color,
  ) {
    final int v = used;
    positions[v] = Offset(x0, y0);
    positions[v + 1] = Offset(x1, y1);
    positions[v + 2] = Offset(x2, y2);
    colors[v] = color;
    colors[v + 1] = color;
    colors[v + 2] = color;
    used = v + 3;
  }
}

// ---------------------------------------------------------------------
// SceneRenderer
// ---------------------------------------------------------------------
final class SceneRenderer {
  // Personagens procedurais são construídos uma única vez (fields final
  // inicializados na declaração — Dart não permite atribuição em corpo
  // de construtor para final sem late).
  final MeshData? _playerMesh = ProceduralMeshBuilder.buildPlayer();
  final MeshData? _gruntMesh = ProceduralMeshBuilder.buildGrunt();
  final MeshData? _sniperMesh = ProceduralMeshBuilder.buildSniper();

  final CameraRig camera = CameraRig();

  List<MeshData>? _bakedSectors;
  FloorLayout? _bakedForLayout;

  // Buffers de triângulos por passe.
  late final _TriangleStore _opaque = _TriangleStore(_maxOpaqueTris);
  late final _TriangleStore _alpha = _TriangleStore(_maxAlphaTris);
  late final _VertexBatch _opaqueBatch = _VertexBatch(_maxOpaqueTris * 3);
  late final _VertexBatch _alphaBatch = _VertexBatch(_maxAlphaTris * 3);

  static const int _maxOpaqueTris = 4096;
  static const int _maxAlphaTris = 3072;
  static const int _bins = 128;
  final Int32List _binCount = Int32List(_bins);
  final Int32List _binStart = Int32List(_bins);
  final Int32List _binCursor = Int32List(_bins);

  // Scratch de projeção (8 slots reutilizáveis).
  final Float64List _sx = Float64List(8);
  final Float64List _sy = Float64List(8);
  final Float64List _pw = Float64List(8);

  // Matrizes de trabalho.
  final Float64List _model = Float64List(16);
  final Float64List _mvp = Float64List(16);

  // Cache de cores quantizadas (evita alocar objetos dart:ui Color por frame).
  final Map<int, Color> _colorCache = <int, Color>{};

  // Paleta atual (para névoa).
  FloorPalette _palette = Palettes.moss;
  final Float64List _fogRGB = Float64List(3);

  double _vignette = 0;

  double _width = 1;
  double _height = 1;

  static const double _fogStart = 16.0;
  static const double _fogEnd = 34.0;
  static const double _nearPlane = 0.3;
  static const double _farPlane = 60.0;

  // -----------------------------------------------------------------
  // Entrada principal
  // -----------------------------------------------------------------
  void draw(
    Canvas canvas,
    GameWorld world,
    double width,
    double height,
    double renderTime,
    double frameDt,
  ) {
    _width = width;
    _height = height;
    _palette = Palettes.forFloor(world.run.floorNumber);
    Palettes.unpack(_palette.fog, _fogRGB, 0);

    // Fundo (cor da névoa).
    final Paint bgPaint = Paint()..color = _cachedColor(_packOpaque(
        _fogRGB[0], _fogRGB[1], _fogRGB[2]));
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height), bgPaint);

    if (!world.hasFloor) {
      return;
    }
    final FloorLayout layout = world.currentFloor;
    final Player player = world.player;

    if (_bakedForLayout != layout) {
      _bakedSectors = ProceduralMeshBuilder.bakeWorld(layout, _palette);
      _bakedForLayout = layout;
      camera.snapTo(player.x, player.z);
    }

    camera.update(
      dt: frameDt,
      targetX: player.x,
      targetZ: player.z,
      velX: player.body.vx,
      velZ: player.body.vz,
      aspect: width / height,
      renderTime: renderTime,
      nearPlane: _nearPlane,
      farPlane: _farPlane,
    );
    camera.refreshBasis();

    // --- Eventos de apresentação (shake/vinheta) ---
    world.events.beginRead();
    SimEvent? ev = world.events.next();
    while (ev != null) {
      switch (ev.type) {
        case EvType.playerHurt:
          camera.addShake(0.10 + Mathx.clamp(ev.a, 0, 40) * 0.0022);
          _vignette = 1.0;
        case EvType.crit:
          camera.addShake(0.045);
        case EvType.land:
          camera.addShake(0.05);
        case EvType.portalOpen:
          camera.addShake(0.08);
        case EvType.aoeBlast:
          camera.addShake(0.09);
        default:
          break;
      }
      ev = world.events.next();
    }

    _opaque.reset();
    _alpha.reset();
    _opaqueBatch.reset();
    _alphaBatch.reset();

    final Float64List vp = camera.vp.storage;

    // ================================================================
    // 1) Estáticos por setor (Room Culling + Distance Culling)
    // ================================================================
    final List<MeshData>? sectors = _bakedSectors;
    if (sectors != null) {
      for (int s = 0; s < sectors.length && s < layout.sectors.length; s++) {
        final Sector sector = layout.sectors[s];
        final double cx = (sector.minX + sector.maxX) * 0.5;
        final double cz = (sector.minZ + sector.maxZ) * 0.5;
        final double radius =
            0.5 * Mathx.sqrtD((sector.maxX - sector.minX) *
                    (sector.maxX - sector.minX) +
                (sector.maxZ - sector.minZ) * (sector.maxZ - sector.minZ));
        final double distToCam =
            Mathx.sqrtD((cx - camera.camX) * (cx - camera.camX) +
                (cz - camera.camZ) * (cz - camera.camZ));
        if (distToCam > GameConfig.renderCullDistance + radius) {
          continue; // Distance Culling
        }
        if (!camera.frustum.intersectsBox(
          sector.minX - 0.4,
          -0.5,
          sector.minZ - 0.4,
          sector.maxX + 0.4,
          3.2,
          sector.maxZ + 0.4,
        )) {
          continue; // Frustum Culling do setor inteiro
        }
        _emitStaticMesh(sectors[s], vp);
      }
    }

    // ================================================================
    // 2) Dinâmicos (culling por esfera + distância)
    // ================================================================
    _emitDynamics(world, vp, renderTime);

    // ================================================================
    // 3) Flush dos passes (painter's algorithm far→near)
    // ================================================================
    _flushStore(_opaque, _opaqueBatch);
    _flushStore(_alpha, _alphaBatch);

    final Paint solidPaint = Paint();
    if (_opaqueBatch.used >= 3) {
      canvas.drawVertices(
        Vertices(VertexMode.triangles, _opaqueBatch.positions,
            colors: _opaqueBatch.colors),
        BlendMode.srcOver,
        solidPaint,
      );
    }
    if (_alphaBatch.used >= 3) {
      canvas.drawVertices(
        Vertices(VertexMode.triangles, _alphaBatch.positions,
            colors: _alphaBatch.colors),
        BlendMode.srcOver,
        solidPaint,
      );
    }

    // ================================================================
    // 4) Números de dano + vinheta
    // ================================================================
    _drawDamageTexts(canvas, world);
    if (_vignette > 0.012) {
      final double a = _vignette * 0.55;
      final Paint vig = Paint()
        ..shader = Gradient.radial(
          Offset(width * 0.5, height * 0.5),
          width * 0.75,
          <Color>[
            const Color(0x00000000),
            Color.fromARGB((a * 255).round(), 120, 20, 24),
          ],
          <double>[0.55, 1.0],
        );
      canvas.drawRect(Rect.fromLTWH(0, 0, width, height), vig);
      _vignette = Mathx.damp(_vignette, 0, 6.0, frameDt);
    }

    world.events.clear();
  }

  // -----------------------------------------------------------------
  // Dinâmicos: personagens, projéteis, FX, sombras e telegrafia
  // -----------------------------------------------------------------
  void _emitDynamics(GameWorld world, Float64List vp, double renderTime) {
    final Player player = world.player;

    // --- Sombras (alpha, antes dos corpos na ordenação por profundidade) ---
    _emitShadow(world.player.body.x, world.player.y, world.player.body.z, 0.42);
    for (int i = 0; i < world.enemies.items.length; i++) {
      final Enemy e = world.enemies.items[i];
      if (!e.active) continue;
      _emitShadow(e.body.x, e.body.y, e.body.z, 0.40);
    }

    // --- Portal / elevador (alpha) ---
    _emitPortal(world, renderTime);

    // --- Telegrafia de ataques (alpha) ---
    _emitTelegraphs(world, renderTime);

    // --- Jogador ---
    final MeshData? pm = _playerMesh;
    if (pm != null) {
      double bob = 0;
      double squash = 1.0;
      if (identical(player.state, StMove.instance)) {
        bob = Mathx.sinApprox(player.stateTime * 11.0) * 0.045;
      } else if (identical(player.state, StAttackWindup.instance)) {
        squash = 0.95;
      } else if (identical(player.state, StAttackActive.instance)) {
        squash = 1.05;
      }
      _emitCharacter(
        pm,
        player.body.x,
        player.body.y + bob,
        player.body.z,
        player.faceX,
        player.faceZ,
        squash,
        0,
      );
    }

    // --- Inimigos ---
    for (int i = 0; i < world.enemies.items.length; i++) {
      final Enemy e = world.enemies.items[i];
      if (!e.active) continue;
      final MeshData? mesh =
          e.kind == EnemyKind.grunt ? _gruntMesh : _sniperMesh;
      if (mesh == null) continue;
      final bool dead = identical(e.state, StDead.instance);
      double bob = 0;
      double squash = 1.0;
      if (!dead && identical(e.state, StMove.instance)) {
        bob = Mathx.sinApprox(e.stateTime * 12.0 + e.id * 1.7) * 0.04;
      }
      if (identical(e.state, StAttackWindup.instance)) {
        squash = 0.93;
      }
      final double flash = Mathx.clamp01(e.hitFlash / 0.12) * 0.65;
      if (dead) {
        // Corpo afunda e esmaece (passe alpha).
        final double k = Mathx.clamp01(e.stateTime / 1.1);
        _emitCharacterAlpha(
          mesh,
          e.body.x,
          e.body.y - k * 0.9,
          e.body.z,
          e.faceX,
          e.faceZ,
          squash,
          1.0 - k,
          flash,
        );
      } else {
        _emitCharacter(
          mesh,
          e.body.x,
          e.body.y + bob,
          e.body.z,
          e.faceX,
          e.faceZ,
          squash,
          flash,
        );
      }
    }

    // --- Projéteis ---
    for (int i = 0; i < world.projectiles.items.length; i++) {
      final Projectile p = world.projectiles.items[i];
      if (!p.active) continue;
      final double depth = _quickDepth(p.x, p.z);
      if (depth < 0) continue;
      if (!_frustumSphere(p.x, p.y, p.z, 0.4)) continue;
      // rastro
      _emitFlatSegment(
        _alpha,
        p.trailX,
        p.trailZ,
        p.x,
        p.z,
        p.y,
        0.055,
        _packAlpha(1.0, 0.92, 0.6, 0.35),
      );
      _emitBillboard(
        _opaque,
        p.x,
        p.y,
        p.z,
        0.20,
        _packOpaque(1.0, 0.93, 0.62),
      );
    }

    // --- FX ---
    for (int i = 0; i < world.fx.items.length; i++) {
      final FxInstance f = world.fx.items[i];
      if (!f.active) continue;
      if (!_frustumSphere(f.x, f.y, f.z, f.r1 + 0.5)) continue;
      final double k = Mathx.clamp01(f.t / f.ttl);
      switch (f.type) {
        case FxType.impactFlash:
          final double size = 0.25 + (f.r1 - f.r0) * k + 0.2;
          _emitBillboard(
            _alpha,
            f.x,
            f.y,
            f.z,
            size,
            _packAlpha(1.0, 0.97, 0.88, (1 - k) * 0.8 * f.intensity),
          );
        case FxType.dashGhost:
          _emitBillboard(
            _alpha,
            f.x,
            f.y + 0.8,
            f.z,
            0.85,
            _packAlpha(0.45, 0.95, 0.9, (1 - k) * 0.4 * f.intensity),
          );
        case FxType.aoeRing:
          _emitFlatRing(
            f.x,
            f.z,
            f.r0 + (f.r1 - f.r0) * k,
            0.22,
            16,
            0.05,
            _packAlpha(0.35, 0.95, 0.88, (1 - k) * 0.75 * f.intensity),
          );
        case FxType.shotFlash:
          _emitBillboard(
            _alpha,
            f.x,
            f.y,
            f.z,
            0.24,
            _packAlpha(1.0, 0.85, 0.4, (1 - k) * 0.85 * f.intensity),
          );
      }
    }

    // --- Partículas ---
    for (int i = 0; i < world.particles.items.length; i++) {
      final Particle p = world.particles.items[i];
      if (!p.active) continue;
      if (!_frustumSphere(p.x, p.y, p.z, 0.3)) continue;
      final double k = Mathx.clamp01(p.t / p.life0);
      final Float64List rgb = Float64List(3);
      _particleColor(p.colorTag, rgb);
      _emitBillboard(
        _alpha,
        p.x,
        p.y,
        p.z,
        p.size * (1.0 + k * 0.6),
        _packAlpha(rgb[0], rgb[1], rgb[2], (1 - k) * 0.9),
      );
    }
  }

  void _particleColor(int tag, Float64List out) {
    switch (tag) {
      case ParticleColor.sparkWhite:
        out[0] = 0.95; out[1] = 0.95; out[2] = 0.90;
      case ParticleColor.sparkGold:
        out[0] = 1.0; out[1] = 0.85; out[2] = 0.35;
      case ParticleColor.dustGray:
        out[0] = 0.62; out[1] = 0.64; out[2] = 0.68;
      case ParticleColor.emberOrange:
        out[0] = 1.0; out[1] = 0.55; out[2] = 0.25;
      case ParticleColor.enemyRed:
        out[0] = 0.85; out[1] = 0.30; out[2] = 0.22;
      case ParticleColor.portalCyan:
        out[0] = 0.45; out[1] = 0.90; out[2] = 0.85;
      case ParticleColor.bloodTeal:
        out[0] = 0.35; out[1] = 0.80; out[2] = 0.75;
      default:
        out[0] = 1.0; out[1] = 1.0; out[2] = 1.0;
    }
  }

  // -----------------------------------------------------------------
  // Personagens
  // -----------------------------------------------------------------
  void _emitCharacter(
    MeshData mesh,
    double x,
    double y,
    double z,
    double fx,
    double fz,
    double squash,
    double flash,
  ) {
    if (!_frustumSphere(x, y + 0.8, z, 1.4)) return;
    _composeModel(_model, x, y, z, fx, fz, squash);
    _matMul(_mvp, camera.vp.storage, _model);
    _emitMeshTriangles(
      mesh,
      _mvp,
      _model,
      flash: flash,
      store: _opaque,
      packColor: _packOpaque,
    );
  }

  void _emitCharacterAlpha(
    MeshData mesh,
    double x,
    double y,
    double z,
    double fx,
    double fz,
    double squash,
    double fade,
    double flash,
  ) {
    _composeModel(_model, x, y, z, fx, fz, squash);
    _matMul(_mvp, camera.vp.storage, _model);
    int pack(double r, double g, double b) =>
        _packAlpha(r, g, b, 0.92 * fade + 0.08);
    _emitMeshTriangles(
      mesh,
      _mvp,
      _model,
      flash: flash,
      store: _alpha,
      packColor: pack,
    );
  }

  // -----------------------------------------------------------------
  // Estáticos (bake por setor)
  // -----------------------------------------------------------------
  void _emitStaticMesh(MeshData mesh, Float64List vp) {
    final Float32List pos = mesh.positions;
    final Float32List nrm = mesh.normals;
    final Float32List col = mesh.colors;
    final int triCount = mesh.triangleCount;
    final double ex = camera.eye.x;
    final double ey = camera.eye.y;
    final double ez = camera.eye.z;

    for (int t = 0; t < triCount; t++) {
      final int v0 = t * 3;
      final int o0 = v0 * 3;
      final double ax = pos[o0], ay = pos[o0 + 1], az = pos[o0 + 2];
      final double bx = pos[o0 + 3], by = pos[o0 + 4], bz = pos[o0 + 5];
      final double cx = pos[o0 + 6], cy = pos[o0 + 7], cz = pos[o0 + 8];

      _project(ax, ay, az, vp, 0);
      _project(bx, by, bz, vp, 1);
      _project(cx, cy, cz, vp, 2);
      if (_pw[0] <= 0 || _pw[1] <= 0 || _pw[2] <= 0) continue;

      final double nx = nrm[o0], ny = nrm[o0 + 1], nz = nrm[o0 + 2];
      // Backface: normal afastada da câmera → descarta.
      if (nx * (ax - ex) + ny * (ay - ey) + nz * (az - ez) > 0) continue;

      final double depth = (_pw[0] + _pw[1] + _pw[2]) / 3.0;
      final double fog = Mathx.inverseLerp(_fogStart, _fogEnd, depth) * 0.9;
      double r = col[o0], g = col[o0 + 1], b = col[o0 + 2];
      r = r + (_fogRGB[0] - r) * fog;
      g = g + (_fogRGB[1] - g) * fog;
      b = b + (_fogRGB[2] - b) * fog;

      _pushTri(
        _opaque,
        _sx[0], _sy[0], _sx[1], _sy[1], _sx[2], _sy[2],
        _packOpaque(r, g, b),
        depth,
      );
    }
  }

  // -----------------------------------------------------------------
  // Triângulos de malha dinâmica (transformação + luz + névoa)
  // -----------------------------------------------------------------
  void _emitMeshTriangles(
    MeshData mesh,
    Float64List mvp,
    Float64List model, {
    required double flash,
    required _TriangleStore store,
    required int Function(double, double, double) packColor,
  }) {
    final Float32List pos = mesh.positions;
    final Float32List nrm = mesh.normals;
    final Float32List col = mesh.colors;
    final int triCount = mesh.triangleCount;
    final double ex = camera.eye.x;
    final double ey = camera.eye.y;
    final double ez = camera.eye.z;

    for (int t = 0; t < triCount; t++) {
      final int v0 = t * 3;
      final int o0 = v0 * 3;
      final double lx = pos[o0], ly = pos[o0 + 1], lz = pos[o0 + 2];

      _projectM(
        pos[o0], pos[o0 + 1], pos[o0 + 2], mvp, 0);
      _projectM(
        pos[o0 + 3], pos[o0 + 4], pos[o0 + 5], mvp, 1);
      _projectM(
        pos[o0 + 6], pos[o0 + 7], pos[o0 + 8], mvp, 2);
      if (_pw[0] <= 0 || _pw[1] <= 0 || _pw[2] <= 0) continue;

      // Normal rotacionada pelo modelo (apenas rotação/escala).
      final double nx = model[0] * nrm[o0] +
          model[4] * nrm[o0 + 1] +
          model[8] * nrm[o0 + 2];
      final double ny = model[1] * nrm[o0] +
          model[5] * nrm[o0 + 1] +
          model[9] * nrm[o0 + 2];
      final double nz = model[2] * nrm[o0] +
          model[6] * nrm[o0 + 1] +
          model[10] * nrm[o0 + 2];
      final double nlen =
          Mathx.sqrtD(nx * nx + ny * ny + nz * nz);
      if (nlen < Mathx.epsilon) continue;
      final double invN = 1.0 / nlen;
      final double rnx = nx * invN, rny = ny * invN, rnz = nz * invN;

      // Posição mundial do primeiro vértice para o backface test.
      final double wx = model[0] * lx + model[4] * ly + model[8] * lz + model[12];
      final double wy = model[1] * lx + model[5] * ly + model[9] * lz + model[13];
      final double wz = model[2] * lx + model[6] * ly + model[10] * lz + model[14];
      if (rnx * (wx - ex) + rny * (wy - ey) + rnz * (wz - ez) > 0) continue;

      // Lambert + albedo do mesh.
      double diff = rnx * kLightX + rny * kLightY + rnz * kLightZ;
      if (diff < 0) diff = 0;
      final double shade = kAmbient + (1.0 - kAmbient) * diff;
      double r = col[o0] * shade;
      double g = col[o0 + 1] * shade;
      double b = col[o0 + 2] * shade;

      if (flash > 0) {
        r = r + (1.0 - r) * flash;
        g = g + (1.0 - g) * flash;
        b = b + (1.0 - b) * flash;
      }

      final double depth = (_pw[0] + _pw[1] + _pw[2]) / 3.0;
      final double fog = Mathx.inverseLerp(_fogStart, _fogEnd, depth) * 0.9;
      r = r + (_fogRGB[0] - r) * fog;
      g = g + (_fogRGB[1] - g) * fog;
      b = b + (_fogRGB[2] - b) * fog;

      _pushTri(
        store,
        _sx[0], _sy[0], _sx[1], _sy[1], _sx[2], _sy[2],
        packColor(r, g, b),
        depth,
      );
    }
  }

  // -----------------------------------------------------------------
  // Portal / elevador
  // -----------------------------------------------------------------
  void _emitPortal(GameWorld world, double renderTime) {
    final FloorLayout f = world.currentFloor;
    final double px = f.portalX;
    final double pz = f.portalZ;
    if (!_frustumSphere(px, 1.0, pz, 2.2)) return;

    if (world.portalOpen) {
      final double pulse = 0.55 + Mathx.sinApprox(renderTime * 6.0) * 0.2;
      // anel girando
      final double ang = renderTime * 2.2;
      _emitFlatRing(
        px,
        pz,
        1.15,
        0.18,
        20,
        ang,
        _packAlpha(0.35, 0.95, 0.85, 0.75 * pulse + 0.2),
      );
      // brilho no chão
      _emitFlatDisc(px, pz, 1.05, _packAlpha(0.3, 0.85, 0.8, 0.22));
      // coluna de luz (4 billboards verticais)
      for (int i = 0; i < 4; i++) {
        final double a = ang * 0.5 + i * 1.5707963;
        final double ox = Mathx.cosApprox(a) * 0.75;
        final double oz = Mathx.sinApprox(a) * 0.75;
        _emitVerticalGlow(
          px + ox,
          pz + oz,
          2.3,
          0.55,
          _packAlpha(0.4, 0.95, 0.9, 0.16),
        );
      }
    } else {
      _emitFlatRing(
        px,
        pz,
        1.15,
        0.14,
        20,
        0,
        _packAlpha(0.55, 0.58, 0.62, 0.18),
      );
    }
  }

  // -----------------------------------------------------------------
  // Telegrafia de ataques
  // -----------------------------------------------------------------
  void _emitTelegraphs(GameWorld world, double renderTime) {
    final Player player = world.player;

    // Jogador: arco de ataque / círculo AoE durante o windup.
    if (identical(player.state, StAttackWindup.instance)) {
      if (player.attackKind == AttackKind.aoe) {
        _emitFlatRing(
          player.x,
          player.z,
          player.stats.aoeRadius,
          0.30,
          24,
          0,
          _packAlpha(0.35, 0.95, 0.88, 0.35),
        );
      } else {
        double range = GameConfig.combo1Range;
        if (player.attackKind == AttackKind.melee2) {
          range = GameConfig.combo2Range;
        } else if (player.attackKind == AttackKind.melee3) {
          range = GameConfig.combo3Range;
        }
        _emitArcDecal(
          player.x,
          player.z,
          player.faceX,
          player.faceZ,
          range,
          50,
          7,
          _packAlpha(0.35, 0.95, 0.88, 0.30),
        );
      }
    } else if (identical(player.state, StAttackActive.instance)) {
      // Arco de golpe (janela ativa): leque branco que esvanece.
      final double k = Mathx.clamp01(
          player.stateTime / _playerActiveDuration(player));
      _emitArcDecal(
        player.x,
        player.z,
        player.faceX,
        player.faceZ,
        _playerActiveRange(player),
        70,
        9,
        _packAlpha(0.92, 0.98, 1.0, (1 - k) * 0.55),
      );
    }

    // Inimigos: telegrafia de windup.
    for (int i = 0; i < world.enemies.items.length; i++) {
      final Enemy e = world.enemies.items[i];
      if (!e.active || !identical(e.state, StAttackWindup.instance)) continue;
      final double pulse =
          0.30 + Mathx.sinApprox(renderTime * 18.0 + e.id) * 0.12;
      if (e.kind == EnemyKind.grunt) {
        _emitArcDecal(
          e.x,
          e.z,
          e.faceX,
          e.faceZ,
          e.attackRange,
          50,
          7,
          _packAlpha(0.95, 0.30, 0.22, pulse),
        );
      } else {
        // Linha de mira telegráfica no chão.
        _emitFlatSegment(
          _alpha,
          e.x,
          e.z,
          e.x + e.faceX * 12.0,
          e.z + e.faceZ * 12.0,
          0.045,
          0.075,
          _packAlpha(1.0, 0.32, 0.25, pulse + 0.15),
        );
      }
    }
  }

  double _playerActiveDuration(Player player) {
    // attackKind é int (AttackKind não é enum) — switch não exaustivo.
    switch (player.attackKind) {
      case AttackKind.melee2:
        return GameConfig.combo2Active;
      case AttackKind.melee3:
        return GameConfig.combo3Active;
      case AttackKind.aoe:
        return GameConfig.aoeActive;
      default:
        return GameConfig.combo1Active;
    }
  }

  double _playerActiveRange(Player player) {
    switch (player.attackKind) {
      case AttackKind.melee2:
        return GameConfig.combo2Range;
      case AttackKind.melee3:
        return GameConfig.combo3Range;
      case AttackKind.aoe:
        return player.stats.aoeRadius;
      default:
        return GameConfig.combo1Range;
    }
  }

  // -----------------------------------------------------------------
  // Primitivas de emissão (decals flat, billboards, sombras)
  // -----------------------------------------------------------------
  void _emitShadow(double x, double y, double z, double radius) {
    if (y > 6) return;
    final double alpha = Mathx.clamp(0.34 - y * 0.05, 0.08, 0.34);
    _emitFlatDisc(x, z, radius, _packAlpha(0.0, 0.0, 0.0, alpha));
  }

  void _emitFlatDisc(double x, double z, double radius, int packed) {
    const int seg = 8;
    for (int s = 0; s < seg; s++) {
      final double a0 = s * 6.2831853 / seg;
      final double a1 = (s + 1) * 6.2831853 / seg;
      _project(x, 0.02, z, camera.vp.storage, 0);
      _project(x + Mathx.cosApprox(a0) * radius, 0.02,
          z + Mathx.sinApprox(a0) * radius, camera.vp.storage, 1);
      _project(x + Mathx.cosApprox(a1) * radius, 0.02,
          z + Mathx.sinApprox(a1) * radius, camera.vp.storage, 2);
      if (_pw[0] <= 0 || _pw[1] <= 0 || _pw[2] <= 0) continue;
      final double depth = (_pw[0] + _pw[1] + _pw[2]) / 3.0;
      _pushTri(_alpha, _sx[0], _sy[0], _sx[1], _sy[1], _sx[2], _sy[2], packed,
          depth);
    }
  }

  void _emitFlatRing(double x, double z, double radius, double thickness,
      int segments, double phase, int packed) {
    final double r0 = radius - thickness * 0.5;
    final double r1 = radius + thickness * 0.5;
    for (int s = 0; s < segments; s++) {
      final double a0 = s * 6.2831853 / segments + phase;
      final double a1 = (s + 1) * 6.2831853 / segments + phase;
      final double c0 = Mathx.cosApprox(a0), s0 = Mathx.sinApprox(a0);
      final double c1 = Mathx.cosApprox(a1), s1 = Mathx.sinApprox(a1);
      _project(x + c0 * r1, 0.05, z + s0 * r1, camera.vp.storage, 0);
      _project(x + c1 * r1, 0.05, z + s1 * r1, camera.vp.storage, 1);
      _project(x + c1 * r0, 0.05, z + s1 * r0, camera.vp.storage, 2);
      _project(x + c0 * r0, 0.05, z + s0 * r0, camera.vp.storage, 3);
      if (_pw[0] <= 0 || _pw[1] <= 0 || _pw[2] <= 0 || _pw[3] <= 0) continue;
      final double depth = (_pw[0] + _pw[1] + _pw[2] + _pw[3]) / 4.0;
      _pushTri(_alpha, _sx[0], _sy[0], _sx[1], _sy[1], _sx[2], _sy[2], packed,
          depth);
      _pushTri(_alpha, _sx[0], _sy[0], _sx[2], _sy[2], _sx[3], _sy[3], packed,
          depth);
    }
  }

  /// Leque (arco de setor) no chão entre ângulos ±[halfDeg] ao redor do facing.
  void _emitArcDecal(double x, double z, double fx, double fz, double radius,
      double halfDeg, int segments, int packed) {
    final double baseAng = Mathx.atan2Approx(fz, fx);
    final double half = halfDeg * 3.14159265 / 180.0;
    for (int s = 0; s < segments; s++) {
      final double a0 = baseAng - half + (2 * half) * s / segments;
      final double a1 = baseAng - half + (2 * half) * (s + 1) / segments;
      _project(x, 0.03, z, camera.vp.storage, 0);
      _project(x + Mathx.cosApprox(a0) * radius, 0.03,
          z + Mathx.sinApprox(a0) * radius, camera.vp.storage, 1);
      _project(x + Mathx.cosApprox(a1) * radius, 0.03,
          z + Mathx.sinApprox(a1) * radius, camera.vp.storage, 2);
      if (_pw[0] <= 0 || _pw[1] <= 0 || _pw[2] <= 0) continue;
      final double depth = (_pw[0] + _pw[1] + _pw[2]) / 3.0;
      _pushTri(_alpha, _sx[0], _sy[0], _sx[1], _sy[1], _sx[2], _sy[2], packed,
          depth);
    }
  }

  /// Segmento plano (linha de mira / rastro de projétil).
  void _emitFlatSegment(_TriangleStore store, double x0, double z0, double x1,
      double z1, double y, double halfWidth, int packed) {
    double dx = x1 - x0;
    double dz = z1 - z0;
    final double len = Mathx.sqrtD(dx * dx + dz * dz);
    if (len < Mathx.epsilon) return;
    final double px = -dz / len * halfWidth;
    final double pz = dx / len * halfWidth;
    _project(x0 - px, y, z0 - pz, camera.vp.storage, 0);
    _project(x1 - px, y, z1 - pz, camera.vp.storage, 1);
    _project(x1 + px, y, z1 + pz, camera.vp.storage, 2);
    _project(x0 + px, y, z0 + pz, camera.vp.storage, 3);
    if (_pw[0] <= 0 || _pw[1] <= 0 || _pw[2] <= 0 || _pw[3] <= 0) return;
    final double depth = (_pw[0] + _pw[1] + _pw[2] + _pw[3]) / 4.0;
    _pushTri(store, _sx[0], _sy[0], _sx[1], _sy[1], _sx[2], _sy[2], packed,
        depth);
    _pushTri(store, _sx[0], _sy[0], _sx[2], _sy[2], _sx[3], _sy[3], packed,
        depth);
  }

  /// Billboard (quad sempre de frente para a câmera).
  void _emitBillboard(
      _TriangleStore store, double x, double y, double z, double size,
      int packed) {
    final Float64List r = camera.rightVec;
    final Float64List u = camera.upVec;
    final double hs = size * 0.5;
    _project(
        x - r[0] * hs - u[0] * hs, y - r[1] * hs - u[1] * hs,
        z - r[2] * hs - u[2] * hs, camera.vp.storage, 0);
    _project(
        x + r[0] * hs - u[0] * hs, y + r[1] * hs - u[1] * hs,
        z + r[2] * hs - u[2] * hs, camera.vp.storage, 1);
    _project(
        x + r[0] * hs + u[0] * hs, y + r[1] * hs + u[1] * hs,
        z + r[2] * hs + u[2] * hs, camera.vp.storage, 2);
    _project(
        x - r[0] * hs + u[0] * hs, y - r[1] * hs + u[1] * hs,
        z - r[2] * hs + u[2] * hs, camera.vp.storage, 3);
    if (_pw[0] <= 0 || _pw[1] <= 0 || _pw[2] <= 0 || _pw[3] <= 0) return;
    final double depth = (_pw[0] + _pw[1] + _pw[2] + _pw[3]) / 4.0;
    _pushTri(store, _sx[0], _sy[0], _sx[1], _sy[1], _sx[2], _sy[2], packed,
        depth);
    _pushTri(store, _sx[0], _sy[0], _sx[2], _sy[2], _sx[3], _sy[3], packed,
        depth);
  }

  /// Quad vertical alto (coluna de luz do portal) — sempre de frente.
  void _emitVerticalGlow(double x, double z, double height, double width,
      int packed) {
    final Float64List r = camera.rightVec;
    final double hw = width * 0.5;
    _project(x - r[0] * hw, 0.05, z - r[2] * hw, camera.vp.storage, 0);
    _project(x + r[0] * hw, 0.05, z + r[2] * hw, camera.vp.storage, 1);
    _project(x + r[0] * hw, height, z + r[2] * hw, camera.vp.storage, 2);
    _project(x - r[0] * hw, height, z - r[2] * hw, camera.vp.storage, 3);
    if (_pw[0] <= 0 || _pw[1] <= 0 || _pw[2] <= 0 || _pw[3] <= 0) return;
    final double depth = (_pw[0] + _pw[1] + _pw[2] + _pw[3]) / 4.0;
    _pushTri(_alpha, _sx[0], _sy[0], _sx[1], _sy[1], _sx[2], _sy[2], packed,
        depth);
    _pushTri(_alpha, _sx[0], _sy[0], _sx[2], _sy[2], _sx[3], _sy[3], packed,
        depth);
  }

  // -----------------------------------------------------------------
  // Textos de dano (pool de TextPainters)
  // -----------------------------------------------------------------
  late final List<TextPainter> _tpNormal = _makePainters(12, 0xEEFFFFFF,
      const <Shadow>[]);
  late final List<TextPainter> _tpCrit = _makePainters(
      18, 0xFFFFC94C, const <Shadow>[Shadow(blurRadius: 0, offset: Offset(1.2, 1.2), color: Color(0x99000000))]);
  late final List<TextPainter> _tpHurt = _makePainters(
      13, 0xFFFF6A5A, const <Shadow>[]);

  int _cursorNormal = 0;
  int _cursorCrit = 0;
  int _cursorHurt = 0;

  static List<TextPainter> _makePainters(
      double size, int color, List<Shadow> shadows) {
    final TextStyle style = TextStyle(
      color: Color(color),
      fontSize: size,
      fontWeight: FontWeight.w800,
      shadows: shadows,
    );
    return List<TextPainter>.generate(
      6,
      (_) => TextPainter(
        text: TextSpan(text: '0', style: style),
        textDirection: TextDirection.ltr,
      ),
      growable: false,
    );
  }

  void _drawDamageTexts(Canvas canvas, GameWorld world) {
    final List<DamageText> items = world.damageTexts.items;
    for (int i = 0; i < items.length; i++) {
      final DamageText d = items[i];
      if (!d.active) continue;
      if (!_frustumSphere(d.x, d.y, d.z, 1.0)) continue;
      final double k = Mathx.clamp01(d.t / d.ttl);
      final double ease = 1.0 - (1.0 - k) * (1.0 - k);
      _project(d.x, d.y + 1.15 * ease, d.z, camera.vp.storage, 0);
      if (_pw[0] <= 0) continue;
      final double alpha = k < 0.72 ? 1.0 : 1.0 - (k - 0.72) / 0.28;
      TextPainter tp;
      int cursor;
      if (d.colorTag == DamageColor.crit) {
        tp = _tpCrit[_cursorCrit];
        cursor = (_cursorCrit + 1) % _tpCrit.length;
        _cursorCrit = cursor;
      } else if (d.colorTag == DamageColor.playerHurt) {
        tp = _tpHurt[_cursorHurt];
        cursor = (_cursorHurt + 1) % _tpHurt.length;
        _cursorHurt = cursor;
      } else {
        tp = _tpNormal[_cursorNormal];
        cursor = (_cursorNormal + 1) % _tpNormal.length;
        _cursorNormal = cursor;
      }
      tp.text = TextSpan(
        text: d.value.toString(),
        style: tp.text!.style!,
      );
      tp.textDirection = TextDirection.ltr;
      tp.layout();
      final double dx = _sx[0] - tp.width * 0.5;
      final double dy = _sy[0] - tp.height - 8;
      tp.paint(canvas, Offset(dx, dy));
      // (alpha aplicado via escala futura; fade curto já limita a poluição)
    }
  }

  // -----------------------------------------------------------------
  // Utilitários de projeção/matriz
  // -----------------------------------------------------------------
  void _project(double x, double y, double z, Float64List m, int slot) {
    final double cw = m[3] * x + m[7] * y + m[11] * z + m[15];
    if (cw <= 0.02) {
      _pw[slot] = -1;
      return;
    }
    final double inv = 1.0 / cw;
    final double cx = (m[0] * x + m[4] * y + m[8] * z + m[12]) * inv;
    final double cy = (m[1] * x + m[5] * y + m[9] * z + m[13]) * inv;
    _sx[slot] = (cx * 0.5 + 0.5) * _width;
    _sy[slot] = (0.5 - cy * 0.5) * _height;
    _pw[slot] = cw;
  }

  // Mesma projeção (nominal: usa matriz composta modelo·VP).
  void _projectM(double x, double y, double z, Float64List m, int slot) {
    _project(x, y, z, m, slot);
  }

  void _composeModel(
    Float64List m,
    double x,
    double y,
    double z,
    double fx,
    double fz,
    double squash,
  ) {
    // Column-major: col0 = forward (fx,0,fz), col1 = up (escala vertical
    // modificada pelo squash), col2 = lateral (fz,0,−fx).
    m[0] = fx;
    m[1] = 0;
    m[2] = fz;
    m[3] = 0;
    m[4] = 0;
    m[5] = squash;
    m[6] = 0;
    m[7] = 0;
    m[8] = fz;
    m[9] = 0;
    m[10] = -fx;
    m[11] = 0;
    m[12] = x;
    m[13] = y;
    m[14] = z;
    m[15] = 1;
  }

  static void _matMul(Float64List out, Float64List a, Float64List b) {
    for (int c = 0; c < 4; c++) {
      final int co = c * 4;
      for (int r = 0; r < 4; r++) {
        out[co + r] = a[r] * b[co] +
            a[4 + r] * b[co + 1] +
            a[8 + r] * b[co + 2] +
            a[12 + r] * b[co + 3];
      }
    }
  }

  double _quickDepth(double x, double z) {
    _project(x, 1.0, z, camera.vp.storage, 7);
    return _pw[7];
  }

  bool _frustumSphere(double x, double y, double z, double radius) {
    return camera.frustum.containsSphere(x, y, z, radius);
  }

  // -----------------------------------------------------------------
  // Sort + flush
  // -----------------------------------------------------------------
  void _pushTri(
    _TriangleStore store,
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    int packed,
    double depth,
  ) {
    if (store.isFull) return;
    final int i = store.count;
    final int o = i * 6;
    store.coords[o] = x0;
    store.coords[o + 1] = y0;
    store.coords[o + 2] = x1;
    store.coords[o + 3] = y1;
    store.coords[o + 4] = x2;
    store.coords[o + 5] = y2;
    store.colors[i] = packed;
    store.depths[i] = depth;
    store.count = i + 1;
  }

  void _flushStore(_TriangleStore store, _VertexBatch batch) {
    final int n = store.count;
    if (n == 0) return;
    // Bins por profundidade (0 = perto, 127 = longe). Desenhamos do fundo
    // para a frente (painter's algorithm).
    for (int b = 0; b < _bins; b++) {
      _binCount[b] = 0;
    }
    for (int i = 0; i < n; i++) {
      int bin = ((store.depths[i] - _nearPlane) /
              (_farPlane - _nearPlane) *
              _bins)
          .floor();
      if (bin < 0) bin = 0;
      if (bin >= _bins) bin = _bins - 1;
      _binCount[bin]++;
    }
    int acc = 0;
    for (int b = 0; b < _bins; b++) {
      _binStart[b] = acc;
      _binCursor[b] = acc;
      acc += _binCount[b];
    }
    for (int i = 0; i < n; i++) {
      int bin = ((store.depths[i] - _nearPlane) /
              (_farPlane - _nearPlane) *
              _bins)
          .floor();
      if (bin < 0) bin = 0;
      if (bin >= _bins) bin = _bins - 1;
      store.order[_binCursor[bin]++] = i;
    }
    // Pinta do bin mais distante para o mais próximo.
    for (int b = _bins - 1; b >= 0; b--) {
      final int end = _binStart[b] + _binCount[b];
      for (int k = _binStart[b]; k < end; k++) {
        final int i = store.order[k];
        final int o = i * 6;
        batch.addTriangle(
          store.coords[o],
          store.coords[o + 1],
          store.coords[o + 2],
          store.coords[o + 3],
          store.coords[o + 4],
          store.coords[o + 5],
          _cachedColor(store.colors[i]),
        );
      }
    }
  }

  Color _cachedColor(int packed) {
    final Color? existing = _colorCache[packed];
    if (existing != null) return existing;
    final Color created = Color(packed);
    _colorCache[packed] = created;
    return created;
  }

  // -----------------------------------------------------------------
  // Empacotamento de cor (quantizado para manter o cache limitado)
  // -----------------------------------------------------------------
  int _packOpaque(double r, double g, double b) {
    return 0xFF000000 |
        _quantChannel(r) << 16 |
        _quantChannel(g) << 8 |
        _quantChannel(b);
  }

  int _packAlpha(double r, double g, double b, double a) {
    int ai = (a * 255 + 0.5).floor();
    if (ai > 255) ai = 255;
    if (ai < 0) ai = 0;
    ai = (ai >> 2) << 2;
    return ai << 24 |
        _quantChannel(r) << 16 |
        _quantChannel(g) << 8 |
        _quantChannel(b);
  }

  int _quantChannel(double v) {
    int c = (v * 255 + 0.5).floor();
    if (c > 255) c = 255;
    if (c < 0) c = 0;
    return (c >> 3) << 3;
  }

  int Function(double, double, double) _packAlphaFor(double fade) {
    return (double r, double g, double b) =>
        _packAlpha(r, g, b, 0.92 * fade + 0.08);
  }
}
