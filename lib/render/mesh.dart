// Project A.S.C.E.N.T — malhas 3D procedurais.
//
// `MeshBuilder` acumula triângulos com normais e cores por vértice em
// buffers tipados. `MeshData` é imutável após `finish()` — estáticos do
// andar são embaked uma vez por andar; personagens são transformados
// por frame via matriz de modelo.
//
// Iluminação: Lambert com direção fixa + ambiente, pré-calculado por face
// (flat shading estilizado). Nada de texturas — cor sólida por face.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Direção da luz (unitária, apontando PARA a luz).
/// Normal (0,1,0) → face de topo bem iluminada; leste escurece.
const double kLightX = -0.5003;
const double kLightY = 0.8004;
const double kLightZ = -0.3302;
const double kAmbient = 0.52;

/// Sombreamento Lambert + ambiente para uma normal unitária.
double shadeForNormal(double nx, double ny, double nz) {
  double d = nx * kLightX + ny * kLightY + nz * kLightZ;
  if (d < 0) d = 0;
  return kAmbient + (1.0 - kAmbient) * d;
}

final class MeshData {
  final Float32List positions; // 3 floats por vértice
  final Float32List normals; // 3 floats por vértice
  final Float32List colors; // 3 floats por vértice (albedo já iluminado p/ estáticos)
  final int vertexCount;
  final int triangleCount;

  const MeshData(
    this.positions,
    this.normals,
    this.colors,
    this.vertexCount,
    this.triangleCount,
  );
}

final class MeshBuilder {
  Float32List _positions = Float32List(3072);
  Float32List _normals = Float32List(3072);
  Float32List _colors = Float32List(3072);
  int _vertexCount = 0;

  void reset() {
    _vertexCount = 0;
  }

  void _grow() {
    final int newLen = _positions.length * 2;
    final Float32List p = Float32List(newLen);
    p.setAll(0, _positions);
    _positions = p;
    final Float32List n = Float32List(newLen);
    n.setAll(0, _normals);
    _normals = n;
    final Float32List c = Float32List(newLen);
    c.setAll(0, _colors);
    _colors = c;
  }

  void _vertex(
    double x,
    double y,
    double z,
    double nx,
    double ny,
    double nz,
    double shade,
    double r,
    double g,
    double b,
  ) {
    if (_vertexCount * 3 + 3 > _positions.length) {
      _grow();
    }
    final int o = _vertexCount * 3;
    _positions[o] = x;
    _positions[o + 1] = y;
    _positions[o + 2] = z;
    _normals[o] = nx;
    _normals[o + 1] = ny;
    _normals[o + 2] = nz;
    _colors[o] = r * shade;
    _colors[o + 1] = g * shade;
    _colors[o + 2] = b * shade;
    _vertexCount++;
  }

  /// Triângulo com cor plana (flat shading) e normal de face.
  void addTriangle(
    double ax, double ay, double az,
    double bx, double by, double bz,
    double cx, double cy, double cz,
    double nx, double ny, double nz,
    double r, double g, double b,
  ) {
    final double shade = shadeForNormal(nx, ny, nz);
    _vertex(ax, ay, az, nx, ny, nz, shade, r, g, b);
    _vertex(bx, by, bz, nx, ny, nz, shade, r, g, b);
    _vertex(cx, cy, cz, nx, ny, nz, shade, r, g, b);
  }

  /// Quad em sentido anti-horário visto de cima (normal para cima).
  void addQuad(
    double ax, double ay, double az,
    double bx, double by, double bz,
    double cx, double cy, double cz,
    double dx, double dy, double dz,
    double nx, double ny, double nz,
    double r, double g, double b,
  ) {
    addTriangle(ax, ay, az, bx, by, bz, cx, cy, cz, nx, ny, nz, r, g, b);
    addTriangle(ax, ay, az, cx, cy, cz, dx, dy, dz, nx, ny, nz, r, g, b);
  }

  /// Caixa AABB (eixo alinhada) com centro [cx,cy,cz] e meia-dimensão
  /// [hx,hy,hz]. 12 triângulos.
  void addBox(
    double cx,
    double cy,
    double cz,
    double hx,
    double hy,
    double hz,
    double r,
    double g,
    double b,
  ) {
    final double x0 = cx - hx, x1 = cx + hx;
    final double y0 = cy - hy, y1 = cy + hy;
    final double z0 = cz - hz, z1 = cz + hz;
    // topo (+Y)
    addQuad(
      x0, y1, z0, x1, y1, z0, x1, y1, z1, x0, y1, z1,
      0, 1, 0, r, g, b,
    );
    // base (−Y) — visível só de baixo, mantida para plataformas suspensas
    addQuad(
      x0, y0, z1, x1, y0, z1, x1, y0, z0, x0, y0, z0,
      0, -1, 0, r * 0.8, g * 0.8, b * 0.8,
    );
    // frente (+Z)
    addQuad(
      x0, y1, z1, x1, y1, z1, x1, y0, z1, x0, y0, z1,
      0, 0, 1, r, g, b,
    );
    // trás (−Z)
    addQuad(
      x1, y1, z0, x0, y1, z0, x0, y0, z0, x1, y0, z0,
      0, 0, -1, r, g, b,
    );
    // direita (+X)
    addQuad(
      x1, y1, z1, x1, y1, z0, x1, y0, z0, x1, y0, z1,
      1, 0, 0, r, g, b,
    );
    // esquerda (−X)
    addQuad(
      x0, y1, z0, x0, y1, z1, x0, y0, z1, x0, y0, z0,
      -1, 0, 0, r, g, b,
    );
  }

