import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

/// 결제 SDK와 상태 처리를 분리해 실제 청구 없이 회귀 테스트할 수 있게 한다.
abstract interface class DonationStore {
  Stream<List<PurchaseDetails>> get purchaseStream;
  Future<bool> isAvailable();
  Future<ProductDetailsResponse> queryProducts(Set<String> ids);
  Future<bool> buy(ProductDetails product);
  Future<void> finish(PurchaseDetails purchase);

  /// Android의 미소비 거래 목록. iOS는 구매 스트림의 미완료 거래를 사용한다.
  Future<List<PurchaseDetails>?> unfinishedPurchases();
}

class _PlatformDonationStore implements DonationStore {
  final InAppPurchase _store = InAppPurchase.instance;

  bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  InAppPurchaseAndroidPlatformAddition get _android =>
      _store.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _store.purchaseStream;

  @override
  Future<bool> isAvailable() => _store.isAvailable();

  @override
  Future<ProductDetailsResponse> queryProducts(Set<String> ids) =>
      _store.queryProductDetails(ids);

  @override
  Future<bool> buy(ProductDetails product) => _store.buyConsumable(
    purchaseParam: PurchaseParam(productDetails: product),
    // Android는 지연 승인/앱 재실행에도 미소비 거래를 직접 처리한다.
    autoConsume: !_isAndroid,
  );

  @override
  Future<List<PurchaseDetails>?> unfinishedPurchases() async {
    if (!_isAndroid) return null;
    final response = await _android.queryPastPurchases();
    if (response.error != null) {
      throw StateError('unfinished_purchase_query_failed');
    }
    return response.pastPurchases;
  }

  @override
  Future<void> finish(PurchaseDetails purchase) async {
    if (_isAndroid) {
      if (purchase.status == PurchaseStatus.purchased ||
          purchase.status == PurchaseStatus.restored) {
        // Play의 소비 성공 자체가 승인 처리다. 소비 후 별도 승인하지 않는다.
        final result = await _android.consumePurchase(purchase);
        if (result.responseCode != BillingResponse.ok) {
          throw StateError('donation_consume_failed');
        }
      }
      return;
    }
    if (purchase.pendingCompletePurchase) {
      await _store.completePurchase(purchase);
    }
  }
}

/// 구독, 영구 권한, 광고 제거가 없는 반복 가능한 스토어 후원.
class DonationService extends GetxService with WidgetsBindingObserver {
  DonationService({DonationStore? store, List<String>? productIds})
    : _store = store ?? _PlatformDonationStore(),
      _ids = List.unmodifiable(productIds ?? configuredProductIds);

  static const configuredProductIds = <String>[
    String.fromEnvironment(
      'DONATION_SMALL_ID',
      defaultValue: 'swipeclean.support.small',
    ),
    String.fromEnvironment(
      'DONATION_MEDIUM_ID',
      defaultValue: 'swipeclean.support.medium',
    ),
    String.fromEnvironment(
      'DONATION_LARGE_ID',
      defaultValue: 'swipeclean.support.large',
    ),
  ];

  final DonationStore _store;
  final List<String> _ids;
  final products = <ProductDetails>[].obs;
  final pendingIds = <String>{}.obs;
  final busy = false.obs;
  final loading = false.obs;
  final recovering = false.obs;
  final recoveryFailed = false.obs;
  final message = ''.obs;

  StreamSubscription<List<PurchaseDetails>>? _subscription;
  Future<void> _processing = Future<void>.value();
  final _unfinished = <String, PurchaseDetails>{};
  final _completed = <String>{};
  String? _activeId;
  bool _launching = false;
  bool _closed = false;

  Set<String> get _configured => _ids.where((id) => id.isNotEmpty).toSet();

  bool get hasConfiguredProducts => _configured.isNotEmpty;

  int tierFor(String id) => _ids.indexOf(id);

