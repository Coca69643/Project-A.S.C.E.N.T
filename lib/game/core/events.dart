// Project A.S.C.E.N.T — fila de eventos de apresentação.
//
// A simulação não conhece renderização: ela publica eventos num anel de
// tamanho fixo (impactos, tremores de câmera, portal aberto...) que o
// renderer drena uma vez por frame. Estruturas pré-alocadas — zero alocação
// durante o combate.
library;

abstract final class EvType {
  static const int hit = 0;
  static const int crit = 1;
  static const int playerHurt = 2;
  static const int enemyDied = 3;
  static const int portalOpen = 4;
  static const int dash = 5;
  static const int aoeBlast = 6;
  static const int land = 7;
  static const int floorClear = 8;
  static const int shotFired = 9;
}

/// Evento mutável reutilizado (um único objeto por slot do anel).
final class SimEvent {
  int type = 0;
  double x = 0;
  double y = 0;
  double z = 0;
  double a = 0; // dado auxiliar (intensidade, etc.)
}

final class GameEvents {
  static const int capacity = 64;
  final List<SimEvent> _slots;
  int _count = 0;
  int _head = 0;
  int _readIndex = 0;

  GameEvents() : _slots = List<SimEvent>.generate(capacity, (_) => SimEvent());

  void push(int type, double x, double y, double z, [double a = 0]) {
    if (_count >= capacity) return; // anel cheio: descarta (não aloca)
    final int idx = (_head + _count) % capacity;
    final SimEvent e = _slots[idx];
    e.type = type;
    e.x = x;
    e.y = y;
    e.z = z;
    e.a = a;
    _count++;
  }

  int get count => _count;

  /// Reinicia o cursor de leitura (chamado pelo renderer antes de iterar).
  void beginRead() {
    _readIndex = 0;
  }

  /// Itera os eventos pendentes; devolve null ao terminar.
  SimEvent? next() {
    if (_readIndex >= _count) return null;
    final SimEvent e = _slots[(_head + _readIndex) % capacity];
    _readIndex++;
    return e;
  }

  /// Descarta todos os eventos pendentes (chamado após o render).
  void clear() {
    _count = 0;
    _head = 0;
    _readIndex = 0;
  }
}
