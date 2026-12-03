#!/usr/bin/env python3
"""Guarda de política de CI do Project A.S.C.E.N.T.

Verifica (estaticamente) que o workflow de release mantém as garantias do
repositório: análise estática, testes, build ARM64, verificação de
assinatura, segredos carregados apenas em builds confiáveis da main,
publicação em job separado sem sobrescrever releases.
"""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github" / "workflows" / "android-release.yml"
PUBSPEC = ROOT / "pubspec.yaml"
APP_GRADLE = ROOT / "android" / "app" / "build.gradle.kts"

TRUSTED = "github.ref == 'refs/heads/main' && github.event_name != 'pull_request'"


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(f"CI policy validation failed: {message}")


def main() -> None:
    workflow = WORKFLOW.read_text(encoding="utf-8")
    pubspec = PUBSPEC.read_text(encoding="utf-8")
    gradle = APP_GRADLE.read_text(encoding="utf-8")

    # Versão name+code no pubspec.
    version_match = re.search(
        r"(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$", pubspec
    )
    require(version_match is not None, "pubspec version must use name+code form.")
    version_name, version_code = version_match.groups()

    # Identidade do legado preservada.
    require(
        "com.duckdream.projectarena" in gradle,
        "applicationId com.duckdream.projectarena deve ser preservado.",
    )
    require(
        "com.duckdream.projectarena" in workflow,
        "CI precisa validar a identidade do APK.",
    )
    require(
        f"versionCode='{version_code}'" in workflow,
        f"CI precisa validar versionCode {version_code}.",
    )
    require(
        f"versionName='{version_name}'" in workflow,
        f"CI precisa validar versionName {version_name}.",
    )

    # Sem dependências com hooks nativos (renderer é 100% dart:ui).
    require(
        "flutter_scene" not in pubspec and "hooks:" not in pubspec,
        "pubspec não deve depender de flutter_scene/hooks nativos.",
    )

    # Etapas obrigatórias de verificação.
    require("pull_request:" in workflow, "PRs devem executar a verificação.")
    require("flutter analyze" in workflow, "análise estática obrigatória.")
    require(
        "flutter test --reporter expanded" in workflow,
        "testes unitários obrigatórios.",
    )
    require(
        "flutter build apk --release --target-platform android-arm64" in workflow,
        "build ARM64 release obrigatório.",
    )
    require(
        "verify --verbose --print-certs" in workflow,
        "assinatura do APK deve ser verificada no CI.",
    )
    require("subosito/flutter-action@v2" in workflow, "flutter-action@v2 obrigatório.")

    # Segredos só em builds confiáveis da main.
    signing_split = workflow.split(
        "Load persistent Project A.S.C.E.N.T signing key", 1
    )
    require(len(signing_split) == 2, "etapa de assinatura persistente ausente.")
    signing_header = signing_split[1].split("run: |", 1)[0]
    require(
        f"if: {TRUSTED}" in signing_header,
        "segredos de assinatura só podem ser carregados em builds confiáveis da main.",
    )
    for secret in (
        "NEON_BREACH_KEYSTORE_BASE64",
        "NEON_BREACH_KEYSTORE_PASSWORD",
        "NEON_BREACH_KEY_ALIAS",
        "NEON_BREACH_KEY_PASSWORD",
    ):
        require(secret in workflow, f"secret {secret} deve ser referenciado.")

    # Publicação separada e sem sobrescrever.
    _, separator, publish_job = workflow.partition("\n  publish-release:")
    require(separator, "publicação deve ser um job separado.")
    require(f"if: {TRUSTED}" in publish_job, "publicação restrita à main.")
    require("needs: build" in publish_job, "publicação depende do build.")
    require(
        "contents: write" in publish_job,
        "job de publicação precisa de contents: write próprio.",
    )
    require(
        "overwrite_files: false" in publish_job,
        "assets de release nunca devem ser sobrescritos silenciosamente.",
    )
    require(
        "softprops/action-gh-release@v2" in publish_job,
        "publicação via action-gh-release@v2.",
    )


if __name__ == "__main__":
    main()
