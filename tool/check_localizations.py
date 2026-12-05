#!/usr/bin/env python3
"""SDK 없이 번역 키와 네이티브 현지화 자원 누락을 점검한다."""
from pathlib import Path
import json
import plistlib
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
LANGS = ("en", "ko", "ja", "zh-Hans", "es")


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def dart_keys(body):
    keys = re.findall(r"""(?m)^\s*['"]([A-Za-z_]\w*)['"]\s*:\s*['"]""", body)
    check(len(keys) == len(set(keys)), "중복 번역 키")
    return set(keys)


main = read("lib/app/core/translations/app_translations.dart")
extra = read("lib/app/core/translations/extra_translations.dart")
maps = {
    lang: dart_keys(body)
    for lang, body in re.findall(r"(?ms)^    '(en|ko|ja)': \{(.*?)^    \},", main)
}
for lang, name in (("zh-Hans", "zhCnTranslations"), ("es", "esTranslations")):
    match = re.search(rf"(?ms)const Map<String, String> {name} = \{{(.*?)^\}};", extra)
    check(match is not None, f"{lang}: 번역 맵 없음")
    maps[lang] = dart_keys(match.group(1))
check(set(maps) == set(LANGS), "앱 언어 누락")
expected = maps["en"]
check(bool(expected), "영어 번역 키 없음")
for lang, keys in maps.items():
    check(keys == expected, f"{lang}: 누락={expected - keys}, 추가={keys - expected}")
for path in (ROOT / "lib").rglob("*.dart"):
    used = set(re.findall(r"""['"]([A-Za-z_]\w*)['"]\.tr\b""", path.read_text(encoding="utf-8")))
    check(used <= expected, f"{path}: 누락된 번역 키 {used - expected}")


def android_strings(directory):
    root = ET.parse(ROOT / f"android/app/src/main/res/{directory}/system_strings.xml").getroot()
    result = {node.attrib["name"]: node.text for node in root}
    check(len(result) == len(root), f"{directory}: 중복 리소스")
    return result


default = android_strings("values")
for directory in ("values-ko", "values-ja", "values-b+zh+Hans", "values-es"):
    values = android_strings(directory)
    check(values.keys() == default.keys(), f"{directory}: Android 문자열 키 불일치")
    for key, value in values.items():
        check(bool(value), f"{directory}: 빈 문자열 {key}")
        format_args = lambda text: sorted(re.findall(r"%\d+\$[ds]", text))
        check(format_args(value) == format_args(default[key]), f"{directory}: 서식 인수 불일치 {key}")


def apple_strings(path):
    contents = read(path)
    pairs = re.findall(r'("(?:\\.|[^"\\])*")\s*=\s*("(?:\\.|[^"\\])*")\s*;', contents)
    values = {json.loads(k): json.loads(v) for k, v in pairs}
    check(len(pairs) == len(values) and values, f"{path}: 빈/중복 문자열")
    return values


project = read("ios/Runner.xcodeproj/project.pbxproj")
for target in ("Runner", "CleanupWidget", "ReviewAction"):
    info = plistlib.loads((ROOT / f"ios/{target}/Info.plist").read_bytes())
    check(set(info["CFBundleLocalizations"]) == set(LANGS), f"{target}: CFBundleLocalizations 불일치")

resource_groups = (
    ("Runner", "InfoPlist.strings"),
    ("Runner", "AppShortcuts.strings"),
    ("Shared", "Localizable.strings"),
    ("CleanupWidget", "InfoPlist.strings"),
    ("ReviewAction", "InfoPlist.strings"),
)
for folder, filename in resource_groups:
    base = apple_strings(f"ios/{folder}/en.lproj/{filename}")
    for lang in LANGS:
        relative_path = f"{folder}/{lang}.lproj/{filename}"
        values = apple_strings(f"ios/{relative_path}")
        check(values.keys() == base.keys(), f"{relative_path}: iOS 키 불일치")
        check(re.search(r'\bpath\s*=\s*"?'+re.escape(relative_path)+r'"?\s*;', project) is not None, f"{relative_path}: Xcode 참조 누락")
        for key, value in values.items():
            check(bool(value.strip()), f"{relative_path}: 빈 문자열 {key}")
            if filename == "AppShortcuts.strings":
                check(value.count("${applicationName}") == key.count("${applicationName}") == 1,
                      f"{relative_path}: 앱 이름 변수 누락")

# PBX 리소스 객체 참조 및 실제 Target 리소스 연결을 확인한다.
definitions = re.findall(r"(?m)^\t\t([A-F0-9]{24}) (?:/\*.*?\*/ )?= \{", project)
check(len(definitions) == len(set(definitions)), "Xcode 중복 객체 ID")
all_ids = set(definitions)
for identifier in re.findall(r"\bF10C[A-F0-9]{20}\b", project):
    check(identifier in all_ids, f"Xcode 리소스 객체 누락: {identifier}")

phases = {
    "Runner": "97C146EC1CF9000F007C117D",
    "CleanupWidget": "D404EECCA81A331A2EE06BF3",
    "ReviewAction": "4222247CA953EBD4C69889C5",
}
for target, identifier in phases.items():
    match = re.search(rf"(?ms)^\t\t{identifier} /\*[^\n]*?\*/ = \{{.*?files = \((.*?)\);", project)
    check(match is not None, f"{target}: Resources 단계 누락")
    resources = match.group(1)
    # Xcode가 주석/경로 따옴표를 정규화해도 실제 PBX 객체 연결로 검증한다.
    required_groups = {
        "Runner": ("F10C00000000000000000001", "F10C00000000000000000008", "F10C00000000000000000011"),
        "CleanupWidget": ("F10C0000000000000000001F", "F10C00000000000000000008"),
        "ReviewAction": ("F10C00000000000000000018", "F10C00000000000000000008"),
    }
    build_ids = re.findall(r'\b[A-F0-9]{24}\b', resources)
    references = set()
    for build_id in build_ids:
        entry = re.search(rf'(?m)^\s*{build_id}\s*(?:/\*.*?\*/\s*)?=\s*\{{isa = PBXBuildFile; fileRef = ([A-F0-9]{{24}})', project)
        if entry:
            references.add(entry.group(1))
    check(set(required_groups[target]) <= references, f"{target}: 실제 현지화 그룹 연결 누락")

native_keys = apple_strings("ios/Shared/en.lproj/Localizable.strings").keys()
for path in ("ios/Runner/SystemFeatures.swift", "ios/CleanupWidget/CleanupWidget.swift", "ios/ReviewAction/ReviewActionController.swift"):
    used = set(re.findall(r'SwipeSystem\.localized\("([^"]+)"\)', read(path)))
    check(used <= native_keys, f"{path}: 누락된 iOS 키 {used - native_keys}")

print(f"OK: {len(LANGS)} locales × {len(expected)} Flutter keys, Android/iOS resources and Xcode target references")