  bool canDonate(ProductDetails product) =>
      !busy.value &&
      !loading.value &&
      !recovering.value &&
      !recoveryFailed.value &&
      _configured.contains(product.id) &&
      !pendingIds.contains(product.id) &&
      products.any((item) => identical(item, product));

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    _subscription = _store.purchaseStream.listen(
      (purchases) => unawaited(_enqueue(() => _handlePurchases(purchases))),
      onError: (Object error) {
        // 결과가 불확실하면 성공으로 표시하지 않고 다음 조회에서 재확인한다.
        final id = _activeId;
        if (id != null) {
          pendingIds.add(id);
          _settle(id);
        }
        message.value = 'donationError';
      },
    );
    unawaited(loadProducts());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !loading.value &&
        hasConfiguredProducts) {
      unawaited(recoverPending());
    }
  }

  Future<void> _enqueue(Future<void> Function() task) {
    _processing = _processing.then((_) async {
      if (_closed) return;
      try {
        await task();
      } catch (_) {
        if (!_closed) message.value = 'donationError';
      }
    });
    return _processing;
  }

  Future<void> loadProducts() async {
    if (_closed || loading.value || busy.value || recovering.value) return;
    loading.value = true;
    message.value = '';
    products.clear();
    try {
      if (!hasConfiguredProducts) {
        message.value = 'donationNotConfigured';
        return;
      }
      if (!await _store.isAvailable()) {
        message.value = 'donationStoreUnavailable';
        return;
      }
      // 이전 실행에서 결제가 끝나기 전에 종료한 경우 결제하기 전에 재확인한다.
      await recoverPending();
      if (recoveryFailed.value || _closed) return;
      final response = await _store.queryProducts(_configured);
      if (_closed) return;
      if (response.error != null) {
        message.value = 'donationError';
        return;
      }
      // 상품 ID별 한 개의 일반 구매 옵션만 등록하는 것이 전제다.
      final unique = <String, ProductDetails>{};
      for (final product in response.productDetails) {
        if (_configured.contains(product.id)) {
          unique.putIfAbsent(product.id, () => product);
        }
      }
      products.assignAll(unique.values);
      if (products.isEmpty) {
        message.value = 'donationProductsNotFound';
      } else if (message.value != 'donationThankYou' &&
          message.value != 'donationFinishPending' &&
          message.value != 'donationCanceled' &&
          message.value != 'donationError') {
        message.value = pendingIds.isEmpty ? '' : 'donationPending';
      }
    } catch (_) {
      if (!_closed) message.value = 'donationStoreUnavailable';
    } finally {
      if (!_closed) loading.value = false;
    }
  }

  Future<void> donate(ProductDetails product) async {
    if (_closed || !canDonate(product)) return;
    _activeId = product.id;
    _launching = true;
    busy.value = true;
    message.value = 'donationPending';
    try {
      // true는 스토어 결제 화면이 시작되었다는 의미일 뿐 결제 성공이 아니다.
      final started = await _store.buy(product);
      if (!started && _activeId == product.id) {
        _settle(product.id);
        message.value = 'donationError';
      }
    } catch (_) {
      if (_activeId == product.id) {
        _settle(product.id);
        message.value = 'donationError';
      }
    } finally {
      _launching = false;
      if (!_closed) busy.value = _activeId != null;
    }
  }

  void _settle(String id) {
    if (_activeId == id) _activeId = null;
    if (!_closed) busy.value = _launching || _activeId != null;
  }

  String _transactionKey(PurchaseDetails purchase) {
    // Android 구매 토큰이나 iOS 거래 ID로 같은 거래의 중복 스트림을 무시한다.
    final identifier = purchase.purchaseID;
    final token = purchase.verificationData.serverVerificationData;
    final key = defaultTargetPlatform == TargetPlatform.android
        ? (token.isNotEmpty ? token : identifier)
        : identifier;
    return key == null || key.isEmpty
        ? ''
        : '${purchase.productID}:$key';
  }

  String _retryKey(PurchaseDetails purchase) {
    final key = _transactionKey(purchase);
    return key.isEmpty ? purchase.productID : key;
  }

  /// 구매 복원이 아니라 아직 승인/소비하지 못한 거래만 재처리한다.
  Future<void> recoverPending() async {
    if (_closed || busy.value || recovering.value || !hasConfiguredProducts) {
      return;
    }
    recovering.value = true;
    try {
      await _enqueue(() async {
        List<PurchaseDetails>? snapshot;
        try {
          snapshot = await _store.unfinishedPurchases().timeout(
            const Duration(seconds: 30),
          );
          recoveryFailed.value = false;
        } catch (_) {
          recoveryFailed.value = true;
          message.value = 'donationRecoveryError';
          return;
        }
        if (snapshot != null) {
          // Android 조회에 없는 미완료 거래는 이미 소비되었거나 취소된 것이다.
          final active = snapshot
              .where((purchase) => _configured.contains(purchase.productID))
              .map((purchase) => purchase.productID)
              .toSet();
          pendingIds.removeWhere((id) => !active.contains(id));
          _unfinished.removeWhere(
            (_, purchase) => !active.contains(purchase.productID),
          );
          await _handlePurchases(snapshot);
        } else {
          await _handlePurchases(_unfinished.values.toList());
        }
        if (pendingIds.isEmpty &&
            (message.value == 'donationPending' ||
                message.value == 'donationFinishPending' ||
                message.value == 'donationRecoveryError')) {
          message.value = '';
        }
      });
    } finally {
      if (!_closed) recovering.value = false;
    }
  }

  Future<void> _handlePurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (_closed) return;
      final id = purchase.productID;
      // Play는 취소/실패 시 상품 ID가 없는 이벤트를 보낼 수 있다.
      if (id.isEmpty &&
          _activeId != null &&
          (purchase.status == PurchaseStatus.canceled ||
              purchase.status == PurchaseStatus.error)) {
        _settle(_activeId!);
        message.value = purchase.status == PurchaseStatus.canceled
            ? 'donationCanceled'
            : 'donationError';
        continue;
      }
      if (!_configured.contains(id)) continue;
      final key = _transactionKey(purchase);
      if (key.isNotEmpty && _completed.contains(key)) continue;

      if (purchase.status == PurchaseStatus.pending) {
        pendingIds.add(id);
        _settle(id);
        message.value = 'donationPending';
        continue;
      }

      final retryKey = _retryKey(purchase);
      pendingIds.add(id);
      _settle(id);
      try {
        if (purchase.status == PurchaseStatus.purchased && key.isEmpty) {
          throw StateError('missing_transaction_id');
        }
        // 기능 지급이 없는 팁이므로 SDK에서 받은 거래 상태를 처리한다.
        // 별도 서버 영수증/환불 검증이나 정산액 계산은 수행하지 않는다.
        await _store.finish(purchase).timeout(const Duration(seconds: 30));
        _unfinished.remove(retryKey);
        pendingIds.remove(id);
        switch (purchase.status) {
          case PurchaseStatus.purchased:
            if (key.isNotEmpty) _completed.add(key);
            message.value = 'donationThankYou';
          case PurchaseStatus.restored:
            if (key.isNotEmpty) _completed.add(key);
            // 복원 이벤트를 신규 후원 성공으로 표시하지 않는다.
            message.value = '';
          case PurchaseStatus.canceled:
            message.value = 'donationCanceled';
          case PurchaseStatus.error:
            message.value = 'donationError';
          case PurchaseStatus.pending:
            break;
        }
      } catch (_) {
        // 승인/소비 실패 중에는 같은 상품의 추가 결제를 잠근다.
        _unfinished[retryKey] = purchase;
        message.value = 'donationFinishPending';
      }
    }
  }

  @override
  void onClose() {
    if (_closed) return;
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_subscription?.cancel());
    super.onClose();
  }
}
