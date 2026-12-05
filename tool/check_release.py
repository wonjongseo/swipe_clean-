#!/usr/bin/env python3
"""출시 설정 검사. source-only는 계정/서명 없이 소스의 일관성만 검사한다."""
import argparse
import json
import plistlib
import re
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--config', type=Path)
parser.add_argument('--source-only', action='store_true')
args = parser.parse_args()
issues = []
path = args.config or ROOT / ('config/store.example.json' if args.source_only else 'config/store.local.json')
try:
    config = json.loads(path.read_text(encoding='utf-8'))
    if not isinstance(config, dict):
        raise ValueError()
except (OSError, ValueError):
    raise SystemExit('설정 JSON을 읽을 수 없습니다.')

def read(path):
    return (ROOT / path).read_text(encoding='utf-8')

def require(condition, message):
    if not condition:
        issues.append(message)

def assignment(text, key):
    match = re.search(r'(?m)^\s*' + re.escape(key) + r'\s*=\s*"?([A-Za-z0-9_.~/-]+)"?\s*;?\s*$', text)
    return match.group(1) if match else None

require(str(config.get('ADMOB_TEST_MODE', 'false')).lower() != 'true', '출시 광고 테스트 모드 해제 필요')
for platform in ('ANDROID', 'IOS'):
    for kind, delimiter in (('APP_ID', '~'), ('BANNER', '/'), ('INTERSTITIAL', '/')):
        key = f'ADMOB_{kind}_{platform}'
        value = str(config.get(key, ''))
        require(bool(re.fullmatch(r'ca-app-pub-\d{16}' + re.escape(delimiter) + r'\d{10}', value)) and '3940256099942544' not in value, key + ': 실제 광고 ID 필요')

gradle = read('android/app/build.gradle.kts')
project = read('ios/Runner.xcodeproj/project.pbxproj')
android_id = assignment(gradle, 'applicationId')
ios_id = assignment(project, 'SWIPECLEAN_BUNDLE_ID')
for name, actual, key in [('Android', android_id, 'ANDROID_APPLICATION_ID'), ('iOS', ios_id, 'IOS_BUNDLE_ID')]:
    require(bool(actual) and not actual.startswith('com.example.') and actual == config.get(key), name + ': 식별자 불일치')
require('compileSdk = maxOf(36, flutter.compileSdkVersion)' in gradle and 'targetSdk = maxOf(36, flutter.targetSdkVersion)' in gradle, 'Android API 36 하한 확인')
require(('defaultReleaseAdmobAppId = "' + str(config.get('ADMOB_APP_ID_ANDROID')) + '"') in gradle, 'Android 기본 광고 앱 ID 불일치')
namespace = assignment(gradle, 'namespace')
ns = '{http://schemas.android.com/apk/res/android}'
shortcuts = ET.parse(ROOT / 'android/app/src/main/res/xml/cleanup_shortcuts.xml')
for intent in shortcuts.findall('.//intent'):
    require(intent.get(ns + 'targetPackage') == android_id and intent.get(ns + 'targetClass') == str(namespace) + '.MainActivity', 'Android shortcut 식별자 불일치')
manifest = ET.parse(ROOT / 'android/app/src/main/AndroidManifest.xml')
permissions = {node.get(ns + 'name') for node in manifest.findall('uses-permission')}
require('android.permission.MANAGE_EXTERNAL_STORAGE' not in permissions, '전체 파일 접근 권한 금지')
require('android.permission.READ_MEDIA_IMAGES' in permissions and 'android.permission.READ_MEDIA_VIDEO' in permissions, '핵심 사진 관리 권한 확인')
for target in ('Runner', 'CleanupWidget', 'ReviewAction'):
    info = plistlib.loads((ROOT / f'ios/{target}/Info.plist').read_bytes())
    require(info.get('CFBundleIdentifier') == '$(PRODUCT_BUNDLE_IDENTIFIER)', target + ': Info.plist 식별자 불일치')
configuration_count = 5  # Debug, Profile, Release, Release-AdTest, Release-Screenshots
require(project.count('SWIPECLEAN_BUNDLE_ID = ' + str(ios_id) + ';') == configuration_count, 'iOS 공통 식별자 구성 불일치')
for target in ('CleanupWidget', 'ReviewAction'):
    require(project.count('PRODUCT_BUNDLE_IDENTIFIER = "$(SWIPECLEAN_BUNDLE_ID).' + target + '";') == configuration_count, target + ': 확장 ID 불일치')
