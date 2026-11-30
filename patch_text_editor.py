#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""SwipeClean — Android 실제 AdMob 앱 ID와 하단 배너 광고 단위 연결.

기준: iOS 배너 광고 패치 적용 후.
실행: python3 swipe_clean_android_banner_patch.py --check
      python3 swipe_clean_android_banner_patch.py
      python3 swipe_clean_android_banner_patch.py --verify
iOS 설정과 후원/서명을 유지한다. 광고 요청이나 Flutter 빌드는 자동 수행하지 않는다.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile

# 생성 시 검토한 원본/변경본. 알려지지 않은 소스 변경은 덮어쓰지 않는다.
FILES = {'android/app/build.gradle.kts': {'before': ['6cbccf1d200ad8a585c36db6bfee5a05d06ff27b7e12eb10ee07a673f845278b'],
                                  'source': 'import java.util.Properties\n'
                                            '\n'
                                            'plugins {\n'
                                            '    id("com.android.application")\n'
                                            '    id("kotlin-android")\n'
                                            '    // The Flutter Gradle Plugin must be applied after the '
                                            'Android and Kotlin Gradle plugins.\n'
                                            '    id("dev.flutter.flutter-gradle-plugin")\n'
                                            '}\n'
                                            '\n'
                                            'val releaseKeyFile = rootProject.file("key.properties")\n'
                                            'val releaseKey = Properties().apply {\n'
                                            '    if (releaseKeyFile.isFile) releaseKeyFile.inputStream().use '
                                            '{ load(it) }\n'
                                            '}\n'
                                            'val hasReleaseKey = listOf("storeFile", "storePassword", '
                                            '"keyAlias", "keyPassword").all {\n'
                                            '    !releaseKey.getProperty(it).isNullOrBlank()\n'
                                            '}\n'
                                            '\n'
                                            '// 실제 출시 앱 ID는 기본값으로 제공하며 별도 Gradle 속성으로 변경할 수 있다.\n'
                                            'val defaultReleaseAdmobAppId = '
                                            '"ca-app-pub-9712392194582442~4123627464"\n'
                                            'val releaseAdmobAppId = '
                                            'providers.gradleProperty("ADMOB_APP_ID").orNull\n'
                                            '    ?.trim()?.takeIf { it.isNotEmpty() } ?: '
                                            'defaultReleaseAdmobAppId\n'
                                            '\n'
                                            'android {\n'
                                            '    namespace = "com.example.swipe_clean"\n'
                                            '    compileSdk = flutter.compileSdkVersion\n'
                                            '    ndkVersion = flutter.ndkVersion\n'
                                            '\n'
                                            '    compileOptions {\n'
                                            '        sourceCompatibility = JavaVersion.VERSION_17\n'
                                            '        targetCompatibility = JavaVersion.VERSION_17\n'
                                            '    }\n'
                                            '\n'
                                            '    kotlinOptions {\n'
                                            '        jvmTarget = JavaVersion.VERSION_17.toString()\n'
                                            '    }\n'
                                            '\n'
                                            '    defaultConfig {\n'
                                            '        // TODO: Specify your own unique Application ID '
                                            '(https://developer.android.com/studio/build/application-id.html).\n'
                                            '        // Debug/Profile은 Google 테스트 앱 ID를 사용한다.\n'
                                            '        manifestPlaceholders["admobAppId"] = '
                                            '"ca-app-pub-3940256099942544~3347511713"\n'
                                            '        applicationId = "com.example.swipe_clean"\n'
                                            '        // You can update the following values to match your '
                                            'application needs.\n'
                                            '        // For more information, see: '
                                            'https://flutter.dev/to/review-gradle-config.\n'
                                            '        minSdk = maxOf(23, flutter.minSdkVersion)\n'
                                            '        targetSdk = flutter.targetSdkVersion\n'
                                            '        versionCode = flutter.versionCode\n'
                                            '        versionName = flutter.versionName\n'
                                            '    }\n'
                                            '\n'
                                            '    signingConfigs {\n'
                                            '        if (hasReleaseKey) {\n'
                                            '            create("release") {\n'
                                            '                storeFile = '
                                            'rootProject.file(releaseKey.getProperty("storeFile"))\n'
                                            '                storePassword = '
                                            'releaseKey.getProperty("storePassword")\n'
                                            '                keyAlias = releaseKey.getProperty("keyAlias")\n'
                                            '                keyPassword = '
                                            'releaseKey.getProperty("keyPassword")\n'
                                            '            }\n'
                                            '        }\n'
                                            '    }\n'
                                            '\n'
                                            '    buildTypes {\n'
                                            '        release {\n'
                                            '            manifestPlaceholders["admobAppId"] = '
                                            'releaseAdmobAppId\n'
                                            '            // 실제 출시 서명이 없으면 unsigned로 남긴다. 디버그 키로 출시하지 않는다.\n'
                                            '            if (hasReleaseKey) signingConfig = '
                                            'signingConfigs.getByName("release")\n'
                                            '        }\n'
                                            '    }\n'
                                            '}\n'
                                            '\n'
                                            'flutter {\n'
                                            '    source = "../.."\n'
                                            '}\n'},
 'docs/RELEASE_CHECKLIST.md': {'before': ['6427bc119091657254321ec3df1d1220da5a549ec575fa513e6e6a87dc98e93b'],
                               'source': '# 출시 전 확인 (Phase 4)\n'
                                         '\n'
                                         '## 스토어 설정\n'
                                         '- [ ] Android applicationId 및 iOS bundle identifier를 실제 등록 ID로 '
                                         '확정한다.\n'
                                         '- [ ] App Store Connect / Play Console에 3개 일회성 비소모성 후원 상품을 등록한다.\n'
                                         '- [ ] AdMob에 각 플랫폼 앱과 배너 광고 단위를 등록한다.\n'
                                         '- [ ] config/store.example.json을 config/store.local.json으로 복사해 실제 '
                                         '값 지정.\n'
                                         '- [x] Android 실제 앱 ID와 배너 ID를 Gradle Release 및 Dart 기본값에 연결.\n'
                                         '- [ ] 별도 Android 앱 ID가 필요한 경우에만 ORG_GRADLE_PROJECT_ADMOB_APP_ID로 '
                                         '덮어쓰고, 출시 실기기에서 광고 등록 및 게재 상태를 확인한다.\n'
                                         '- [x] iOS 실제 앱 ID와 배너 ID를 Release.xcconfig 및 Dart 기본값에 연결.\n'
                                         '- [ ] 별도 iOS 앱 ID가 필요한 경우에만 AdMob.xcconfig로 덮어쓰고, Release 실기기에서 등록 '
                                         '상태와 광고 요청 성공을 확인한다. 테스트는 테스트 광고/테스트 기기로 진행한다.\n'
                                         '- [ ] Android key.properties.example을 key.properties로 복사해 실제 업로드 '
                                         '키로 서명 설정.\n'
                                         '- [ ] iOS Xcode에서 Team, Signing, capability 및 배포 서명을 설정한다.\n'
                                         '- [ ] python3 tool/check_release.py 실행 후 실제 계정의 상품/광고 등록 상태를 다시 '
                                         '확인한다.\n'
                                         '\n'
                                         '## 안전성 및 실기기 QA\n'
                                         '- [ ] 샘플 사진만 있는 별도 기기에서 전체/제한/거부/권한 철회 및 재허용을 시험한다.\n'
                                         '- [ ] 사용자 확인 취소, OS 확인 취소, 일부만 성공, 편집된 후보, OS 휴지통 복원을 시험한다.\n'
                                         '- [ ] 2만 장 이상의 메타데이터 동기화 시간, 메모리, FPS, 발열·배터리를 측정한다.\n'
                                         '- [ ] iCloud 전용 사진과 Live Photo/RAW/편집 사진, 다양한 Android 스크린샷 이름 및 '
                                         '100MB 이상 동영상을 시험한다.\n'
                                         '- [ ] 분석 단계별 중단, 백그라운드 복귀, 증분 분석, 정확 중복 임시 파일 정리를 시험한다.\n'
                                         '- [ ] 광고 테스트 기기에서 UMP 지역별 동의, 선택 변경, 네트워크 실패 후 재시도 및 화면별 표시를 '
                                         '확인한다.\n'
                                         '- [ ] 스토어 테스트 환경에서 결제 성공/실패/취소/대기/복원 및 승인 완료를 시험한다.\n'
                                         '- [ ] 개인정보 처리방침, 이용약관, 운영자 정보와 고객지원 연락처를 실제 운영 내용에 맞게 확정하고 공개 URL을 '
                                         '등록한다.\n'
                                         '- [ ] 광고/결제 SDK 개인정보 처리, 스토어 데이터 공개 양식 및 최신 심사 정책을 확인한다.\n'
                                         '\n'
                                         '## 초기 정책 문안 (공개 전 검토 및 채우기 필요)\n'
                                         '- 운영자: [실제 사업자/개발자 이름]\n'
                                         '- 고객지원: [실제 이메일/URL]\n'
                                         '- 시행일: [실제 출시일]\n'
                                         '- 개인정보: 사진·영상 및 분석 결과는 기본적으로 기기에 저장하고 사진 원본은 개발자 서버로 전송하지 않는다.\n'
                                         '- 사용자에 의한 원본 보기: iCloud에만 있는 항목은 명시적으로 불러오기를 선택할 수 있다.\n'
                                         '- 광고: Google 광고 SDK를 사용하며, 실제 데이터 처리 범위와 개인정보 선택 방법은 배포 설정 및 공급자 '
                                         '문서에 맞춰 명시한다.\n'
                                         '- 후원: 기능 잠금 해제와 관계없는 비소모성 선택 상품이며 거래 처리와 환불 절차는 실제 스토어 안내를 따른다.\n'
                                         '- 삭제: 분석은 참고 정보이며 사용자가 선택한 후보에 대해 OS 삭제 요청을 한다. 휴지통 정책에 따라 즉시 용량이 '
                                         '확보되지 않을 수 있다.\n'
                                         '- 로컬 기록: 앱에서 기록 초기화가 가능하며 앱 삭제 시 로컬 DB가 제거될 수 있다.\n'},
 'lib/app/core/services/ads/reward_service.dart': {'before': ['b7905c113c1d69fc08b914348733a5f93ba6e8330e3ea492c65bf7a9ab191b72'],
                                                   'source': "import 'dart:async';\n"
                                                             "import 'package:flutter/material.dart';\n"
                                                             "import 'package:flutter/foundation.dart';\n"
                                                             "import 'package:get/get.dart';\n"
                                                             'import '
                                                             "'package:google_mobile_ads/google_mobile_ads.dart';\n"
                                                             '\n'
                                                             '/// UMP 동의 결과가 확정된 뒤만 배너를 요청한다.\n'
                                                             'class BannerAdService extends GetxService {\n'
                                                             '  static const defaultAndroidId = '
                                                             "'ca-app-pub-9712392194582442/9240222770';\n"
                                                             '  static const androidId = '
                                                             'String.fromEnvironment(\n'
                                                             "    'ADMOB_BANNER_ANDROID',\n"
                                                             '    defaultValue: defaultAndroidId,\n'
                                                             '  );\n'
                                                             '  static const defaultIosId = '
                                                             "'ca-app-pub-9712392194582442/4004740796';\n"
                                                             '  static const iosId = '
                                                             'String.fromEnvironment(\n'
                                                             "    'ADMOB_BANNER_IOS',\n"
                                                             '    defaultValue: defaultIosId,\n'
                                                             '  );\n'
                                                             '\n'
                                                             '  /// 개발/프로파일 빌드는 항상 Google 테스트 광고만 사용한다.\n'
                                                             '  /// iOS/Android 출시 빌드는 별도 Dart define이 없어도 '
                                                             '등록된 실제 배너를 사용한다.\n'
                                                             '  static String bannerUnitIdFor(\n'
                                                             '    TargetPlatform platform, {\n'
                                                             '    required bool releaseMode,\n'
                                                             '    String iosUnit = iosId,\n'
                                                             '    String androidUnit = androidId,\n'
                                                             '  }) {\n'
                                                             '    switch (platform) {\n'
                                                             '      case TargetPlatform.iOS:\n'
                                                             '        if (!releaseMode) {\n'
                                                             '          return '
                                                             "'ca-app-pub-3940256099942544/2934735716';\n"
                                                             '        }\n'
                                                             '        return iosUnit.trim().isEmpty ? '
                                                             'defaultIosId : iosUnit.trim();\n'
                                                             '      case TargetPlatform.android:\n'
                                                             '        if (!releaseMode) {\n'
                                                             '          return '
                                                             "'ca-app-pub-3940256099942544/6300978111';\n"
                                                             '        }\n'
                                                             '        return androidUnit.trim().isEmpty ? '
                                                             'defaultAndroidId : androidUnit.trim();\n'
                                                             '      default:\n'
                                                             "        return '';\n"
                                                             '    }\n'
                                                             '  }\n'
                                                             '  final revision = 0.obs;\n'
                                                             '  final privacyRequired = false.obs;\n'
                                                             '  bool canShow = false;\n'
                                                             '  Future<bool>? _consentTask;\n'
                                                             '  Future<InitializationStatus>? '
                                                             '_initialization;\n'
                                                             '\n'
                                                             '  Future<bool> consent() => _consentTask ??= '
                                                             '_requestConsent();\n'
                                                             '\n'
                                                             '  Future<void> _refreshConsent() async {\n'
                                                             '    final info = ConsentInformation.instance;\n'
                                                             '    canShow = await info.canRequestAds();\n'
                                                             '    privacyRequired.value = await '
                                                             'info.getPrivacyOptionsRequirementStatus() ==\n'
                                                             '        '
                                                             'PrivacyOptionsRequirementStatus.required;\n'
                                                             '    if (canShow) {\n'
                                                             '      await (_initialization ??= '
                                                             'MobileAds.instance.initialize());\n'
                                                             '    }\n'
                                                             '    revision.value++;\n'
                                                             '  }\n'
                                                             '\n'
                                                             '  Future<bool> _requestConsent() async {\n'
                                                             '    try {\n'
                                                             '      final ready = Completer<void>();\n'
                                                             '      '
                                                             'ConsentInformation.instance.requestConsentInfoUpdate(\n'
                                                             '        ConsentRequestParameters(),\n'
                                                             '        () { if (!ready.isCompleted) '
                                                             'ready.complete(); },\n'
                                                             '        (_) { if (!ready.isCompleted) '
                                                             'ready.complete(); },\n'
                                                             '      );\n'
                                                             '      await ready.future.timeout(const '
                                                             'Duration(seconds: 30));\n'
                                                             '      final form = Completer<void>();\n'
                                                             '      '
                                                             'ConsentForm.loadAndShowConsentFormIfRequired((_) '
                                                             '{\n'
                                                             '        if (!form.isCompleted) '
                                                             'form.complete();\n'
                                                             '      });\n'
                                                             '      await form.future.timeout(const '
                                                             'Duration(minutes: 5));\n'
                                                             '      await _refreshConsent();\n'
                                                             '      return canShow;\n'
                                                             '    } catch (_) {\n'
                                                             '      canShow = false;\n'
                                                             '      revision.value++;\n'
                                                             '      return false;\n'
                                                             '    }\n'
                                                             '  }\n'
                                                             '\n'
                                                             '  Future<bool> privacyOptions() async {\n'
                                                             '    await consent();\n'
                                                             '    if (!privacyRequired.value) return false;\n'
                                                             '    canShow = false;\n'
                                                             '    revision.value++;\n'
                                                             '    var success = false;\n'
                                                             '    try {\n'
                                                             '      final done = Completer<bool>();\n'
                                                             '      '
                                                             'ConsentForm.showPrivacyOptionsForm((error) {\n'
                                                             '        if (!done.isCompleted) '
                                                             'done.complete(error == null);\n'
                                                             '      });\n'
                                                             '      success = await '
                                                             'done.future.timeout(const Duration(minutes: '
                                                             '5));\n'
                                                             '    } catch (_) {\n'
                                                             '      success = false;\n'
                                                             '    } finally {\n'
                                                             '      try {\n'
                                                             '        await _refreshConsent();\n'
                                                             '      } catch (_) {\n'
                                                             '        canShow = false;\n'
                                                             '        revision.value++;\n'
                                                             '      }\n'
                                                             '    }\n'
                                                             '    return success;\n'
                                                             '  }\n'
                                                             '}\n'
                                                             '\n'
                                                             '/// Navigator 외부에 한 슬롯을 유지한다. 화면마다 다시 광고를 만들지 '
                                                             '않는다.\n'
                                                             'class BannerAdSlot extends StatefulWidget {\n'
                                                             '  const BannerAdSlot({super.key});\n'
                                                             '  @override\n'
                                                             '  State<BannerAdSlot> createState() => '
                                                             '_BannerAdSlotState();\n'
                                                             '}\n'
                                                             '\n'
                                                             'class _BannerAdSlotState extends '
                                                             'State<BannerAdSlot> {\n'
                                                             '  BannerAd? _ad;\n'
                                                             '  bool _loaded = false;\n'
                                                             '  Worker? _worker;\n'
                                                             '  Timer? _retry;\n'
                                                             '  int _generation = 0;\n'
                                                             '  String get _unitId => '
                                                             'BannerAdService.bannerUnitIdFor(\n'
                                                             '    defaultTargetPlatform,\n'
                                                             '    releaseMode: kReleaseMode,\n'
                                                             '  );\n'
                                                             '\n'
                                                             '  @override\n'
                                                             '  void initState() {\n'
                                                             '    super.initState();\n'
                                                             '    '
                                                             'WidgetsBinding.instance.addPostFrameCallback((_) '
                                                             '{\n'
                                                             '      if (!mounted || _unitId.isEmpty ||\n'
                                                             '          ![TargetPlatform.iOS, '
                                                             'TargetPlatform.android].contains(defaultTargetPlatform) '
                                                             '||\n'
                                                             '          '
                                                             '!Get.isRegistered<BannerAdService>()) {\n'
                                                             '        return;\n'
                                                             '      }\n'
                                                             '      final service = '
                                                             'Get.find<BannerAdService>();\n'
                                                             '      _worker = ever(service.revision, (_) => '
                                                             '_reload());\n'
                                                             '      if (service.canShow) _reload();\n'
                                                             '      unawaited(service.consent());\n'
                                                             '    });\n'
                                                             '  }\n'
                                                             '\n'
                                                             '  void _reload() {\n'
                                                             '    if (!mounted) return;\n'
                                                             '    _generation++;\n'
                                                             '    _retry?.cancel();\n'
                                                             '    final old = _ad;\n'
                                                             '    setState(() {\n'
                                                             '      _ad = null;\n'
                                                             '      _loaded = false;\n'
                                                             '    });\n'
                                                             '    // AdWidget 제거 뒤 기존 배너를 해제한다.\n'
                                                             '    if (old != null) {\n'
                                                             '      '
                                                             'WidgetsBinding.instance.addPostFrameCallback((_) '
                                                             '=> old.dispose());\n'
                                                             '    }\n'
                                                             '    if (Get.find<BannerAdService>().canShow) '
                                                             '{\n'
                                                             '      unawaited(_load(_generation));\n'
                                                             '    }\n'
                                                             '  }\n'
                                                             '\n'
                                                             '  Future<void> _load(int generation) async {\n'
                                                             '    if (!mounted || generation != _generation '
                                                             '|| _ad != null ||\n'
                                                             '        !Get.find<BannerAdService>().canShow) '
                                                             '{\n'
                                                             '      return;\n'
                                                             '    }\n'
                                                             '    try {\n'
                                                             '      final ad = BannerAd(\n'
                                                             '        adUnitId: _unitId,\n'
                                                             '        size: AdSize.banner,\n'
                                                             '        request: const '
                                                             'AdRequest(nonPersonalizedAds: true),\n'
                                                             '        listener: BannerAdListener(\n'
                                                             '          onAdLoaded: (ad) {\n'
                                                             '            if (mounted && generation == '
                                                             '_generation && identical(_ad, ad)) {\n'
                                                             '              setState(() => _loaded = true);\n'
                                                             '            }\n'
                                                             '          },\n'
                                                             '          onAdFailedToLoad: (ad, _) {\n'
                                                             '            if (identical(_ad, ad)) {\n'
                                                             '              _ad = null;\n'
                                                             '              ad.dispose();\n'
                                                             '              _scheduleRetry(generation);\n'
                                                             '            }\n'
                                                             '          },\n'
                                                             '        ),\n'
                                                             '      );\n'
                                                             '      _ad = ad;\n'
                                                             '      await ad.load();\n'
                                                             '    } catch (_) {\n'
                                                             '      if (generation != _generation || '
                                                             '!mounted) return;\n'
                                                             '      _ad?.dispose();\n'
                                                             '      _ad = null;\n'
                                                             '      _scheduleRetry(generation);\n'
                                                             '    }\n'
                                                             '  }\n'
                                                             '\n'
                                                             '  void _scheduleRetry(int generation) {\n'
                                                             '    _retry?.cancel();\n'
                                                             '    if (!mounted || generation != _generation) '
                                                             'return;\n'
                                                             '    _retry = Timer(const Duration(seconds: '
                                                             '45), () => _load(generation));\n'
                                                             '  }\n'
                                                             '\n'
                                                             '  @override\n'
                                                             '  Widget build(BuildContext context) {\n'
                                                             '    final ad = _ad;\n'
                                                             '    if (!_loaded || ad == null || '
                                                             'MediaQuery.sizeOf(context).width < '
                                                             'ad.size.width) {\n'
                                                             '      return const SizedBox.shrink();\n'
                                                             '    }\n'
                                                             '    return ColoredBox(\n'
                                                             '      color: '
                                                             'Theme.of(context).colorScheme.surface,\n'
                                                             '      child: SafeArea(\n'
                                                             '        top: false,\n'
                                                             '        child: SizedBox(\n'
                                                             '          height: ad.size.height.toDouble(),\n'
                                                             '          width: ad.size.width.toDouble(),\n'
                                                             '          child: AdWidget(ad: ad),\n'
                                                             '        ),\n'
                                                             '      ),\n'
                                                             '    );\n'
                                                             '  }\n'
                                                             '\n'
                                                             '  @override\n'
                                                             '  void dispose() {\n'
                                                             '    _worker?.dispose();\n'
                                                             '    _retry?.cancel();\n'
                                                             '    _ad?.dispose();\n'
                                                             '    super.dispose();\n'
                                                             '  }\n'
                                                             '}\n'},
 'test/banner_ad_unit_test.dart': {'before': ['610944f89fbff0fe2b5302385f85db55b7f2a2ca504b0ed10d5304d43111c8e1'],
                                   'source': "import 'package:flutter/foundation.dart';\n"
                                             "import 'package:flutter_test/flutter_test.dart';\n"
                                             'import '
                                             "'package:swipe_clean/app/core/services/ads/reward_service.dart';\n"
                                             '\n'
                                             'void main() {\n'
                                             "  test('iOS 출시 빌드는 실제 광고 ID를 사용하고 Debug/Profile은 테스트 ID를 "
                                             "사용한다', () {\n"
                                             '    expect(\n'
                                             '      BannerAdService.bannerUnitIdFor(TargetPlatform.iOS, '
                                             "releaseMode: true, iosUnit: ''),\n"
                                             "      'ca-app-pub-9712392194582442/4004740796',\n"
                                             '    );\n'
                                             '    expect(\n'
                                             '      BannerAdService.bannerUnitIdFor(\n'
                                             '        TargetPlatform.iOS, releaseMode: false,\n'
                                             "        iosUnit: 'ca-app-pub-9712392194582442/4004740796',\n"
                                             '      ),\n'
                                             "      'ca-app-pub-3940256099942544/2934735716',\n"
                                             '    );\n'
                                             '    expect(\n'
                                             '      BannerAdService.bannerUnitIdFor(\n'
                                             '        TargetPlatform.iOS, releaseMode: true, iosUnit: '
                                             "'override-ios-id',\n"
                                             '      ),\n'
                                             "      'override-ios-id',\n"
                                             '    );\n'
                                             '  });\n'
                                             '\n'
                                             "  test('Android 출시 기본값, 테스트 광고 및 데스크톱 요청 방지', () {\n"
                                             '    expect(\n'
                                             '      BannerAdService.bannerUnitIdFor(\n'
                                             '        TargetPlatform.android, releaseMode: false, '
                                             "androidUnit: 'override-android-id',\n"
                                             '      ),\n'
                                             "      'ca-app-pub-3940256099942544/6300978111',\n"
                                             '    );\n'
                                             '    expect(\n'
                                             '      BannerAdService.bannerUnitIdFor(\n'
                                             '        TargetPlatform.android, releaseMode: true, '
                                             "androidUnit: 'override-android-id',\n"
                                             '      ),\n'
                                             "      'override-android-id',\n"
                                             '    );\n'
                                             '    expect(\n'
                                             '      BannerAdService.bannerUnitIdFor(\n'
                                             '        TargetPlatform.android, releaseMode: true, '
                                             "androidUnit: '',\n"
                                             '      ),\n'
                                             "      'ca-app-pub-9712392194582442/9240222770',\n"
                                             '    );\n'
                                             '    expect(\n'
                                             '      BannerAdService.bannerUnitIdFor(\n'
                                             '        TargetPlatform.android, releaseMode: true,\n'
                                             "        androidUnit: '  ',\n"
                                             '      ),\n'
                                             "      'ca-app-pub-9712392194582442/9240222770',\n"
                                             '    );\n'
                                             '    expect(\n'
                                             '      BannerAdService.bannerUnitIdFor(TargetPlatform.macOS, '
                                             'releaseMode: true),\n'
                                             "      '',\n"
                                             '    );\n'
                                             '  });\n'
                                             '}\n'}}

