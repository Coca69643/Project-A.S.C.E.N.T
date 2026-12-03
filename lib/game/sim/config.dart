// Project A.S.C.E.N.T — configuração de balanceamento e constantes do jogo.
//
// Tudo em unidades SI (metros, segundos). Valores arcades: TTK curto,
// telegrafia clara, janelas de combo generosas.
library;

abstract final class GameConfig {
  // --- Estrutura da torre ---
  static const double arenaSize = 22.0;
  static const int maxFloors = 12;
  static const int sectorsPerSide = 3;
  static const double floorWallHeight = 2.6;
  static const double pillarHeight = 2.2;
  static const double crateHeight = 1.0;
  static const double platformHeight = 0.55;

  // --- Intro do andar / drop-in ---
  static const double floorIntroDuration = 1.5;
  static const double spawnDropHeight = 7.0;
  static const double spawnDelayStep = 0.15;

  // --- Jogador ---
  static const double playerSpeed = 4.6;
  static const double playerStepHeight = GameConfig.platformHeight;
  static const double playerRadius = 0.35;
  static const double playerHeight = 1.6;
  static const int playerBaseHp = 100;
  static const double playerAttackSlow = 0.45; // move lento enquanto ataca

  // --- Combo de ataque básico (3 golpes) ---
  // [windup, active, recover, dano, alcance, arco°, knockback]
  static const double combo1Windup = 0.09;
  static const double combo1Active = 0.10;
  static const double combo1Recover = 0.20;
  static const double combo1Damage = 14;
  static const double combo1Range = 2.0;
  static const double combo1ArcCos = 0.6427876; // cos(50°) — arco 100°
  static const double combo1Knock = 5.0;

  static const double combo2Windup = 0.09;
  static const double combo2Active = 0.10;
  static const double combo2Recover = 0.22;
  static const double combo2Damage = 17;
  static const double combo2Range = 2.0;
  static const double combo2ArcCos = 0.5735764; // cos(55°) — arco 110°
  static const double combo2Knock = 6.0;

  static const double combo3Windup = 0.14;
  static const double combo3Active = 0.13;
  static const double combo3Recover = 0.34;
  static const double combo3Damage = 28;
  static const double combo3Range = 2.4;
  static const double combo3ArcCos = 0.2588190; // cos(75°) — arco 150°
  static const double combo3Knock = 10.0;
  static const double combo3VerticalPop = 3.5; // pequeno lançamento vertical

  static const double comboWindowTime = 0.55; // janela p/ encadear o próximo golpe
  static const double attackLungeSpeed = 1.9; // avanço durante o windup

  // --- Habilidade AoE ---
  static const double aoeWindup = 0.16;
  static const double aoeActive = 0.12;
  static const double aoeRecover = 0.30;
  static const double aoeDamage = 22;
  static const double aoeKnock = 9.0;
  static const double aoeBaseRadius = 3.4;
  static const double aoeCooldown = 8.0;

  // --- Dash ---
  static const double dashSpeed = 12.0;
  static const double dashDuration = 0.22;
  static const double dashIframeBuffer = 0.05; // i-frames extras após o dash
  static const double dashCooldown = 1.4;
  static const double hurtInvulnerability = 0.40; // misericórdia pós-hit

  // --- Portal / elevador ---
  static const double portalRadius = 1.15;

  // --- Aggro ---
  static const double gruntAggroRange = 15.0;
  static const double deaggroRange = 19.0;

  // --- Inimigos: base (escalonados por GameConfig.floorScale) ---
  static const double gruntBaseHp = 34;
  static const double gruntBaseDamage = 10;
  static const double gruntSpeed = 3.1;
  static const double gruntSpeedPerFloor = 0.05;
  static const double gruntMaxSpeed = 4.3;
  static const double gruntAttackRange = 1.65;
  static const double gruntWindup = 0.50;
  static const double gruntAttackActive = 0.12;
  static const double gruntCooldown = 1.0;
  static const double gruntKnock = 4.0;
  static const double gruntArcCos = 0.6427876; // arco de 100°

  static const double sniperBaseHp = 22;
  static const double sniperBaseDamage = 12;
  static const double sniperSpeed = 2.6;
  static const double sniperPrefMinRange = 6.0;
  static const double sniperPrefMaxRange = 10.5;
  static const double sniperWindup = 0.85;
  static const double sniperAimLockFraction = 0.65; // trava a mira a 65% do windup
  static const double sniperAttackActive = 0.12;
  static const double sniperCooldown = 1.8;
  static const double sniperProjectileSpeed = 10.5;
  static const double sniperProjectileHeight = 1.0;

  // --- IA ---
  static const double enemyStaggerTime = 0.25;
  static const double enemyStepHeight = GameConfig.platformHeight;
  static const double whiskerLength = 2.0;
  static const double whisker40Cos = 0.7660444; // cos(40°)
  static const double whisker40Sin = 0.6427876; // sin(40°)
  static const double separationRadius = 1.15;
  static const double separationWeight = 1.6;
  static const double playerRepulsion = 0.9;

  // --- pools ---
  static const int enemyPoolSize = 20;
  static const int projectilePoolSize = 64;
  static const int particlePoolSize = 256;
  static const int fxPoolSize = 64;
  static const int damageTextPoolSize = 24;

  // --- culling / otimização ---
  static const double aiNearDistance = 14.0; // steering completo
  static const double aiFarDistance = 24.0; // IA suspensa (só física/timers)
  static const int aiFarTickDivisor = 4; // decisões recalculadas 1/N quando longe
  static const double renderCullDistance = 30.0;

  // --- escalonamento por andar ---
  static double floorScale(int floor) => 1.0 + 0.16 * (floor - 1);
}
