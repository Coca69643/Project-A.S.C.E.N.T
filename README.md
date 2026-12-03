# Project A.S.C.E.N.T

Action Roguelike Dungeon Crawler 3D **vertical** para Android — suba a torre, limpe os andares, escolha uma carta de melhoria e repita, cada vez mais difícil. Inspirado em Project R.I.F.E (Supercell). Offline, landscape, 60 fps.

Aplicação sucessora do "Projeto Arena" (código legado preservado em `_LegacyArchive/`), mantendo o mesmo `applicationId` (`com.duckdream.projectarena`) e o mesmo esquema de assinatura (`NEON_BREACH_*`) para atualização direta dos installs existentes (versionCode 80 ≥ 74).

## Como jogar

- **Joystick virtual flutuante** (lado esquerdo da tela) move o herói; a câmera isométrica (~45°) segue com suavização.
- **Botão de ataque** encadeia um combo de 3 golpes (o 3º tem arco amplo e lançamento vertical).
- **Botão AoE** explode em área ao redor do herói (recarga longa).
- **Botão de dash** esquiva com i-frames (recarga curta).
- Limpe o andar (abra o portal do elevador), entre nele e **escolha 1 de 3 cartas** (raridades comum/rara/épica, pesos 62/30/8).
- 12 andares; a cada andar os inimigos ficam mais rápidos, fortes e numerosos. Morreu = fim da run.

## Arquitetura

- **Flutter (Dart AOT)** — dependência única: `vector_math`. Zero `dynamic`, zero reflexão, zero `.glb`.
- **Renderer 3D próprio** sobre `dart:ui`/Impeller com projeção feita em Dart (`lib/render/`): geometria 100% procedural (chão xadrez, paredes, pilares, caixas, plataformas, escombros, portal, 3 personagens), iluminação Lambert embutida, névoa por distância, frustum culling + culling por setor, painter ordenado (128 bins far→near), `drawVertices`.
- **Física cinemática própria** (`lib/game/physics/`): gravidade acelerada com fast-fall, AABB + cápsula, wall-slide, step-up, knockback amortecido, raycast DDA com broadphase em grade.
- **Simulação determinística** (`lib/game/sim/`): passo fixo de 1/60 s, `Mathx`/`Rng` xorshift64* determinísticos (sem `dart:math`), FSMs seladas (`GameState`: Boot→FloorIntro→Combat→CardDraft→Victory/GameOver; `EntityState`: Idle/Move/AttackWindup/AttackActive/Dash/Stagger/Dead), bitmaskas de colisão inteiras, pools pré-alocados (zero alocação em combate).
- **IA**: Grunt (steering com desvio de obstáculos, windup telegrafado, knockback) e Sniper (mantém distância, linha de mira telegrafada, projétil pooled).
- **Gerador procedural de andares** (`lib/game/world/generator.dart`): arena 22×22, setores 3×3, pilares/caixas/plataformas, BFS garante caminho spawn→portal.

## Árvore do código

```
lib/
  main.dart, app.dart       — entry (landscape lock, immersive) + MaterialApp dark
  game/core/                — mathx (Mathx/Rng/Frustum), clock 1/60, events, input
  game/physics/             — bitmaskas + motor cinemático (AABB, DDA, LOS)
  game/sim/                 — config, stats, upgrades (12 cartas), entidades (FSMs),
                              combate, player, inimigos, efeitos/projéteis, run, world
  game/world/               — layout do andar + TowerFloorGenerator (BFS)
  render/                   — paletas, mesh builder, procedural, câmera iso, renderer
  ui/                       — GamePage (loop Ticker→clock→tick), joystick/botões, HUD, overlays
android/                    — host Gradle KTS (AGP 9.1.0 / Gradle 9.3.1 / KGP 2.4.0)
test/                       — física, gerador, combate, upgrades, sim, render, math/RNG
tool/                       — verify_ci_policy.py (guarda de CI) e check_dart.py (estático)
.github/workflows/          — android-release.yml (analyze/test/build/sign/publish)
_LegacyArchive/             — código legado do "Projeto Arena" (não compilado)
```

## CI (GitHub Actions)

`.github/workflows/android-release.yml` — `flutter analyze` → `flutter test --reporter expanded` → `flutter build apk --release --target-platform android-arm64` → validação de badging (pacote `com.duckdream.projectarena`, versionCode 80, label `Project A.S.C.E.N.T`) → `apksigner verify` → artefato `Project-ASCENT-1.0.0-arm64.apk` (+`.sha256`) → release GitHub na tag `project-ascent-1.0.0` (checa antes que ela não exista; a tag legada `project-arena-1.8.0` permanece intocada).

Assinatura release: secrets `NEON_BREACH_KEYSTORE_BASE64`, `NEON_BREACH_KEYSTORE_PASSWORD`, `NEON_BREACH_KEY_ALIAS`, `NEON_BREACH_KEY_PASSWORD` (branch `main`); sem secrets o build cai para debug-signing (PRs).

## Desenvolvimento

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
```

`tool/check_dart.py` roda sem SDK (balanço de delimitadores, imports, proibições `dynamic`/`dart:mirrors`/`dart:math` em `lib/game/**`) — útil em sandboxes sem Flutter instalado, mas **não substitui** `flutter analyze`.

## Histórico

- **1.0.0 (80)** — primeira versão jogável: torre de 12 andares, 2 arquétipos de inimigo, combo de 3 golpes, AoE, dash com i-frames, CardDraft com 12 cartas, renderer 3D procedural, física cinemática própria, CI completo de build+release.
- Versões ≤ 1.8.0 (72) do MOBA "Projeto Arena": ver `_LegacyArchive/` e `_LegacyArchive/CHANGELOG.md`.