privacy = plistlib.loads((ROOT / 'ios/Runner/PrivacyInfo.xcprivacy').read_bytes())
reasons = {row['NSPrivacyAccessedAPIType']: set(row['NSPrivacyAccessedAPITypeReasons']) for row in privacy['NSPrivacyAccessedAPITypes']}
require('85F4.1' in reasons.get('NSPrivacyAccessedAPICategoryDiskSpace', set()) and 'C617.1' in reasons.get('NSPrivacyAccessedAPICategoryFileTimestamp', set()), '앱 자체 required-reason API 선언 누락')
require(project.count('PrivacyInfo.xcprivacy in Resources') == 2, 'Privacy manifest Xcode 리소스 연결 누락')
group = str(config.get('IOS_APP_GROUP', ''))
require(bool(group) and project.count('SWIPECLEAN_APP_GROUP = ' + group + ';') == configuration_count, 'App Group 설정 불일치')
require(project.count('CODE_SIGN_ENTITLEMENTS = Shared/AppGroup.entitlements;') == 3 * configuration_count, 'iOS 3개 Target의 구성 entitlement 연결 누락')
entitlements = plistlib.loads((ROOT / 'ios/Shared/AppGroup.entitlements').read_bytes())
require(entitlements.get('com.apple.security.application-groups') == ['$(SWIPECLEAN_APP_GROUP)'], '공통 App Group entitlement 불일치')

release = read('ios/Flutter/Release.xcconfig')
app_id = assignment(release, 'ADMOB_APP_ID')
override = ROOT / 'ios/Flutter/AdMob.xcconfig'
if not args.source_only and override.is_file():
    app_id = assignment(override.read_text(encoding='utf-8'), 'ADMOB_APP_ID') or app_id
require(app_id == config.get('ADMOB_APP_ID_IOS'), 'iOS 광고 앱 ID 불일치')
for path, kind in [('reward_service.dart', 'BANNER'), ('deletion_interstitial_service.dart', 'INTERSTITIAL')]:
    content = read('lib/app/core/services/ads/' + path)
    for platform in ('ANDROID', 'IOS'):
        require(str(config.get(f'ADMOB_{kind}_{platform}')) in content, f'{platform} {kind}: 기본 광고 ID 불일치')
donations = [str(config.get(f'DONATION_{level}_ID', '')) for level in ('SMALL', 'MEDIUM', 'LARGE')]
purchase = read('lib/app/core/services/purchase/donation_service.dart')
require(len(set(donations)) == 3 and all(value and value in purchase for value in donations), '후원 상품 기본 ID 불일치')
publisher = str(config.get('ADMOB_APP_ID_IOS', '')).split('~')[0].removeprefix('ca-app-')
require(f'google.com, {publisher}, DIRECT, f08c47fec0942fa0' in read('app-ads.txt'), 'app-ads.txt 게시자 불일치')
if not args.source_only:
    key = ROOT / 'android/key.properties'
    require(key.is_file(), 'Android key.properties: 서명 설정 필요')
    if key.is_file():
        values = dict(line.split('=', 1) for line in key.read_text().splitlines() if '=' in line and not line.lstrip().startswith('#'))
        require(all(values.get(k, '').strip() for k in ('storeFile', 'storePassword', 'keyAlias', 'keyPassword')), 'Android 서명 필수 항목 누락')
        store = values.get('storeFile', '').strip()
        require(bool(store) and (ROOT / 'android' / store).is_file(), 'Android keystore 파일 누락')
    group = str(config.get('IOS_APP_GROUP', ''))
    require(bool(group) and project.count('SWIPECLEAN_APP_GROUP = ' + group + ';') + project.count('SWIPECLEAN_APP_GROUP = "' + group + '";') == configuration_count, 'iOS App Group 실제 설정 및 서명 확인 필요')
if issues:
    print('\n'.join(f'[미완료] {item}' for item in issues))
    raise SystemExit(1)
print('소스 사전 검사 통과' if args.source_only else '로컬 출시 설정 검사 통과. 계정·실제 서명·배포 결과는 별도 확인 필요.')
