#!/usr/bin/env python3
"""실제 출시 전 로컬 설정을 점검한다. 비밀번호/광고 ID의 값은 출력하지 않는다."""
import argparse
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--config', type=Path, default=ROOT / 'config/store.local.json')
args = parser.parse_args()
issues = []
try:
    config = json.loads(args.config.read_text(encoding='utf-8'))
    if not isinstance(config, dict):
        raise ValueError('config is not an object')
except (OSError, ValueError):
    raise SystemExit('설정 파일을 읽을 수 없습니다: config/store.local.json')

if str(config.get('ADMOB_TEST_MODE', 'false')).strip().lower() == 'true':
    issues.append('ADMOB_TEST_MODE: 출시 빌드에서는 테스트 모드를 비활성화해야 함')

for platform in ('ANDROID', 'IOS'):
    for kind, delimiter in (('APP_ID', '~'), ('BANNER', '/'), ('INTERSTITIAL', '/')):
        key = f'ADMOB_{kind}_{platform}'
        value = str(config.get(key, ''))
        if not re.fullmatch(r'ca-app-pub-\d{16}' + re.escape(delimiter) + r'\d{10}', value) or '3940256099942544' in value:
            issues.append(f'{key}: 실제 광고 ID 필요')

donations = [str(config.get(f'DONATION_{level}_ID', '')) for level in ('SMALL', 'MEDIUM', 'LARGE')]
if any(not value or 'com.example' in value for value in donations) or len(set(donations)) != 3:
    issues.append('후원 상품 ID 3개: 실제 고유 상품 ID 필요')
android = ROOT / 'android/app/build.gradle.kts'
ios = ROOT / 'ios/Runner.xcodeproj/project.pbxproj'
if 'applicationId = "com.example.' in android.read_text():
    issues.append('Android applicationId: 출시용 ID로 변경 필요')
if ('PRODUCT_BUNDLE_IDENTIFIER = com.example.' in ios.read_text() or
        'SWIPECLEAN_BUNDLE_ID = com.example.' in ios.read_text()):
    issues.append('iOS bundle identifier: 출시용 ID로 변경 필요')
if not (ROOT / 'android/key.properties').is_file():
    issues.append('Android key.properties: 서명 설정 필요')
# Release.xcconfig 기본 설정과 선택적 로컬 덮어쓰기를 같은 순서로 확인한다.
def xcconfig_app_id(path):
    if not path.is_file():
        return None
    assignments = re.findall(r'(?m)^[ \t]*ADMOB_APP_ID[ \t]*=[ \t]*([^\r\n]*)',
                             path.read_text(encoding='utf-8'))
    return assignments[-1].split('//', 1)[0].strip() if assignments else None

ios_id = xcconfig_app_id(ROOT / 'ios/Flutter/Release.xcconfig')
override = xcconfig_app_id(ROOT / 'ios/Flutter/AdMob.xcconfig')
if override is not None:
    ios_id = override
if not ios_id or ios_id != config.get('ADMOB_APP_ID_IOS'):
    issues.append('iOS Release.xcconfig/AdMob.xcconfig: 실제 iOS 앱 ID를 설정 파일과 일치시켜야 함')
if issues:
    print('\n'.join(f'[미완료] {item}' for item in issues))
    raise SystemExit(1)
print('로컬 출시 설정 사전 검사 통과. 실제 스토어 등록·서명·정책·실기기 시험은 별도 확인 필요.')
