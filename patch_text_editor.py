#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""SwipeClean — 반복 가능한 소모성 개발자 후원.

기준: GitHub main c2e8a28 (삭제 완료 전면 광고 추가 및 30분 노출 제한).
실행: python3 swipe_clean_donation_patch.py --check
      python3 swipe_clean_donation_patch.py
      python3 swipe_clean_donation_patch.py --verify
기존 광고 ID, 광고 테스트 설정, 사진 정리/삭제 및 사용자 수정은 보존한다.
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

# 새 파일 및 검토한 변경 구간. 다른 코드는 보존한다.
FILES = {'lib/app/core/services/purchase/donation_service.dart': {'before': ['022f5542691614ba1a5be4dfee79453b5373e2953d363b26fdc67867cc4b2d17'],
                                                          'source': "import 'dart:async';\n"
                                                                    '\n'
                                                                    'import '
                                                                    "'package:flutter/foundation.dart';\n"
                                                                    "import 'package:flutter/widgets.dart';\n"
                                                                    "import 'package:get/get.dart';\n"
                                                                    'import '
                                                                    "'package:in_app_purchase/in_app_purchase.dart';\n"
                                                                    'import '
                                                                    "'package:in_app_purchase_android/billing_client_wrappers.dart';\n"
                                                                    'import '
                                                                    "'package:in_app_purchase_android/in_app_purchase_android.dart';\n"
                                                                    '\n'
                                                                    '/// 결제 SDK와 상태 처리를 분리해 실제 청구 없이 회귀 테스트할 '
                                                                    '수 있게 한다.\n'
                                                                    'abstract interface class DonationStore '
                                                                    '{\n'
                                                                    '  Stream<List<PurchaseDetails>> get '
                                                                    'purchaseStream;\n'
                                                                    '  Future<bool> isAvailable();\n'
                                                                    '  Future<ProductDetailsResponse> '
                                                                    'queryProducts(Set<String> ids);\n'
                                                                    '  Future<bool> buy(ProductDetails '
                                                                    'product);\n'
                                                                    '  Future<void> finish(PurchaseDetails '
                                                                    'purchase);\n'
                                                                    '\n'
                                                                    '  /// Android의 미소비 거래 목록. iOS는 구매 스트림의 '
                                                                    '미완료 거래를 사용한다.\n'
                                                                    '  Future<List<PurchaseDetails>?> '
                                                                    'unfinishedPurchases();\n'
                                                                    '}\n'
                                                                    '\n'
                                                                    'class _PlatformDonationStore implements '
                                                                    'DonationStore {\n'
                                                                    '  final InAppPurchase _store = '
                                                                    'InAppPurchase.instance;\n'
                                                                    '\n'
                                                                    '  bool get _isAndroid => '
                                                                    'defaultTargetPlatform == '
                                                                    'TargetPlatform.android;\n'
                                                                    '\n'
                                                                    '  InAppPurchaseAndroidPlatformAddition '
                                                                    'get _android =>\n'
                                                                    '      '
                                                                    '_store.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();\n'
                                                                    '\n'
                                                                    '  @override\n'
                                                                    '  Stream<List<PurchaseDetails>> get '
                                                                    'purchaseStream => '
                                                                    '_store.purchaseStream;\n'
                                                                    '\n'
                                                                    '  @override\n'
                                                                    '  Future<bool> isAvailable() => '
                                                                    '_store.isAvailable();\n'
                                                                    '\n'
                                                                    '  @override\n'
                                                                    '  Future<ProductDetailsResponse> '
                                                                    'queryProducts(Set<String> ids) =>\n'
                                                                    '      _store.queryProductDetails(ids);\n'
                                                                    '\n'
                                                                    '  @override\n'
                                                                    '  Future<bool> buy(ProductDetails '
                                                                    'product) => _store.buyConsumable(\n'
                                                                    '    purchaseParam: '
                                                                    'PurchaseParam(productDetails: '
                                                                    'product),\n'
                                                                    '    // Android는 지연 승인/앱 재실행에도 미소비 거래를 '
                                                                    '직접 처리한다.\n'
                                                                    '    autoConsume: !_isAndroid,\n'
                                                                    '  );\n'
                                                                    '\n'
                                                                    '  @override\n'
                                                                    '  Future<List<PurchaseDetails>?> '
                                                                    'unfinishedPurchases() async {\n'
                                                                    '    if (!_isAndroid) return null;\n'
                                                                    '    final response = await '
                                                                    '_android.queryPastPurchases();\n'
                                                                    '    if (response.error != null) {\n'
                                                                    "      throw StateError('미완료 결제 조회 "
                                                                    "실패');\n"
                                                                    '    }\n'
                                                                    '    return response.pastPurchases;\n'
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  @override\n'
                                                                    '  Future<void> finish(PurchaseDetails '
                                                                    'purchase) async {\n'
                                                                    '    if (_isAndroid) {\n'
                                                                    '      if (purchase.status == '
                                                                    'PurchaseStatus.purchased ||\n'
                                                                    '          purchase.status == '
                                                                    'PurchaseStatus.restored) {\n'
                                                                    '        // Play의 소비 성공 자체가 승인 처리다. 소비 후 '
                                                                    '별도 승인하지 않는다.\n'
                                                                    '        final result = await '
                                                                    '_android.consumePurchase(purchase);\n'
                                                                    '        if (result.responseCode != '
                                                                    'BillingResponse.ok) {\n'
                                                                    "          throw StateError('후원 소비 처리 "
                                                                    "실패');\n"
                                                                    '        }\n'
                                                                    '      }\n'
                                                                    '      return;\n'
                                                                    '    }\n'
                                                                    '    if '
                                                                    '(purchase.pendingCompletePurchase) {\n'
                                                                    '      await '
                                                                    '_store.completePurchase(purchase);\n'
                                                                    '    }\n'
                                                                    '  }\n'
                                                                    '}\n'
                                                                    '\n'
                                                                    '/// 구독, 영구 권한, 광고 제거가 없는 반복 가능한 스토어 '
                                                                    '후원.\n'
                                                                    'class DonationService extends '
                                                                    'GetxService with WidgetsBindingObserver '
                                                                    '{\n'
                                                                    '  DonationService({DonationStore? '
                                                                    'store, List<String>? productIds})\n'
                                                                    '    : _store = store ?? '
                                                                    '_PlatformDonationStore(),\n'
                                                                    '      _ids = '
                                                                    'List.unmodifiable(productIds ?? '
                                                                    'configuredProductIds);\n'
                                                                    '\n'
                                                                    '  static const configuredProductIds = '
                                                                    '<String>[\n'
                                                                    '    String.fromEnvironment(\n'
                                                                    "      'DONATION_SMALL_ID',\n"
                                                                    '      defaultValue: '
                                                                    "'swipeclean.support.small',\n"
                                                                    '    ),\n'
                                                                    '    String.fromEnvironment(\n'
                                                                    "      'DONATION_MEDIUM_ID',\n"
                                                                    '      defaultValue: '
                                                                    "'swipeclean.support.medium',\n"
                                                                    '    ),\n'
                                                                    '    String.fromEnvironment(\n'
                                                                    "      'DONATION_LARGE_ID',\n"
                                                                    '      defaultValue: '
                                                                    "'swipeclean.support.large',\n"
                                                                    '    ),\n'
                                                                    '  ];\n'
                                                                    '\n'
                                                                    '  final DonationStore _store;\n'
                                                                    '  final List<String> _ids;\n'
                                                                    '  final products = '
                                                                    '<ProductDetails>[].obs;\n'
                                                                    '  final pendingIds = <String>{}.obs;\n'
                                                                    '  final busy = false.obs;\n'
                                                                    '  final loading = false.obs;\n'
                                                                    '  final recovering = false.obs;\n'
                                                                    '  final recoveryFailed = false.obs;\n'
                                                                    "  final message = ''.obs;\n"
                                                                    '\n'
                                                                    '  '
                                                                    'StreamSubscription<List<PurchaseDetails>>? '
                                                                    '_subscription;\n'
                                                                    '  Future<void> _processing = '
                                                                    'Future<void>.value();\n'
                                                                    '  final _unfinished = <String, '
                                                                    'PurchaseDetails>{};\n'
                                                                    '  final _completed = <String>{};\n'
                                                                    '  String? _activeId;\n'
                                                                    '  bool _launching = false;\n'
                                                                    '  bool _closed = false;\n'
                                                                    '\n'
                                                                    '  Set<String> get _configured => '
                                                                    '_ids.where((id) => '
                                                                    'id.isNotEmpty).toSet();\n'
                                                                    '\n'
                                                                    '  bool get hasConfiguredProducts => '
                                                                    '_configured.isNotEmpty;\n'
                                                                    '\n'
                                                                    '  int tierFor(String id) => '
                                                                    '_ids.indexOf(id);\n'
                                                                    '\n'
                                                                    '  bool canDonate(ProductDetails '
                                                                    'product) =>\n'
                                                                    '      !busy.value &&\n'
                                                                    '      !loading.value &&\n'
                                                                    '      !recovering.value &&\n'
                                                                    '      !recoveryFailed.value &&\n'
                                                                    '      _configured.contains(product.id) '
                                                                    '&&\n'
                                                                    '      !pendingIds.contains(product.id) '
                                                                    '&&\n'
                                                                    '      products.any((item) => '
                                                                    'identical(item, product));\n'
                                                                    '\n'
                                                                    '  @override\n'
                                                                    '  void onInit() {\n'
                                                                    '    super.onInit();\n'
                                                                    '    '
                                                                    'WidgetsBinding.instance.addObserver(this);\n'
                                                                    '    _subscription = '
                                                                    '_store.purchaseStream.listen(\n'
                                                                    '      (purchases) => '
                                                                    'unawaited(_enqueue(() => '
                                                                    '_handlePurchases(purchases))),\n'
                                                                    '      onError: (Object error) {\n'
                                                                    '        // 결과가 불확실하면 성공으로 표시하지 않고 다음 '
                                                                    '조회에서 재확인한다.\n'
                                                                    '        final id = _activeId;\n'
                                                                    '        if (id != null) {\n'
                                                                    '          pendingIds.add(id);\n'
                                                                    '          _settle(id);\n'
                                                                    '        }\n'
                                                                    '        message.value = '
                                                                    "'donationError';\n"
                                                                    '      },\n'
                                                                    '    );\n'
                                                                    '    unawaited(loadProducts());\n'
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  @override\n'
                                                                    '  void '
                                                                    'didChangeAppLifecycleState(AppLifecycleState '
                                                                    'state) {\n'
                                                                    '    if (state == '
                                                                    'AppLifecycleState.resumed &&\n'
                                                                    '        !loading.value &&\n'
                                                                    '        hasConfiguredProducts) {\n'
                                                                    '      unawaited(recoverPending());\n'
                                                                    '    }\n'
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  Future<void> _enqueue(Future<void> '
                                                                    'Function() task) {\n'
                                                                    '    _processing = _processing.then((_) '
                                                                    'async {\n'
                                                                    '      if (_closed) return;\n'
                                                                    '      try {\n'
                                                                    '        await task();\n'
                                                                    '      } catch (_) {\n'
                                                                    '        if (!_closed) message.value = '
                                                                    "'donationError';\n"
                                                                    '      }\n'
                                                                    '    });\n'
                                                                    '    return _processing;\n'
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  Future<void> loadProducts() async {\n'
                                                                    '    if (_closed || loading.value || '
                                                                    'busy.value || recovering.value) '
                                                                    'return;\n'
                                                                    '    loading.value = true;\n'
                                                                    "    message.value = '';\n"
                                                                    '    products.clear();\n'
                                                                    '    try {\n'
                                                                    '      if (!hasConfiguredProducts) {\n'
                                                                    '        message.value = '
                                                                    "'donationNotConfigured';\n"
                                                                    '        return;\n'
                                                                    '      }\n'
                                                                    '      if (!await _store.isAvailable()) '
                                                                    '{\n'
                                                                    '        message.value = '
                                                                    "'donationStoreUnavailable';\n"
                                                                    '        return;\n'
                                                                    '      }\n'
                                                                    '      // 이전 실행에서 결제가 끝나기 전에 종료한 경우 결제하기 '
                                                                    '전에 재확인한다.\n'
                                                                    '      await recoverPending();\n'
                                                                    '      if (recoveryFailed.value || '
                                                                    '_closed) return;\n'
                                                                    '      final response = await '
                                                                    '_store.queryProducts(_configured);\n'
                                                                    '      if (_closed) return;\n'
                                                                    '      if (response.error != null) {\n'
                                                                    '        message.value = '
                                                                    "'donationError';\n"
                                                                    '        return;\n'
                                                                    '      }\n'
                                                                    '      // 상품 ID별 한 개의 일반 구매 옵션만 등록하는 것이 '
                                                                    '전제다.\n'
                                                                    '      final unique = <String, '
                                                                    'ProductDetails>{};\n'
                                                                    '      for (final product in '
                                                                    'response.productDetails) {\n'
                                                                    '        if '
                                                                    '(_configured.contains(product.id)) {\n'
                                                                    '          '
                                                                    'unique.putIfAbsent(product.id, () => '
                                                                    'product);\n'
                                                                    '        }\n'
                                                                    '      }\n'
                                                                    '      '
                                                                    'products.assignAll(unique.values);\n'
                                                                    '      if (products.isEmpty) {\n'
                                                                    '        message.value = '
                                                                    "'donationProductsNotFound';\n"
                                                                    '      } else if (message.value != '
                                                                    "'donationThankYou' &&\n"
                                                                    '          message.value != '
                                                                    "'donationFinishPending' &&\n"
                                                                    '          message.value != '
                                                                    "'donationCanceled' &&\n"
                                                                    '          message.value != '
                                                                    "'donationError') {\n"
                                                                    '        message.value = '
                                                                    "pendingIds.isEmpty ? '' : "
                                                                    "'donationPending';\n"
                                                                    '      }\n'
                                                                    '    } catch (_) {\n'
                                                                    '      if (!_closed) message.value = '
                                                                    "'donationStoreUnavailable';\n"
                                                                    '    } finally {\n'
                                                                    '      if (!_closed) loading.value = '
                                                                    'false;\n'
                                                                    '    }\n'
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  Future<void> donate(ProductDetails '
                                                                    'product) async {\n'
                                                                    '    if (_closed || !canDonate(product)) '
                                                                    'return;\n'
                                                                    '    _activeId = product.id;\n'
                                                                    '    _launching = true;\n'
                                                                    '    busy.value = true;\n'
                                                                    "    message.value = 'donationPending';\n"
                                                                    '    try {\n'
                                                                    '      // true는 스토어 결제 화면이 시작되었다는 의미일 뿐 '
                                                                    '결제 성공이 아니다.\n'
                                                                    '      final started = await '
                                                                    '_store.buy(product);\n'
                                                                    '      if (!started && _activeId == '
                                                                    'product.id) {\n'
                                                                    '        _settle(product.id);\n'
                                                                    '        message.value = '
                                                                    "'donationError';\n"
                                                                    '      }\n'
                                                                    '    } catch (_) {\n'
                                                                    '      if (_activeId == product.id) {\n'
                                                                    '        _settle(product.id);\n'
                                                                    '        message.value = '
                                                                    "'donationError';\n"
                                                                    '      }\n'
                                                                    '    } finally {\n'
                                                                    '      _launching = false;\n'
                                                                    '      if (!_closed) busy.value = '
                                                                    '_activeId != null;\n'
                                                                    '    }\n'
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  void _settle(String id) {\n'
                                                                    '    if (_activeId == id) _activeId = '
                                                                    'null;\n'
                                                                    '    if (!_closed) busy.value = '
                                                                    '_launching || _activeId != null;\n'
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  String '
                                                                    '_transactionKey(PurchaseDetails '
                                                                    'purchase) {\n'
                                                                    '    // Android 구매 토큰이나 iOS 거래 ID로 같은 '
                                                                    '거래의 중복 스트림을 무시한다.\n'
                                                                    '    final identifier = '
                                                                    'purchase.purchaseID;\n'
                                                                    '    final token = '
                                                                    'purchase.verificationData.serverVerificationData;\n'
                                                                    '    final key = defaultTargetPlatform '
                                                                    '== TargetPlatform.android\n'
                                                                    '        ? (token.isNotEmpty ? token : '
                                                                    'identifier)\n'
                                                                    '        : identifier;\n'
                                                                    '    return key == null || key.isEmpty\n'
                                                                    "        ? ''\n"
                                                                    '        : '
                                                                    "'${purchase.productID}:$key';\n"
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  String _retryKey(PurchaseDetails '
                                                                    'purchase) {\n'
                                                                    '    final key = '
                                                                    '_transactionKey(purchase);\n'
                                                                    '    return key.isEmpty ? '
                                                                    'purchase.productID : key;\n'
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  /// 구매 복원이 아니라 아직 승인/소비하지 못한 거래만 '
                                                                    '재처리한다.\n'
                                                                    '  Future<void> recoverPending() async '
                                                                    '{\n'
                                                                    '    if (_closed || busy.value || '
                                                                    'recovering.value || '
                                                                    '!hasConfiguredProducts) {\n'
                                                                    '      return;\n'
                                                                    '    }\n'
                                                                    '    recovering.value = true;\n'
                                                                    '    try {\n'
                                                                    '      await _enqueue(() async {\n'
                                                                    '        List<PurchaseDetails>? '
                                                                    'snapshot;\n'
                                                                    '        try {\n'
                                                                    '          snapshot = await '
                                                                    '_store.unfinishedPurchases().timeout(\n'
                                                                    '            const Duration(seconds: '
                                                                    '30),\n'
                                                                    '          );\n'
                                                                    '          recoveryFailed.value = '
                                                                    'false;\n'
                                                                    '        } catch (_) {\n'
                                                                    '          recoveryFailed.value = true;\n'
                                                                    '          message.value = '
                                                                    "'donationRecoveryError';\n"
                                                                    '          return;\n'
                                                                    '        }\n'
                                                                    '        if (snapshot != null) {\n'
                                                                    '          // Android 조회에 없는 미완료 거래는 이미 '
                                                                    '소비되었거나 취소된 것이다.\n'
                                                                    '          final active = snapshot\n'
                                                                    '              .where((purchase) => '
                                                                    '_configured.contains(purchase.productID))\n'
                                                                    '              .map((purchase) => '
                                                                    'purchase.productID)\n'
                                                                    '              .toSet();\n'
                                                                    '          pendingIds.removeWhere((id) '
                                                                    '=> !active.contains(id));\n'
                                                                    '          _unfinished.removeWhere(\n'
                                                                    '            (_, purchase) => '
                                                                    '!active.contains(purchase.productID),\n'
                                                                    '          );\n'
                                                                    '          await '
                                                                    '_handlePurchases(snapshot);\n'
                                                                    '        } else {\n'
                                                                    '          await '
                                                                    '_handlePurchases(_unfinished.values.toList());\n'
                                                                    '        }\n'
                                                                    '        if (pendingIds.isEmpty &&\n'
                                                                    '            (message.value == '
                                                                    "'donationPending' ||\n"
                                                                    '                message.value == '
                                                                    "'donationFinishPending' ||\n"
                                                                    '                message.value == '
                                                                    "'donationRecoveryError')) {\n"
                                                                    "          message.value = '';\n"
                                                                    '        }\n'
                                                                    '      });\n'
                                                                    '    } finally {\n'
                                                                    '      if (!_closed) recovering.value = '
                                                                    'false;\n'
                                                                    '    }\n'
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  Future<void> '
                                                                    '_handlePurchases(List<PurchaseDetails> '
                                                                    'purchases) async {\n'
                                                                    '    for (final purchase in purchases) '
                                                                    '{\n'
                                                                    '      if (_closed) return;\n'
                                                                    '      final id = purchase.productID;\n'
                                                                    '      // Play는 취소/실패 시 상품 ID가 없는 이벤트를 '
                                                                    '보낼 수 있다.\n'
                                                                    '      if (id.isEmpty &&\n'
                                                                    '          _activeId != null &&\n'
                                                                    '          (purchase.status == '
                                                                    'PurchaseStatus.canceled ||\n'
                                                                    '              purchase.status == '
                                                                    'PurchaseStatus.error)) {\n'
                                                                    '        _settle(_activeId!);\n'
                                                                    '        message.value = purchase.status '
                                                                    '== PurchaseStatus.canceled\n'
                                                                    "            ? 'donationCanceled'\n"
                                                                    "            : 'donationError';\n"
                                                                    '        continue;\n'
                                                                    '      }\n'
                                                                    '      if (!_configured.contains(id)) '
                                                                    'continue;\n'
                                                                    '      final key = '
                                                                    '_transactionKey(purchase);\n'
                                                                    '      if (key.isNotEmpty && '
                                                                    '_completed.contains(key)) continue;\n'
                                                                    '\n'
                                                                    '      if (purchase.status == '
                                                                    'PurchaseStatus.pending) {\n'
                                                                    '        pendingIds.add(id);\n'
                                                                    '        _settle(id);\n'
                                                                    '        message.value = '
                                                                    "'donationPending';\n"
                                                                    '        continue;\n'
                                                                    '      }\n'
                                                                    '\n'
                                                                    '      final retryKey = '
                                                                    '_retryKey(purchase);\n'
                                                                    '      pendingIds.add(id);\n'
                                                                    '      _settle(id);\n'
                                                                    '      try {\n'
                                                                    '        if (purchase.status == '
                                                                    'PurchaseStatus.purchased && '
                                                                    'key.isEmpty) {\n'
                                                                    "          throw StateError('거래 식별자 "
                                                                    "누락');\n"
                                                                    '        }\n'
                                                                    '        // 기능 지급이 없는 팁이므로 SDK에서 받은 거래 '
                                                                    '상태를 처리한다.\n'
                                                                    '        // 별도 서버 영수증/환불 검증이나 정산액 계산은 '
                                                                    '수행하지 않는다.\n'
                                                                    '        await '
                                                                    '_store.finish(purchase).timeout(const '
                                                                    'Duration(seconds: 30));\n'
                                                                    '        _unfinished.remove(retryKey);\n'
                                                                    '        pendingIds.remove(id);\n'
                                                                    '        switch (purchase.status) {\n'
                                                                    '          case '
                                                                    'PurchaseStatus.purchased:\n'
                                                                    '            if (key.isNotEmpty) '
                                                                    '_completed.add(key);\n'
                                                                    '            message.value = '
                                                                    "'donationThankYou';\n"
                                                                    '          case '
                                                                    'PurchaseStatus.restored:\n'
                                                                    '            if (key.isNotEmpty) '
                                                                    '_completed.add(key);\n'
                                                                    '            // 복원 이벤트를 신규 후원 성공으로 표시하지 '
                                                                    '않는다.\n'
                                                                    "            message.value = '';\n"
                                                                    '          case '
                                                                    'PurchaseStatus.canceled:\n'
                                                                    '            message.value = '
                                                                    "'donationCanceled';\n"
                                                                    '          case PurchaseStatus.error:\n'
                                                                    '            message.value = '
                                                                    "'donationError';\n"
                                                                    '          case PurchaseStatus.pending:\n'
                                                                    '            break;\n'
                                                                    '        }\n'
                                                                    '      } catch (_) {\n'
                                                                    '        // 승인/소비 실패 중에는 같은 상품의 추가 결제를 '
                                                                    '잠근다.\n'
                                                                    '        _unfinished[retryKey] = '
                                                                    'purchase;\n'
                                                                    '        message.value = '
                                                                    "'donationFinishPending';\n"
                                                                    '      }\n'
                                                                    '    }\n'
                                                                    '  }\n'
                                                                    '\n'
                                                                    '  @override\n'
                                                                    '  void onClose() {\n'
                                                                    '    if (_closed) return;\n'
                                                                    '    _closed = true;\n'
                                                                    '    '
                                                                    'WidgetsBinding.instance.removeObserver(this);\n'
                                                                    '    '
                                                                    'unawaited(_subscription?.cancel());\n'
                                                                    '    super.onClose();\n'
                                                                    '  }\n'
                                                                    '}\n'},
 'lib/app/modules/donation/donation_page.dart': {'before': ['5cd7b2163b2c1bf687186da917e24cd5855f47a6f3406fdc80cd7cf7ad570357'],
                                                 'source': "import 'package:flutter/material.dart';\n"
                                                           "import 'package:get/get.dart';\n"
                                                           '\n'
                                                           'import '
                                                           "'../../core/services/purchase/donation_service.dart';\n"
                                                           "import '../../widgets/clean_ui.dart';\n"
                                                           '\n'
                                                           'class DonationPage extends StatelessWidget {\n'
                                                           '  const DonationPage({super.key});\n'
                                                           '\n'
                                                           '  @override\n'
                                                           '  Widget build(BuildContext context) {\n'
                                                           '    final service = '
                                                           'Get.find<DonationService>();\n'
                                                           '    final theme = Theme.of(context);\n'
                                                           '    final colors = theme.colorScheme;\n'
                                                           '    return Scaffold(\n'
                                                           '      appBar: AppBar(title: '
                                                           "Text('donationTitle'.tr)),\n"
                                                           '      body: Obx(() {\n'
                                                           '        final products = '
                                                           'service.products.toList()\n'
                                                           '          ..sort((a, b) => '
                                                           'service.tierFor(a.id).compareTo(service.tierFor(b.id)));\n'
                                                           '        final message = service.message.value;\n'
                                                           '        final working = service.busy.value ||\n'
                                                           '            service.loading.value ||\n'
                                                           '            service.recovering.value;\n'
                                                           '        final pending = '
                                                           'service.pendingIds.isNotEmpty;\n'
                                                           '        return ListView(\n'
                                                           '          padding: const EdgeInsets.fromLTRB(20, '
                                                           '16, 20, 32),\n'
                                                           '          children: [\n'
                                                           '            CleanPanel(\n'
                                                           '              child: Column(\n'
                                                           '                children: [\n'
                                                           '                  const '
                                                           'CleanIcon(Icons.volunteer_activism_outlined, '
                                                           'size: 72),\n'
                                                           '                  const SizedBox(height: 16),\n'
                                                           '                  Text(\n'
                                                           "                    'donationHeadline'.tr,\n"
                                                           '                    textAlign: '
                                                           'TextAlign.center,\n'
                                                           '                    style: '
                                                           'theme.textTheme.titleLarge,\n'
                                                           '                  ),\n'
                                                           '                  const SizedBox(height: 8),\n'
                                                           '                  Text(\n'
                                                           "                    'donationDescription'.tr,\n"
                                                           '                    textAlign: '
                                                           'TextAlign.center,\n'
                                                           '                    style: '
                                                           'theme.textTheme.bodyMedium?.copyWith(\n'
                                                           '                      color: '
                                                           'colors.onSurfaceVariant,\n'
                                                           '                    ),\n'
                                                           '                  ),\n'
                                                           '                ],\n'
                                                           '              ),\n'
                                                           '            ),\n'
                                                           '            const SizedBox(height: 24),\n'
                                                           '            '
                                                           "CleanSectionTitle('donationChoose'.tr),\n"
                                                           '            if (working)\n'
                                                           '              const Padding(\n'
                                                           '                padding: EdgeInsets.only(bottom: '
                                                           '16),\n'
                                                           '                child: '
                                                           'LinearProgressIndicator(),\n'
                                                           '              ),\n'
                                                           '            for (final product in products) '
                                                           '...[\n'
                                                           '              CleanPanel(\n'
                                                           '                padding: const '
                                                           'EdgeInsets.symmetric(horizontal: 16, vertical: '
                                                           '14),\n'
                                                           '                onTap: '
                                                           'service.canDonate(product)\n'
                                                           '                    ? () => '
                                                           'service.donate(product)\n'
                                                           '                    : null,\n'
                                                           '                child: Row(\n'
                                                           '                  children: [\n'
                                                           '                    CleanIcon(switch '
                                                           '(service.tierFor(product.id)) {\n'
                                                           '                      0 => '
                                                           'Icons.coffee_outlined,\n'
                                                           '                      1 => '
                                                           'Icons.favorite_outline,\n'
                                                           '                      _ => '
                                                           'Icons.auto_awesome_outlined,\n'
                                                           '                    }),\n'
                                                           '                    const SizedBox(width: 14),\n'
                                                           '                    Expanded(\n'
                                                           '                      child: Column(\n'
                                                           '                        crossAxisAlignment: '
                                                           'CrossAxisAlignment.start,\n'
                                                           '                        children: [\n'
                                                           '                          Text(product.title, '
                                                           'style: theme.textTheme.titleMedium),\n'
                                                           '                          const SizedBox(height: '
                                                           '4),\n'
                                                           '                          Text(\n'
                                                           '                            '
                                                           'product.description,\n'
                                                           '                            style: '
                                                           'theme.textTheme.bodySmall?.copyWith(\n'
                                                           '                              color: '
                                                           'colors.onSurfaceVariant,\n'
                                                           '                            ),\n'
                                                           '                          ),\n'
                                                           '                        ],\n'
                                                           '                      ),\n'
                                                           '                    ),\n'
                                                           '                    const SizedBox(width: 10),\n'
                                                           '                    if '
                                                           '(service.pendingIds.contains(product.id))\n'
                                                           '                      const '
                                                           'Icon(Icons.schedule)\n'
                                                           '                    else\n'
                                                           '                      Text(\n'
                                                           '                        product.price,\n'
                                                           '                        style: '
                                                           'theme.textTheme.titleSmall?.copyWith(\n'
                                                           '                          color: '
                                                           'colors.primary,\n'
                                                           '                          fontWeight: '
                                                           'FontWeight.bold,\n'
                                                           '                        ),\n'
                                                           '                      ),\n'
                                                           '                  ],\n'
                                                           '                ),\n'
                                                           '              ),\n'
                                                           '              const SizedBox(height: 12),\n'
                                                           '            ],\n'
                                                           '            if (message.isNotEmpty)\n'
                                                           '              Padding(\n'
                                                           '                padding: const '
                                                           'EdgeInsets.only(top: 4, bottom: 12),\n'
                                                           '                child: CleanPanel(\n'
                                                           '                  child: Row(\n'
                                                           '                    children: [\n'
                                                           '                      Icon(\n'
                                                           '                        message == '
                                                           "'donationThankYou'\n"
                                                           '                            ? '
                                                           'Icons.check_circle_outline\n'
                                                           '                            : '
                                                           'Icons.info_outline,\n'
                                                           '                        color: colors.primary,\n'
                                                           '                      ),\n'
                                                           '                      const SizedBox(width: '
                                                           '12),\n'
                                                           '                      Expanded(child: '
                                                           'Text(message.tr)),\n'
                                                           '                    ],\n'
                                                           '                  ),\n'
                                                           '                ),\n'
                                                           '              ),\n'
                                                           '            if (pending || '
                                                           'service.recoveryFailed.value)\n'
                                                           '              Padding(\n'
                                                           '                padding: const '
                                                           'EdgeInsets.only(bottom: 12),\n'
                                                           '                child: OutlinedButton.icon(\n'
                                                           '                  onPressed: working ? null : '
                                                           'service.recoverPending,\n'
                                                           '                  icon: const '
                                                           'Icon(Icons.refresh),\n'
                                                           '                  label: '
                                                           "Text('donationCheckPending'.tr),\n"
                                                           '                ),\n'
                                                           '              ),\n'
                                                           '            if (products.isEmpty || message == '
                                                           "'donationError' || "
                                                           'service.recoveryFailed.value)\n'
                                                           '              TextButton(\n'
                                                           '                onPressed: working ? null : '
                                                           'service.loadProducts,\n'
                                                           "                child: Text('retry'.tr),\n"
                                                           '              ),\n'
                                                           '            const SizedBox(height: 12),\n'
                                                           '            Text(\n'
                                                           "              'donationDisclaimer'.tr,\n"
                                                           '              textAlign: TextAlign.center,\n'
                                                           '              style: '
                                                           'theme.textTheme.bodySmall?.copyWith(\n'
                                                           '                color: colors.onSurfaceVariant,\n'
                                                           '              ),\n'
                                                           '            ),\n'
                                                           '          ],\n'
                                                           '        );\n'
                                                           '      }),\n'
                                                           '    );\n'
                                                           '  }\n'
                                                           '}\n'},
 'test/donation_service_test.dart': {'before': [None],
                                     'source': "import 'dart:async';\n"
                                               '\n'
                                               "import 'package:flutter/foundation.dart';\n"
                                               "import 'package:flutter_test/flutter_test.dart';\n"
                                               "import 'package:in_app_purchase/in_app_purchase.dart';\n"
                                               'import '
                                               "'package:swipe_clean/app/core/services/purchase/donation_service.dart';\n"
                                               '\n'
                                               "const _id = 'swipeclean.support.small';\n"
                                               '\n'
                                               'class _FakeStore implements DonationStore {\n'
                                               '  final updates = '
                                               'StreamController<List<PurchaseDetails>>.broadcast();\n'
                                               '  final product = ProductDetails(\n'
                                               '    id: _id,\n'
                                               "    title: 'Coffee',\n"
                                               "    description: 'Support the developer',\n"
                                               "    price: '¥150',\n"
                                               '    rawPrice: 150,\n'
                                               "    currencyCode: 'JPY',\n"
                                               '  );\n'
                                               '  List<PurchaseDetails>? snapshot;\n'
                                               '  bool failFinish = false;\n'
                                               '  bool failRecovery = false;\n'
                                               '  bool available = true;\n'
                                               '  bool starts = true;\n'
                                               '  int buys = 0;\n'
                                               '  int finishes = 0;\n'
                                               '\n'
                                               '  @override\n'
                                               '  Stream<List<PurchaseDetails>> get purchaseStream => '
                                               'updates.stream;\n'
                                               '\n'
                                               '  @override\n'
                                               '  Future<bool> isAvailable() async => available;\n'
                                               '\n'
                                               '  @override\n'
                                               '  Future<ProductDetailsResponse> queryProducts(Set<String> '
                                               'ids) async =>\n'
                                               '      ProductDetailsResponse(productDetails: [product], '
                                               'notFoundIDs: []);\n'
                                               '\n'
                                               '  @override\n'
                                               '  Future<bool> buy(ProductDetails product) async {\n'
                                               '    buys++;\n'
                                               '    return starts;\n'
                                               '  }\n'
                                               '\n'
                                               '  @override\n'
                                               '  Future<void> finish(PurchaseDetails purchase) async {\n'
                                               "    if (failFinish) throw StateError('test finish "
                                               "failure');\n"
                                               '    finishes++;\n'
                                               '    snapshot?.removeWhere((item) => item.purchaseID == '
                                               'purchase.purchaseID);\n'
                                               '  }\n'
                                               '\n'
                                               '  @override\n'
                                               '  Future<List<PurchaseDetails>?> unfinishedPurchases() async '
                                               '{\n'
                                               "    if (failRecovery) throw StateError('test query "
                                               "failure');\n"
                                               '    return snapshot?.toList();\n'
                                               '  }\n'
                                               '\n'
                                               '  void emit(PurchaseDetails purchase) => '
                                               'updates.add([purchase]);\n'
                                               '}\n'
                                               '\n'
                                               'PurchaseDetails _event(\n'
                                               '  PurchaseStatus status,\n'
                                               '  String transaction, {\n'
                                               '  String productId = _id,\n'
                                               '}) => PurchaseDetails(\n'
                                               '  purchaseID: transaction,\n'
                                               '  productID: productId,\n'
                                               '  verificationData: PurchaseVerificationData(\n'
                                               "    localVerificationData: '',\n"
                                               '    serverVerificationData: transaction,\n'
                                               "    source: 'test',\n"
                                               '  ),\n'
                                               '  transactionDate: null,\n'
                                               '  status: status,\n'
                                               ');\n'
                                               '\n'
                                               'void main() {\n'
                                               '  TestWidgetsFlutterBinding.ensureInitialized();\n'
                                               '  late _FakeStore store;\n'
                                               '  late DonationService service;\n'
                                               '\n'
                                               '  Future<void> start() async {\n'
                                               '    service = DonationService(store: store, productIds: '
                                               'const [_id]);\n'
                                               '    service.onInit();\n'
                                               '    await pumpEventQueue();\n'
                                               '  }\n'
                                               '\n'
                                               '  setUp(() {\n'
                                               '    debugDefaultTargetPlatformOverride = '
                                               'TargetPlatform.android;\n'
                                               '    store = _FakeStore();\n'
                                               '  });\n'
                                               '\n'
                                               '  tearDown(() async {\n'
                                               '    service.onClose();\n'
                                               '    await store.updates.close();\n'
                                               '    debugDefaultTargetPlatformOverride = null;\n'
                                               '  });\n'
                                               '\n'
                                               "  test('동일 상품은 결제 완료 후 새 거래로 반복 후원할 수 있다', () async {\n"
                                               '    await start();\n'
                                               "    expect(service.products.single.price, '¥150');\n"
                                               '    await service.donate(store.product);\n'
                                               '    await service.donate(store.product);\n'
                                               '    expect(store.buys, 1);\n'
                                               '    expect(service.busy.value, isTrue);\n'
                                               '    expect(service.message.value, '
                                               "isNot('donationThankYou'));\n"
                                               '    final first = _event(PurchaseStatus.purchased, '
                                               "'first');\n"
                                               '    store.emit(first);\n'
                                               '    await pumpEventQueue();\n'
                                               "    expect(service.message.value, 'donationThankYou');\n"
                                               '    expect(service.canDonate(store.product), isTrue);\n'
                                               '    expect(store.finishes, 1);\n'
                                               '    store.emit(first);\n'
                                               '    await pumpEventQueue();\n'
                                               '    expect(store.finishes, 1);\n'
                                               '    await service.donate(store.product);\n'
                                               "    store.emit(_event(PurchaseStatus.purchased, 'second'));\n"
                                               '    await pumpEventQueue();\n'
                                               '    expect(store.buys, 2);\n'
                                               '    expect(store.finishes, 2);\n'
                                               '    expect(service.canDonate(store.product), isTrue);\n'
                                               '  });\n'
                                               '\n'
                                               "  test('상품 ID가 없는 Android 결제 취소도 구매 잠금을 해제한다', () async {\n"
                                               '    await start();\n'
                                               '    await service.donate(store.product);\n'
                                               "    store.emit(_event(PurchaseStatus.canceled, '', "
                                               "productId: ''));\n"
                                               '    await pumpEventQueue();\n'
                                               "    expect(service.message.value, 'donationCanceled');\n"
                                               '    expect(service.canDonate(store.product), isTrue);\n'
                                               '    expect(store.finishes, 0);\n'
                                               '  });\n'
                                               '\n'
                                               "  test('대기 거래는 소비하지 않고 승인 후에만 후원 성공을 표시한다', () async {\n"
                                               '    await start();\n'
                                               '    await service.donate(store.product);\n'
                                               "    store.emit(_event(PurchaseStatus.pending, 'pending'));\n"
                                               '    await pumpEventQueue();\n'
                                               '    expect(service.pendingIds.contains(_id), isTrue);\n'
                                               '    expect(service.canDonate(store.product), isFalse);\n'
                                               '    expect(store.finishes, 0);\n'
                                               "    expect(service.message.value, 'donationPending');\n"
                                               '    store.emit(_event(PurchaseStatus.purchased, '
                                               "'pending'));\n"
                                               '    await pumpEventQueue();\n'
                                               '    expect(store.finishes, 1);\n'
                                               '    expect(service.canDonate(store.product), isTrue);\n'
                                               "    expect(service.message.value, 'donationThankYou');\n"
                                               '  });\n'
                                               '\n'
                                               "  test('시작 시 미소비 거래를 재처리하고 같은 거래의 중복 통지를 무시한다', () async {\n"
                                               '    final purchase = _event(PurchaseStatus.purchased, '
                                               "'old');\n"
                                               '    store.snapshot = [purchase];\n'
                                               '    await start();\n'
                                               '    expect(store.finishes, 1);\n'
                                               '    expect(store.snapshot, isEmpty);\n'
                                               '    expect(service.canDonate(store.product), isTrue);\n'
                                               '    store.emit(purchase);\n'
                                               '    await pumpEventQueue();\n'
                                               '    expect(store.finishes, 1);\n'
                                               '  });\n'
                                               '\n'
                                               "  test('소비 실패 동안 재결제를 막고 수동 확인 성공 후에만 해제한다', () async {\n"
                                               '    await start();\n'
                                               '    await service.donate(store.product);\n'
                                               '    final purchase = _event(PurchaseStatus.purchased, '
                                               "'retry');\n"
                                               '    store.snapshot = [purchase];\n'
                                               '    store.failFinish = true;\n'
                                               '    store.emit(purchase);\n'
                                               '    await pumpEventQueue();\n'
                                               "    expect(service.message.value, 'donationFinishPending');\n"
                                               '    expect(service.canDonate(store.product), isFalse);\n'
                                               '    expect(store.finishes, 0);\n'
                                               '    store.failFinish = false;\n'
                                               '    await service.recoverPending();\n'
                                               '    expect(store.finishes, 1);\n'
                                               "    expect(service.message.value, 'donationThankYou');\n"
                                               '    expect(service.canDonate(store.product), isTrue);\n'
                                               '  });\n'
                                               '\n'
                                               "  test('미완료 조회 실패 또는 구매 시작 실패에서 성공을 표시하지 않는다', () async {\n"
                                               '    store.failRecovery = true;\n'
                                               '    await start();\n'
                                               '    expect(service.recoveryFailed.value, isTrue);\n'
                                               '    expect(service.canDonate(store.product), isFalse);\n'
                                               "    expect(service.message.value, 'donationRecoveryError');\n"
                                               '    store.failRecovery = false;\n'
                                               '    await service.loadProducts();\n'
                                               '    expect(service.canDonate(store.product), isTrue);\n'
                                               '    store.starts = false;\n'
                                               '    await service.donate(store.product);\n'
                                               "    expect(service.message.value, 'donationError');\n"
                                               '    expect(service.canDonate(store.product), isTrue);\n'
                                               '  });\n'
                                               '\n'
                                               "  test('스토어에 연결되지 않으면 결제가 불가능하다', () async {\n"
                                               '    store.available = false;\n'
                                               '    await start();\n'
                                               '    expect(service.products, isEmpty);\n'
                                               '    expect(service.message.value, '
                                               "'donationStoreUnavailable');\n"
                                               '    expect(service.canDonate(store.product), isFalse);\n'
                                               '  });\n'
                                               '\n'
                                               "  test('복원 및 다른 상품의 구매는 신규 후원 성공이 아니다', () async {\n"
                                               '    await start();\n'
                                               "    store.emit(_event(PurchaseStatus.purchased, 'other', "
                                               "productId: 'other'));\n"
                                               '    await pumpEventQueue();\n'
                                               '    expect(store.finishes, 0);\n'
                                               "    store.emit(_event(PurchaseStatus.restored, 'restore'));\n"
                                               '    await pumpEventQueue();\n'
                                               '    expect(service.message.value, '
                                               "isNot('donationThankYou'));\n"
                                               '  });\n'
                                               '}\n'},
 'docs/DONATION_SETUP.md': {'before': [None],
                            'source': '# 개발자 후원 등록 및 테스트\n'
                                      '\n'
                                      '## 상품 ID (iOS / Android 공통)\n'
                                      '\n'
                                      '| 상품 ID | 한국어 상품명 | 일본 스토어 가격 예시 |\n'
                                      '| --- | --- | ---: |\n'
                                      '| `swipeclean.support.small` | 커피 한 잔 후원 | ¥150 |\n'
                                      '| `swipeclean.support.medium` | 개발 응원 후원 | ¥500 |\n'
                                      '| `swipeclean.support.large` | 특별 후원 | ¥1,000 |\n'
                                      '\n'
                                      '위 ID는 아직 판매 상품을 등록하지 않았다는 전제로 정한 신규 기본값이다.\n'
                                      '가격은 예시이며 실제 가격은 스토어가 제공하는 현지 통화/가격을 표시한다.\n'
                                      '상품명 및 설명의 한국어, 일본어, 영어 현지화는 각 스토어에서 등록한다.\n'
                                      '이전에 비소모성으로 등록/판매한 ID가 있다면 해당 ID를 소모성으로 재사용하지 말고 새 ID를 발급한다.\n'
                                      '\n'
                                      '후원은 선택적인 개발 지원이다. 자동 갱신, 기능 추가, 광고 제거, 자선단체\n'
                                      '기부 또는 후원자 전용 권한을 제공하지 않는다. 기존 결제 복원 UI와\n'
                                      '상품 ID별 구매 완료 잠금은 제거하며 기존 사진/정리 DB는 수정하지 않는다.\n'
                                      '\n'
                                      '## iOS (App Store Connect)\n'
                                      '\n'
                                      '1. 유료 앱 계약, 세금 및 은행 계좌 정보를 완료한다.\n'
                                      '2. 대상 앱의 인앱 구입에서 소모성(Consumable) 상품 3개를 각각 만든다.\n'
                                      '3. 위 표와 동일한 제품 ID를 입력하고 가격, 현지화, 심사 정보를 설정한다.\n'
                                      '4. 앱에서 설정 → SwipeClean 후원하기에 진입해 상품을 조회한다.\n'
                                      '5. 최초 인앱 구입 유형은 새 앱 버전과 함께 심사에 제출한다.\n'
                                      '\n'
                                      '앱 등록 없이 로컬에서 먼저 확인하려면 Xcode의 File → New → File에서\n'
                                      'StoreKit Configuration File을 만들고 소모성 테스트 상품 3개를 같은 ID로\n'
                                      '등록한다. Runner scheme의 Edit Scheme → Run → Options → StoreKit\n'
                                      'Configuration에서 파일을 선택하고 Xcode로 실행한다.\n'
                                      '실제 App Store Connect 등록 후에는 설정을 None으로 바꾸고 Sandbox Apple\n'
                                      '계정 또는 TestFlight에서 테스트한다. 출시 Archive에는 개발용 StoreKit\n'
                                      '설정을 사용하지 않는다.\n'
                                      '\n'
                                      '공식 문서:\n'
                                      '- '
                                      'https://developer.apple.com/help/app-store-connect/manage-in-app-purchases/create-consumable-or-non-consumable-in-app-purchases/\n'
                                      '- '
                                      'https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-in-app-purchase/\n'
                                      '- '
                                      'https://developer.apple.com/documentation/xcode/setting-up-storekit-testing-in-xcode\n'
                                      '\n'
                                      '## Android (Google Play Console)\n'
                                      '\n'
                                      '1. 개발자 결제 프로필과 지급 계좌를 설정한다.\n'
                                      '2. 대상 앱의 정식 applicationId, 서명과 일치하는 AAB를 내부 테스트 트랙에 업로드한다.\n'
                                      '3. 수익 창출 설정의 일회성 제품(One-time products)에서 상품 3개를 만든다.\n'
                                      '4. 같은 ID와 지역별 가격/현지화를 지정하고 각 상품의 일반 구매(Buy) 옵션 하나를 활성화한다.\n'
                                      '   구독, 대여, 여러 구매 옵션/할인은 사용하지 않는다.\n'
                                      '5. 라이선스 테스트 계정을 등록하고 테스트용 결제수단으로 확인한다.\n'
                                      '\n'
                                      '앱에서 Google Play의 구매 완료 이벤트 또는 미소비 거래 조회 결과를 처리하고\n'
                                      '소비(consume) 성공 이후 다시 구매할 수 있도록 한다. Play에서 소비 성공은\n'
                                      '승인 처리를 포함하므로 소비 뒤 별도로 acknowledge하지 않는다.\n'
                                      '테스트 계정이 아닌 실제 결제 수단은 실제로 청구될 수 있다.\n'
                                      '\n'
                                      '공식 문서:\n'
                                      '- '
                                      'https://support.google.com/googleplay/android-developer/answer/16430488\n'
                                      '- https://developer.android.com/google/play/billing/integrate\n'
                                      '- https://developer.android.com/google/play/billing/test\n'
                                      '\n'
                                      '## 빌드\n'
                                      '\n'
                                      '기본 ID대로 등록하면 별도의 dart-define이 없어도 상품을 조회한다.\n'
                                      '기존 `config/store.local.json`이 있으면 다른 설정을 그대로 두고\n'
                                      '`DONATION_SMALL_ID`, `DONATION_MEDIUM_ID`, `DONATION_LARGE_ID` 세 값만\n'
                                      '위 표와 일치시키거나 실제 신규 등록 ID를 지정한다.\n'
                                      '예전 `com.example.swipeclean.support.*` 예시 ID를 사용하면 상품을 조회할 수 없다.\n'
                                      '\n'
                                      '```sh\n'
                                      'flutter pub get\n'
                                      'dart format lib test\n'
                                      'flutter analyze\n'
                                      'flutter test\n'
                                      'flutter run\n'
                                      '# 검증된 실제 출시 설정 및 서명 완료 후:\n'
                                      'python3 tool/check_release.py\n'
                                      'flutter build appbundle '
                                      '--dart-define-from-file=config/store.local.json\n'
                                      'flutter build ipa --dart-define-from-file=config/store.local.json\n'
                                      '```\n'
                                      '\n'
                                      '광고 테스트 플래그 ADMOB_TEST_MODE는 인앱 구입 테스트 모드와 별개다.\n'
                                      '실제 결제가 발생하지 않도록 Apple StoreKit/Sandbox 또는 Google Play 라이선스\n'
                                      '테스트 환경을 확인한 후 테스트한다. 가짜 결제 성공 버튼이나 가격을 표시하지 않는다.\n'
                                      '\n'
                                      '## 검증 항목\n'
                                      '\n'
                                      '- 동일 상품 2회 연속 후원, 취소/실패, 지연 승인, 앱 재시작, 미완료 소비 재시도.\n'
                                      '- 상품 ID 미등록, 스토어 오프라인, 가격 현지화, 다국어 및 다크 테마.\n'
                                      '- 스토어 거래 상태에 따라 감사 메시지 표시 및 버튼 잠금 해제.\n'
                                      '- 기존 후원 기록을 새로운 후원 성공이나 기능 권한으로 처리하지 않음.\n'
                                      '- iOS 구매 스트림 또는 Android 미완료 조회로 거래 마무리, 중복 거래 이벤트 방지.\n'
                                      '- SDK 결과가 불확실하면 성공 표시 대신 결제 상태 확인을 안내한다.\n'
                                      '  iOS에서 거래 상태 이벤트가 유실되어 화면이 잠긴 경우 앱을 다시 실행해 미완료\n'
                                      '  거래를 확인하고 스토어 구매 내역을 확인한다. 완료 여부가 불분명한 상황에서\n'
                                      '  바로 새로운 결제를 시도하지 않는다.\n'
                                      '\n'
                                      '별도 계정/서버 없이 SDK 거래 상태를 사용한다. 서버 영수증 검증·환불 감지·\n'
                                      '실제 정산 확인은 제공하지 않는다. 수익/환불 및 지급은 각 스토어 콘솔에서 확인한다.\n'
                                      '서버에서 권한을 지급하는 결제로 확장하는 경우 별도 영수증 및 거래 검증을 설계한다.\n'
                                      'Flutter/Dart SDK와 실제 상점 계정이 없는 검토 환경에서는 플랫폼 빌드와 결제 테스트를\n'
                                      '실행하지 못했다. 위 과정과 테스트 파일을 실제 개발 기기에서 반드시 검증한다.\n'}}

EDITS = {'lib/app/bindings/app_binding.dart': [('Get.put(DonationService(repository));',
                                        'Get.put(DonationService());')],
 'lib/app/core/translations/app_translations.dart': [('      "donationTitle": "Support SwipeClean",\n'
                                                      '      "donationShortDescription": "One-time voluntary '
                                                      'support",\n'
                                                      '      "donationDescription":\n'
                                                      '          "SwipeClean is free to use. If it has been '
                                                      'helpful, you can support its development with a '
                                                      'one-time contribution.",\n'
                                                      '      "donationDisclaimer":\n'
                                                      '          "A voluntary one-time purchase. It does not '
                                                      'unlock features or change app behavior.",\n'
                                                      '      "donationRestore": "Restore purchases",\n'
                                                      '      "donationNotConfigured": "Donation options are '
                                                      'not available yet.",\n'
                                                      '      "donationStoreUnavailable": "The store is '
                                                      'currently unavailable.",\n'
                                                      '      "donationProductsNotFound": "Donation products '
                                                      'could not be loaded.",\n'
                                                      '      "donationError": "The purchase could not be '
                                                      'completed. Please try again.",\n'
                                                      '      "donationThankYou": "Thank you for supporting '
                                                      'SwipeClean!",\n'
                                                      '      "donationRestoreStarted": "Checking previous '
                                                      'contributions…",\n',
                                                      '      "donationTitle": "Support SwipeClean",\n'
                                                      '      "donationHeadline": "Support independent '
                                                      'development",\n'
                                                      '      "donationChoose": "Choose a contribution",\n'
                                                      '      "donationCheckPending": "Check pending '
                                                      'payment",\n'
                                                      '      "donationFinishPending": "Finishing the '
                                                      'payment. Please check its status before contributing '
                                                      'again.",\n'
                                                      '      "donationRecoveryError": "Could not check '
                                                      'payment status. Please retry.",\n'
                                                      '      "donationShortDescription": "Voluntary '
                                                      'developer support",\n'
                                                      '      "donationDescription":\n'
                                                      '          "SwipeClean is free to use. If it has been '
                                                      'helpful, please consider supporting its continued '
                                                      'development.",\n'
                                                      '      "donationDisclaimer":\n'
                                                      '          "Each contribution is a one-time payment, '
                                                      'not a subscription. You can contribute again whenever '
                                                      'you like. No features or ads are changed.",\n'
                                                      '      "donationNotConfigured": "Donation options are '
                                                      'not available yet.",\n'
                                                      '      "donationStoreUnavailable": "The store is '
                                                      'currently unavailable.",\n'
                                                      '      "donationProductsNotFound": "Donation products '
                                                      'could not be loaded.",\n'
                                                      '      "donationError": "The purchase could not be '
                                                      'completed. Please try again.",\n'
                                                      '      "donationThankYou": "Thank you for supporting '
                                                      'SwipeClean!",\n'),
                                                     ('      "donationTitle": "SwipeClean 후원하기",\n'
                                                      '      "donationShortDescription": "원하는 금액으로 일회성 후원",\n'
                                                      '      "donationDescription":\n'
                                                      '          "SwipeClean은 무료로 이용할 수 있습니다. 앱이 도움이 되었다면 '
                                                      '원하는 금액으로 개발을 후원해 주세요.",\n'
                                                      '      "donationDisclaimer": "자발적인 일회성 후원입니다. 기능 잠금 '
                                                      '해제나 앱 동작 변경은 없습니다.",\n'
                                                      '      "donationRestore": "이전 후원 복원",\n'
                                                      '      "donationNotConfigured": "아직 후원 상품이 준비되지 '
                                                      '않았습니다.",\n'
                                                      '      "donationStoreUnavailable": "현재 스토어에 연결할 수 '
                                                      '없습니다.",\n'
                                                      '      "donationProductsNotFound": "후원 상품을 불러오지 '
                                                      '못했습니다.",\n'
                                                      '      "donationError": "후원을 완료하지 못했습니다. 잠시 후 다시 시도해 '
                                                      '주세요.",\n'
                                                      '      "donationThankYou": "SwipeClean을 후원해 주셔서 '
                                                      '감사합니다!",\n'
                                                      '      "donationRestoreStarted": "이전 후원을 확인하고 '
                                                      '있습니다…",\n',
                                                      '      "donationTitle": "SwipeClean 후원하기",\n'
                                                      '      "donationHeadline": "더 좋은 SwipeClean을 함께 '
                                                      '만들어요",\n'
                                                      '      "donationChoose": "후원 금액 선택",\n'
                                                      '      "donationCheckPending": "결제 상태 확인",\n'
                                                      '      "donationFinishPending": "결제 마무리를 확인 중입니다. 다시 '
                                                      '후원하기 전에 결제 상태를 확인해 주세요.",\n'
                                                      '      "donationRecoveryError": "결제 상태를 확인할 수 없습니다. 다시 '
                                                      '시도해 주세요.",\n'
                                                      '      "donationShortDescription": "자발적인 개발자 후원",\n'
                                                      '      "donationDescription":\n'
                                                      '          "SwipeClean은 무료로 이용할 수 있습니다. 앱이 도움이 되었다면 더 '
                                                      '좋은 앱을 만들 수 있도록 개발을 후원해 주세요.",\n'
                                                      '      "donationDisclaimer": "구독이 아닌 1회 결제이며 언제든 다시 '
                                                      '후원할 수 있습니다. 앱의 기능이나 광고 표시에는 변화가 없습니다.",\n'
                                                      '      "donationNotConfigured": "아직 후원 상품이 준비되지 '
                                                      '않았습니다.",\n'
                                                      '      "donationStoreUnavailable": "현재 스토어에 연결할 수 '
                                                      '없습니다.",\n'
                                                      '      "donationProductsNotFound": "후원 상품을 불러오지 '
                                                      '못했습니다.",\n'
                                                      '      "donationError": "후원을 완료하지 못했습니다. 잠시 후 다시 시도해 '
                                                      '주세요.",\n'
                                                      '      "donationThankYou": "SwipeClean을 후원해 주셔서 '
                                                      '감사합니다!",\n'),
                                                     ('      "donationTitle": "SwipeCleanを応援",\n'
                                                      '      "donationShortDescription": "任意の金額で一回限りの支援",\n'
                                                      '      "donationDescription": '
                                                      '"SwipeCleanは無料で利用できます。お役に立てた場合は、任意の金額で開発をご支援ください。",\n'
                                                      '      "donationDisclaimer": '
                                                      '"任意の一回限りの購入です。機能の解除やアプリの動作変更はありません。",\n'
                                                      '      "donationRestore": "以前の購入を復元",\n'
                                                      '      "donationNotConfigured": "支援商品はまだ利用できません。",\n'
                                                      '      "donationStoreUnavailable": "現在ストアに接続できません。",\n'
                                                      '      "donationProductsNotFound": '
                                                      '"支援商品を読み込めませんでした。",\n'
                                                      '      "donationError": "購入を完了できませんでした。もう一度お試しください。",\n'
                                                      '      "donationThankYou": '
                                                      '"SwipeCleanへのご支援ありがとうございます！",\n'
                                                      '      "donationRestoreStarted": "以前のご支援を確認しています…",\n',
                                                      '      "donationTitle": "SwipeCleanを応援",\n'
                                                      '      "donationHeadline": "もっと使いやすいSwipeCleanへ",\n'
                                                      '      "donationChoose": "支援金額を選ぶ",\n'
                                                      '      "donationCheckPending": "決済状況を確認",\n'
                                                      '      "donationFinishPending": '
                                                      '"決済の完了を確認中です。再度支援する前に状況をご確認ください。",\n'
                                                      '      "donationRecoveryError": '
                                                      '"決済状況を確認できませんでした。もう一度お試しください。",\n'
                                                      '      "donationShortDescription": "開発者への任意の支援",\n'
                                                      '      "donationDescription": '
                                                      '"SwipeCleanは無料で利用できます。お役に立てたら、今後の開発をご支援いただけるとうれしいです。",\n'
                                                      '      "donationDisclaimer": '
                                                      '"定期購入ではなく、その都度のお支払いです。何度でも応援できます。機能や広告の表示は変わりません。",\n'
                                                      '      "donationNotConfigured": "支援商品はまだ利用できません。",\n'
                                                      '      "donationStoreUnavailable": "現在ストアに接続できません。",\n'
                                                      '      "donationProductsNotFound": '
                                                      '"支援商品を読み込めませんでした。",\n'
                                                      '      "donationError": "購入を完了できませんでした。もう一度お試しください。",\n'
                                                      '      "donationThankYou": '
                                                      '"SwipeCleanへのご支援ありがとうございます！",\n')]}

TEXT_EDITS = {'README.md': [('  --dart-define=DONATION_SMALL_ID=com.example.swipeclean.support.small \\\n'
                '  --dart-define=DONATION_MEDIUM_ID=com.example.swipeclean.support.medium \\\n'
                '  --dart-define=DONATION_LARGE_ID=com.example.swipeclean.support.large\n',
                '  --dart-define=DONATION_SMALL_ID=swipeclean.support.small \\\n'
                '  --dart-define=DONATION_MEDIUM_ID=swipeclean.support.medium \\\n'
                '  --dart-define=DONATION_LARGE_ID=swipeclean.support.large\n'),
               ('- 선택형 일회성 후원 인앱 상품과 구매 복원 (기능 잠금 해제 없음)\n',
                '- 반복 가능한 선택형 소모성 후원 인앱 상품 (자동 갱신·기능 잠금 해제·광고 제거 없음)\n'),
               ('App Store Connect와 Play Console에 후원 상품을 각각 비소모성(non-consumable) 상품으로 등록하고 ID를 맞춰야 합니다. 상품 '
                '가격은 스토어에서 관리합니다. 실제 광고 ID 설정, 기기별 미디어 권한과 삭제 확인, 지역 광고 동의, 정식 개인정보 정책/이용약관, Release 서명 및 '
                '스토어 심사도 필요합니다.\n',
                'App Store Connect에는 소모성(Consumable) 인앱 구입, Play Console에는 구매 후 소비하는 일회성 상품을 등록하고 ID를 맞춰야 '
                '합니다. 상품 가격은 스토어에서 관리합니다. 실제 광고 ID 설정, 기기별 미디어 권한과 삭제 확인, 지역 광고 동의, 정식 개인정보 정책/이용약관, Release '
                '서명 및 스토어 심사도 필요합니다.\n')],
 'DEVELOPMENT_PLAN.md': [('- 구매 시 기능 제한을 바꾸지 않는 자발적 일회성 후원 상품 제공\n',
                          '- 자동 갱신 없이 반복 결제할 수 있고 기능이나 광고를 변경하지 않는 자발적 소모성 후원 상품 제공\n')],
 'docs/RELEASE_CHECKLIST.md': [('- [ ] App Store Connect / Play Console에 3개 일회성 비소모성 후원 상품을 등록한다.\n',
                                '- [ ] App Store Connect에 3개 소모성, Play Console에 3개 일회성 후원 상품(구매 옵션 1개, 구매 후 '
                                '소비)을 등록한다.\n'),
                               ('- [ ] 스토어 테스트 환경에서 결제 성공/실패/취소/대기/복원 및 승인 완료를 시험한다.\n',
                                '- [ ] 스토어 테스트 환경에서 결제 성공/실패/취소/대기/동일 상품 재구매 및 승인·소비 완료와 미완료 거래 재처리를 '
                                '시험한다.\n'),
                               ('- 후원: 기능 잠금 해제와 관계없는 비소모성 선택 상품이며 거래 처리와 환불 절차는 실제 스토어 안내를 따른다.\n',
                                '- 후원: 자동 갱신 없이 반복 구매 가능한 소모성 선택 상품으로 기능이나 광고 표시를 변경하지 않으며 거래 처리와 환불 절차는 실제 '
                                '스토어 안내를 따른다.\n')],
 'pubspec.yaml': [('  in_app_purchase: 3.3.1\n',
                   '  in_app_purchase: 3.3.1\n  in_app_purchase_android: 0.5.0\n')],
 'pubspec.lock': [('  in_app_purchase_android:\n    dependency: transitive\n',
                   '  in_app_purchase_android:\n    dependency: "direct main"\n')],
 'config/store.example.json': [('  "DONATION_SMALL_ID": "com.example.swipeclean.support.small",\n'
                                '  "DONATION_MEDIUM_ID": "com.example.swipeclean.support.medium",\n'
                                '  "DONATION_LARGE_ID": "com.example.swipeclean.support.large",\n',
                                '  "DONATION_SMALL_ID": "swipeclean.support.small",\n'
                                '  "DONATION_MEDIUM_ID": "swipeclean.support.medium",\n'
                                '  "DONATION_LARGE_ID": "swipeclean.support.large",\n')]}

DOCS = {'CHANGELOG.md': '## 반복 가능한 소모성 개발자 후원\n'
                 '\n'
                 '- 후원 3종을 자동 갱신 없는 소모성 결제로 전환하고 이전 구매 복원과 영구 구매 잠금을 제거한다.\n'
                 '- Android 미소비 거래 조회/소비, iOS 미완료 거래 완료 처리, 중복 통지 및 결제 상태 처리를 개선한다.\n'
                 '- 한국어/일본어/영어 후원 UI와 스토어 지역 가격, 신규 기본 상품 ID를 적용한다.\n'
                 '- 광고/사진 삭제/정리 DB는 변경하지 않고 모의 스토어 회귀 테스트와 등록·테스트 문서를 추가한다.\n'
                 '- Flutter/Dart SDK 및 스토어 계정 부재로 dart format, flutter analyze/test, 플랫폼 빌드와 실제 결제 검증은 '
                 '미실행이다.',
 'README.md': '## 반복 가능한 개발자 후원\n'
              '\n'
              '기본 상품 ID는 `swipeclean.support.small`, `swipeclean.support.medium`,\n'
              '`swipeclean.support.large`이다. 스토어 등록, 가격 예시, StoreKit/Play\n'
              '테스트 절차는 [docs/DONATION_SETUP.md](docs/DONATION_SETUP.md)를 참고한다.\n'
              '같은 상품을 다시 구매할 수 있고, 구독이나 광고 제거 및 기능 제한 변경은 없다.\n'
              'Flutter/Dart SDK와 실제 스토어 계정이 없는 검토 환경에서 패치 적용 및 정적\n'
              '검토만 했으며 dart format, flutter analyze/test, 플랫폼 빌드, 실결제 테스트는 미실행이다.\n'}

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
    fd, name = tempfile.mkstemp(prefix='.donation_', dir=path.parent)
    try:
        with os.fdopen(fd, 'wb') as f:
            f.write(data)
        os.chmod(name, (path.stat().st_mode & 0o777) if path.exists() else 0o644)
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)




def token_spans(source):
    """Dart 포맷터가 수정한 공백/후행 쉼표만 무시하고 원본 위치를 유지한다."""
    pattern = r"(?:'''[\s\S]*?'''|\"\"\"[\s\S]*?\"\"\"|'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"|[A-Za-z_$]\w*|\d+|[^\s])"
    matches = list(re.finditer(pattern, source))
    return [
        (m.group(), m.start(), m.end())
        for i, m in enumerate(matches)
        if not (m.group() == ',' and i + 1 < len(matches)
                and matches[i + 1].group() in (')', ']', '}'))
    ]


def match_spans(source, fragment):
    """변경 구간이 유일한지 검사하며 소스 나머지는 변경하지 않는다."""
    target = [t[0] for t in token_spans(fragment)]
    if not target:
        return []
    tokens = token_spans(source)
    values = [t[0] for t in tokens]
    size = len(target)
    return [
        (tokens[i][1], tokens[i + size - 1][2])
        for i, value in enumerate(values)
        if value == target[0] and values[i:i+size] == target
    ]


def edited_files(root, changes, conflicts):
    for rel, replacements in EDITS.items():
        path = root / rel
        if path.is_symlink() or root not in path.resolve().parents or not path.is_file():
            conflicts.append(f'{rel}: 안전한 소스 파일 경로를 확인할 수 없음')
            continue
        try:
            old = path.read_bytes()
            source = old.decode('utf-8')
            if source.startswith('\ufeff'):
                raise ValueError('UTF-8 BOM이 있어 별도 확인이 필요합니다.')
            for index, (before, after) in enumerate(replacements, 1):
                # 먼저 변경 후 코드를 검사해 재실행/부분 적용을 지원한다.
                already = match_spans(source, after)
                if len(already) == 1:
                    continue
                if already:
                    raise ValueError(f'변경 구간 {index}: 적용된 코드가 여러 개')
                spans = match_spans(source, before)
                if len(spans) != 1:
                    raise ValueError(f'변경 구간 {index}: 일치하는 원본 코드 {len(spans)}개 (사용자 코드 보호)')
                start, end = spans[0]
                replacement = after.strip()
                if '\r\n' in source and '\n' not in source.replace('\r\n', ''):
                    replacement = replacement.replace('\n', '\r\n')
                source = source[:start] + replacement + source[end:]
            if rel.endswith('app_translations.dart'):
                for key in ('donationHeadline', 'donationChoose', 'donationCheckPending',
                            'donationFinishPending', 'donationRecoveryError'):
                    if len(re.findall(r"""['"]""" + key + r"""['"]\s*:""", source)) != 3:
                        raise ValueError(f'후원 번역 키 누락 또는 중복: {key}')
            new = source.encode('utf-8')
            if old != new:
                changes.append((path, old, new))
        except (OSError, ValueError) as exc:
            conflicts.append(f'{rel}: {exc}')


def apply_text_files(root, changes, conflicts):
    for rel in sorted(set(TEXT_EDITS) | set(DOCS)):
        path = root / rel
        if path.is_symlink() or root not in path.resolve().parents or not path.is_file():
            conflicts.append(f'{rel}: 안전한 소스 파일 경로를 확인할 수 없음')
            continue
        try:
            old = path.read_bytes()
            source = old.decode('utf-8')
            crlf = '\r\n' in source and '\n' not in source.replace('\r\n', '')
            source = source.replace('\r\n', '\n')
            for before, after in TEXT_EDITS.get(rel, ()):
                if source.count(after) == 1:
                    continue
                if source.count(before) != 1 or source.count(after):
                    raise ValueError('문서 또는 설정의 예상 구간이 변경됨 (사용자 코드 보호)')
                source = source.replace(before, after, 1)
            if rel in DOCS:
                section = DOCS[rel].strip()
                marker = section.splitlines()[0]
                if section not in source:
                    if marker in source:
                        raise ValueError('후원 문서 제목은 같지만 내용이 다름')
                    source = source.rstrip() + '\n\n' + section + '\n'
            if crlf:
                source = source.replace('\n', '\r\n')
            data = source.encode('utf-8')
            if old != data:
                changes.append((path, old, data))
        except (OSError, ValueError) as exc:
            conflicts.append(f'{rel}: {exc}')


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
    edited_files(root, changes, conflicts)
    apply_text_files(root, changes, conflicts)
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
        print('후원 적용 완료 상태입니다. 변경할 파일이 없습니다.')
        return 0
    if args.verify:
        print(f'후원 미적용 파일 {len(changes)}개.', file=sys.stderr)
        return 1
    print(f'후원 변경 예정 파일: {len(changes)}개')
    for path, old, _ in changes:
        print(f'  {"추가" if old is None else "수정"}: {path.relative_to(root)}')
    if args.check:
        print('사전 검사 통과. 파일은 수정하지 않았습니다.')
        return 0

    # 쓰기 전 변경 대상 기존 파일을 별도 폴더에 백업하고 모두 재확인한다.
    backup = Path(tempfile.mkdtemp(prefix='swipe_clean_donation_backup_', dir=root.parent))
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
    print(f'후원 적용 완료. 기존 파일 백업: {backup}')
    print('다음: dart format lib test && flutter analyze && flutter test')
    return 0


if __name__ == '__main__':
    sys.exit(main())