DOCS = {'README.md': '### Android 실제 배너 광고 연결 (2026-11-30)\n'
              '\n'
              '- Android Release의 AdMob 앱 ID는 `android/app/build.gradle.kts`의 기본값으로 설정하고, 기존 Manifest의 '
              '`admobAppId`를 활용한다. Debug/Profile은 Google 테스트 앱/배너 ID를 사용한다.\n'
              '- Android 배너 광고 단위 ID는 `BannerAdService`와 출시 설정 예시에 연결한다. Release는 별도 Dart define이나 Gradle 속성 '
              '없이 등록된 기본값을 사용한다. 다른 광고 설정이 필요한 경우에만 `ADMOB_BANNER_ANDROID`, '
              '`ORG_GRADLE_PROJECT_ADMOB_APP_ID`로 덮어쓴다.\n'
              '- 기존 iOS 실제 광고와 개발용 테스트 광고, 하단 배너 슬롯, UMP 동의 및 사용자 개인정보 선택, 앱 서명 설정을 유지한다. 선택적 로컬 설정 파일의 '
              'Android 광고 항목만 갱신한다.\n'
              '- 실제 광고 요청은 등록·게재 상태, 네트워크, 동의 여부에 따라 달라진다. 개발 및 테스트는 테스트 광고 또는 AdMob 테스트 기기를 이용한다.\n'
              '- Python 패치와 구성 정적 검사, 재적용 및 로컬 설정 보존을 검증했다. Flutter/Dart SDK와 Android 빌드 환경이 없어 dart format, '
              'flutter analyze/test, APK/AAB 빌드 및 실기기 광고 노출 검증은 미실행이다.',
 'CHANGELOG.md': '### Android 배너 광고 출시 설정\n'
                 '\n'
                 '- Android 실제 AdMob 앱/배너 광고 ID 기본값을 Release 빌드에 연결했다. Debug/Profile 테스트 광고, iOS 설정, UMP, 기존 '
                 '하단 슬롯과 서명 동작은 유지한다.\n'
                 '- 출시 설정 예시 및 선택적 로컬 설정의 Android 광고 값만 갱신한다. 기존 광고 단위 선택 테스트에 Android 기본값을 추가했다.\n'
                 '- Python 패치 및 구성 정적 검증은 완료했다. Flutter/Android SDK 부재로 Flutter 분석/테스트, APK/AAB 빌드 및 실기기 광고 '
                 '요청 검증은 미실행이다.'}