  /// Caixa rotacionada em torno de Y por [yaw] (usada no bake de decor).
  void addRotatedBox(
    double cx,
    double cy,
    double cz,
    double hx,
    double hy,
    double hz,
    double yaw,
    double r,
    double g,
    double b,
  ) {
    final double cosA = math.cos(yaw);
    final double sinA = math.sin(yaw);
    // Cantos locais → mundo com rotação Y.
    final Float64List px = Float64List(8);
    final Float64List py = Float64List(8);
    final Float64List pz = Float64List(8);
    int i = 0;
    for (int sy = 0; sy < 2; sy++) {
      final double ly = sy == 0 ? -hy : hy;
      for (int sz = 0; sz < 2; sz++) {
        for (int sx = 0; sx < 2; sx++) {
          final double lx = sx == 0 ? -hx : hx;
          final double lz = sz == 0 ? -hz : hz;
          px[i] = cx + lx * cosA + lz * sinA;
          py[i] = cy + ly;
          pz[i] = cz - lx * sinA + lz * cosA;
          i++;
        }
      }
    }
    // Índices dos cantos: 0:(-,y0,-) 1:(+,y0,-) 2:(+,y0,+) 3:(-,y0,+)
    //                    4:(-,y1,-) 5:(+,y1,-) 6:(+,y1,+) 7:(-,y1,+)
    void face(int a, int b, int c, int d, double nx, double ny, double nz,
        double fr, double fg, double fb) {
      addQuad(
        px[a], py[a], pz[a],
        px[b], py[b], pz[b],
        px[c], py[c], pz[c],
        px[d], py[d], pz[d],
        nx * cosA + nz * sinA, ny, -nx * sinA + nz * cosA,
        fr, fg, fb,
      );
    }

    face(4, 5, 6, 7, 0, 1, 0, r, g, b);
    face(3, 2, 1, 0, 0, -1, 0, r * 0.8, g * 0.8, b * 0.8);
    face(7, 6, 2, 3, 0, 0, 1, r, g, b); // +Z (rotacionado)
    face(5, 4, 0, 1, 0, 0, -1, r, g, b);
    face(6, 5, 1, 2, 1, 0, 0, r, g, b); // +X
    face(4, 7, 3, 0, -1, 0, 0, r, g, b);
  }

  /// Cilindro (lados + tampa superior) — pedestal do portal, pilares redondos.
  void addCylinder(
    double cx,
    double cy,
    double cz,
    double radius,
    double height,
    int segments,
    double r,
    double g,
    double b,
  ) {
    for (int s = 0; s < segments; s++) {
      final double a0 = s * 6.2831853 / segments;
      final double a1 = (s + 1) * 6.2831853 / segments;
      final double x0 = cx + math.cos(a0) * radius;
      final double z0 = cz + math.sin(a0) * radius;
      final double x1 = cx + math.cos(a1) * radius;
      final double z1 = cz + math.sin(a1) * radius;
      final double nx0 = math.cos(a0), nz0 = math.sin(a0);
      final double nx1 = math.cos(a1), nz1 = math.sin(a1);
      // Lado = 2 triângulos (6 vértices não-indexados), normal radial da face.
      final double midNx = math.cos(a0 + 3.14159265 / segments);
      final double midNz = math.sin(a0 + 3.14159265 / segments);
      final double shade = shadeForNormal(midNx, 0, midNz);
      _vertex(x0, cy + height, z0, midNx, 0, midNz, shade, r, g, b);
      _vertex(x1, cy + height, z1, midNx, 0, midNz, shade, r, g, b);
      _vertex(x1, cy, z1, midNx, 0, midNz, shade, r, g, b);
      _vertex(x0, cy + height, z0, midNx, 0, midNz, shade, r, g, b);
      _vertex(x1, cy, z1, midNx, 0, midNz, shade, r, g, b);
      _vertex(x0, cy, z0, midNx, 0, midNz, shade, r, g, b);
    }
    // Tampa superior: fan de triângulos.
    for (int s = 0; s < segments; s++) {
      final double a0 = s * 6.2831853 / segments;
      final double a1 = (s + 1) * 6.2831853 / segments;
      addTriangle(
        cx, cy + height, cz,
        cx + math.cos(a0) * radius, cy + height, cz + math.sin(a0) * radius,
        cx + math.cos(a1) * radius, cy + height, cz + math.sin(a1) * radius,
        0, 1, 0, r, g, b,
      );
    }
  }

  MeshData finish() {
    final int v = _vertexCount;
    final Float32List p = Float32List(v * 3);
    p.setAll(0, _positions);
    final Float32List n = Float32List(v * 3);
    n.setAll(0, _normals);
    final Float32List c = Float32List(v * 3);
    c.setAll(0, _colors);
    final MeshData mesh = MeshData(p, n, c, v, v ~/ 3);
    reset();
    return mesh;
  }
}
