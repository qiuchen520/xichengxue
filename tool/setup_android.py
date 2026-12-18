#!/usr/bin/env python3
"""在无 Flutter 环境的仓库里生成 android/ 平台脚手架（云端编译用）。

仓库只提交 Dart 源码与脚本；GitHub Actions 先运行本脚本生成 android/ 工程，
再执行 `flutter pub get && flutter build apk`。
"""

from __future__ import annotations

import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCAFFOLD = ROOT / "ci_scaffold"
ANDROID = ROOT / "android"
PROJECT_NAME = "xichengxue"
ORG = "com.xichengxue"
APP_LABEL = "曦城学"
MIN_SDK = 24


def run(cmd: list[str]) -> None:
    print("+", " ".join(cmd))
    subprocess.check_call(cmd, cwd=ROOT)


def generate_scaffold() -> None:
    if SCAFFOLD.exists():
        shutil.rmtree(SCAFFOLD)
    run(
        [
            "flutter",
            "create",
            "--platforms=android",
            f"--project-name={PROJECT_NAME}",
            f"--org={ORG}",
            "--overwrite",
            str(SCAFFOLD),
        ]
    )


def copy_android() -> None:
    src = SCAFFOLD / "android"
    if not src.exists():
        sys.exit("flutter create 没有生成 android/ 目录，请检查 Flutter 版本")
    if ANDROID.exists():
        shutil.rmtree(ANDROID)
    shutil.copytree(src, ANDROID)
    print(f"copied {src} -> {ANDROID}")


def patch_manifest() -> None:
    manifest = ANDROID / "app/src/main/AndroidManifest.xml"
    if not manifest.exists():
        sys.exit(f"找不到 {manifest}")
    text = manifest.read_text(encoding="utf-8")

    if "android.permission.INTERNET" not in text:
        match = re.search(r"<manifest[^>]*>", text)
        if not match:
            sys.exit("AndroidManifest.xml 缺少 <manifest> 根标签")
        perm = (
            "\n    <!-- 联网调用用户配置的 AI 模型接口 -->\n"
            '    <uses-permission android:name="android.permission.INTERNET"/>'
        )
        text = text[: match.end()] + perm + text[match.end():]

    # 允许用户连接局域网 Ollama / vLLM 等自建 http 端点（Android 9+ 默认禁明文）。
    if "usesCleartextTraffic" not in text:
        text = re.sub(
            r"<application\b",
            '<application\n        android:usesCleartextTraffic="true"',
            text,
            count=1,
        )

    text = re.sub(r'android:label="[^"]*"', f'android:label="{APP_LABEL}"', text)
    manifest.write_text(text, encoding="utf-8")
    print("patched AndroidManifest.xml (INTERNET, cleartext, label)")


def patch_gradle() -> None:
    for path in [ANDROID / "app/build.gradle.kts", ANDROID / "app/build.gradle"]:
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        text = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", f"minSdk = {MIN_SDK}", text)
        text = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", f"minSdkVersion {MIN_SDK}", text)
        text = re.sub(r"minSdk\s*=\s*\d+", f"minSdk = {MIN_SDK}", text)
        text = re.sub(r"minSdkVersion\s+\d+", f"minSdkVersion {MIN_SDK}", text)
        path.write_text(text, encoding="utf-8")
        print(f"patched {path.name} (minSdk = {MIN_SDK})")

    properties = ANDROID / "gradle.properties"
    if properties.exists():
        text = properties.read_text(encoding="utf-8")
        if "android.useAndroidX" not in text:
            text += "\nandroid.useAndroidX=true\n"
        properties.write_text(text, encoding="utf-8")


def copy_icons() -> None:
    icons = ROOT / "android_icons"
    res = ANDROID / "app/src/main/res"
    if not icons.exists() or not res.exists():
        print("没有自定义图标，跳过")
        return
    for folder in icons.iterdir():
        target = res / folder.name
        if not target.exists():
            continue
        for png in folder.glob("*.png"):
            shutil.copy2(png, target / png.name)
    print("copied launcher icons")


def main() -> None:
    generate_scaffold()
    copy_android()
    patch_manifest()
    patch_gradle()
    copy_icons()
    print("android/ 脚手架就绪")


if __name__ == "__main__":
    main()