def fingerprint(source):
    """Dart 포맷터의 공백/후행 쉼표 변경만 허용한다."""
    pattern = r"(?:'''[\s\S]*?'''|\"\"\"[\s\S]*?\"\"\"|'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"|[A-Za-z_$]\w*|\d+|[^\s])"
    tokens = re.findall(pattern, source)
    tokens = [t for i, t in enumerate(tokens) if not (
        t == ',' and i + 1 < len(tokens) and tokens[i + 1] in (')', ']', '}')
    )]
    return hashlib.sha256(json.dumps(tokens, ensure_ascii=False).encode()).hexdigest()


def atomic_write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix='.android_banner_', dir=path.parent)
    try:
        with os.fdopen(fd, 'wb') as f:
            f.write(data)
        os.chmod(name, (path.stat().st_mode & 0o777) if path.exists() else 0o644)
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)




ANDROID_APP_ID = 'ca-app-pub-9712392194582442~4123627464'
ANDROID_BANNER_ID = 'ca-app-pub-9712392194582442/9240222770'


def configured_files(root, changes, conflicts):
    """Android 항목만 변경하고 iOS/후원/기타 설정을 보존한다."""
    for rel in ('config/store.example.json', 'config/store.local.json',
                'android/gradle.properties'):
        path = root / rel
        if path.is_symlink() or root not in path.resolve().parents:
            conflicts.append(f'{rel}: 안전한 프로젝트 경로가 아님')
            continue
        if not path.exists():
            if rel != 'config/store.local.json':
                conflicts.append(f'{rel}: 설정 파일 없음')
            continue
        if not path.is_file():
            conflicts.append(f'{rel}: 설정 파일이 아님')
            continue
        try:
            old = path.read_bytes()
            source = old.decode('utf-8')
            if rel.endswith('.json'):
                values = json.loads(source)
                if not isinstance(values, dict):
                    raise ValueError('JSON 객체가 아님')
                if (values.get('ADMOB_APP_ID_ANDROID') == ANDROID_APP_ID and
                        values.get('ADMOB_BANNER_ANDROID') == ANDROID_BANNER_ID):
                    continue
                values['ADMOB_APP_ID_ANDROID'] = ANDROID_APP_ID
                values['ADMOB_BANNER_ANDROID'] = ANDROID_BANNER_ID
                new_source = json.dumps(values, ensure_ascii=False, indent=2) + '\n'
            else:
                # 이미 선언된 프로젝트 Gradle ID만 갱신한다. 기본값은 build.gradle.kts에 있다.
                pattern = r'(?m)^([ \t]*ADMOB_APP_ID[ \t]*(?:=|:)[ \t]*)([^\r\n]*)'
                new_source = re.sub(pattern, lambda m: m.group(1) + ANDROID_APP_ID, source)
            new = new_source.encode('utf-8')
            if old != new:
                changes.append((path, old, new))
        except (OSError, ValueError) as exc:
            conflicts.append(f'{rel}: 설정 파일 형식 또는 접근 오류 ({type(exc).__name__})')


