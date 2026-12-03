// Project A.S.C.E.N.T — paletas estilizadas por tema de andar.
//
// Cores empacotadas em 0xRRGGBB; o renderer desempacota e aplica
// iluminação direcional + névoa de distância. 5 temas ciclam pela torre.
library;

import 'dart:typed_data';

final class FloorPalette {
  final int floorA;
  final int floorB;
  final int grid;
  final int wall;
  final int wallTop;
  final int pillar;
  final int crate;
  final int crateTop;
  final int platform;
  final int platformTop;
  final int accent;
  final int fog;
  final int rubble;

  const FloorPalette({
    required this.floorA,
    required this.floorB,
    required this.grid,
    required this.wall,
    required this.wallTop,
    required this.pillar,
    required this.crate,
    required this.crateTop,
    required this.platform,
    required this.platformTop,
    required this.accent,
    required this.fog,
    required this.rubble,
  });
}

abstract final class Palettes {
  static const FloorPalette moss = FloorPalette(
    floorA: 0x2E3A46, floorB: 0x333F4C, grid: 0x1E2730,
    wall: 0x46586B, wallTop: 0x54687E, pillar: 0x50647A,
    crate: 0x6B5A44, crateTop: 0x7A6850, platform: 0x3C4E60,
    platformTop: 0x4A617A, accent: 0x59D1C8, fog: 0x0D1319,
    rubble: 0x56677A,
  );

  static const FloorPalette ember = FloorPalette(
    floorA: 0x392C28, floorB: 0x41322C, grid: 0x241B18,
    wall: 0x5C4038, wallTop: 0x6E4E44, pillar: 0x654840,
    crate: 0x70503C, crateTop: 0x825E46, platform: 0x4A3630,
    platformTop: 0x5C423A, accent: 0xFF8A50, fog: 0x160C0A,
    rubble: 0x6E5348,
  );

  static const FloorPalette frost = FloorPalette(
    floorA: 0x2B3644, floorB: 0x313D4C, grid: 0x1B2430,
    wall: 0x3E5468, wallTop: 0x4C6880, pillar: 0x46607A,
    crate: 0x566876, crateTop: 0x64798A, platform: 0x37485C,
    platformTop: 0x43587A, accent: 0x7FD4FF, fog: 0x0A111A,
    rubble: 0x5C7286,
  );

  static const FloorPalette violet = FloorPalette(
    floorA: 0x2F2A40, floorB: 0x352F49, grid: 0x1E1A2C,
    wall: 0x4A3E66, wallTop: 0x5A4C7C, pillar: 0x544678,
    crate: 0x5E4C68, crateTop: 0x6E5A7A, platform: 0x3C3456,
    platformTop: 0x4A4068, accent: 0xB18CFF, fog: 0x100B18,
    rubble: 0x63557E,
  );

  static const FloorPalette gilded = FloorPalette(
    floorA: 0x393225, floorB: 0x41382A, grid: 0x251F15,
    wall: 0x5C5034, wallTop: 0x6E6040, pillar: 0x665838,
    crate: 0x6E5C3C, crateTop: 0x806C46, platform: 0x463C28,
    platformTop: 0x564A30, accent: 0xFFD166, fog: 0x14100A,
    rubble: 0x746448,
  );

  static const List<FloorPalette> all = <FloorPalette>[
    moss, ember, frost, violet, gilded,
  ];

  static FloorPalette forFloor(int floorNumber) {
    final int idx = (floorNumber - 1) % all.length;
    return all[idx < 0 ? idx + all.length : idx];
  }

  /// Desempacota 0xRRGGBB para (r, g, b) em [0,1] dentro de [out, o..o+2].
  static void unpack(int packed, Float64List out, int o) {
    out[o] = ((packed >> 16) & 0xFF) / 255.0;
    out[o + 1] = ((packed >> 8) & 0xFF) / 255.0;
    out[o + 2] = (packed & 0xFF) / 255.0;
  }
}