def preflight(root):
    changes = []
    conflicts = []
    for rel, entry in FILES.items():
        path = root / rel
        if path.is_symlink() or root not in path.resolve().parents:
            conflicts.append(f'{rel}: 심볼릭 링크 또는 프로젝트 외부 경로')
            continue
        old = path.read_bytes() if path.exists() else None
        try:
            actual = fingerprint(old.decode('utf-8')) if old is not None else None
        except UnicodeError:
            conflicts.append(f'{rel}: UTF-8 소스가 아님')
            continue
        source = entry['source']
        if actual == fingerprint(source):
            continue
        if actual not in entry['before']:
            conflicts.append(f'{rel}: 예상 버전과 다름 (사용자 코드 보호)')
            continue
        changes.append((path, old, source.encode('utf-8')))
    for rel, section in DOCS.items():
        path = root / rel
        if path.is_symlink() or root not in path.resolve().parents or not path.is_file():
            conflicts.append(f'{rel}: 문서 경로를 확인할 수 없음')
            continue
        old = path.read_bytes()
        source = old.decode('utf-8')
        if section.strip() in source:
            continue
        marker = section.strip().splitlines()[0]
        if marker in source:
            conflicts.append(f'{rel}: Android 배너 광고 문서가 이미 존재하지만 내용이 다름')
            continue
        changes.append((path, old, (source.rstrip() + '\n\n' + section.strip() + '\n').encode('utf-8')))
    configured_files(root, changes, conflicts)
    return changes, conflicts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--project', type=Path, default=Path.cwd(), help='Flutter 프로젝트 루트')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--check', action='store_true', help='변경 없이 적용 가능한지 확인')
    mode.add_argument('--verify', action='store_true', help='변경 없이 적용 완료 상태 확인')
    args = parser.parse_args()
    root = args.project.expanduser().resolve()
    if not (root / 'pubspec.yaml').is_file() or not re.search(
        r'(?m)^name:\s*swipe_clean\s*$', (root / 'pubspec.yaml').read_text(encoding='utf-8')
    ):
        print('오류: SwipeClean Flutter 프로젝트 루트에서 실행하세요.', file=sys.stderr)
        return 1
    changes, conflicts = preflight(root)
    if conflicts:
        print('충돌 발견. 어떤 파일도 수정하지 않았습니다.', file=sys.stderr)
        print('\n'.join(conflicts), file=sys.stderr)
        return 1
    if not changes:
        print('Android 배너 광고 적용 완료 상태입니다. 변경할 파일이 없습니다.')
        return 0
    if args.verify:
        print(f'Android 배너 광고 미적용 파일 {len(changes)}개.', file=sys.stderr)
        return 1
    print(f'Android 배너 광고 변경 예정 파일: {len(changes)}개')
    for path, old, _ in changes:
        print(f'  {"추가" if old is None else "수정"}: {path.relative_to(root)}')
    if args.check:
        print('사전 검사 통과. 파일은 수정하지 않았습니다.')
        return 0

    # 쓰기 전 변경 대상 기존 파일을 별도 폴더에 백업하고 모두 재확인한다.
    backup = Path(tempfile.mkdtemp(prefix='swipe_clean_android_banner_backup_', dir=root.parent))
    for path, old, _ in changes:
        if old is not None:
            dest = backup / path.relative_to(root)
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, dest)
        current = path.read_bytes() if path.exists() else None
        if current != old:
            print(f'충돌: 실행 중 파일이 바뀌었습니다: {path}\n백업: {backup}', file=sys.stderr)
            return 1
    applied = []
    try:
        for path, old, new in changes:
            atomic_write(path, new)
            applied.append((path, old))
        remaining, conflicts = preflight(root)
        if remaining or conflicts:
            raise RuntimeError('적용 후 검증 실패')
    except Exception as exc:
        for path, old in reversed(applied):
            if old is None:
                path.unlink(missing_ok=True)
            else:
                atomic_write(path, old)
        print(f'변경 롤백: {exc}\n백업: {backup}', file=sys.stderr)
        return 1
    print(f'Android 배너 광고 적용 완료. 기존 파일 백업: {backup}')
    print('다음: dart format lib test && flutter analyze && flutter test')
    return 0


if __name__ == '__main__':
    sys.exit(main())
