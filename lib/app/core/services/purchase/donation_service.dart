import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../../../data/repositories/cleanup_repository.dart';

/// 후원은 기능 잠금 해제 없이 비소모성 스토어 상품으로 처리한다.
class DonationService extends GetxService {
  DonationService(this.repository);
  final CleanupRepository repository;
  static const _ids = <String>[
    String.fromEnvironment('DONATION_SMALL_ID'),
    String.fromEnvironment('DONATION_MEDIUM_ID'),
    String.fromEnvironment('DONATION_LARGE_ID'),
  ];

  final InAppPurchase _store = InAppPurchase.instance;
  final products = <ProductDetails>[].obs;
  final purchasedIds = <String>{}.obs;
  final pendingIds = <String>{}.obs;
  final busy = false.obs, loading = false.obs;
  final message = ''.obs;
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  Future<void> _processing = Future<void>.value();

  bool get hasConfiguredProducts => _ids.any((id) => id.isNotEmpty);

  @override
  void onInit() {
    super.onInit();
    _subscription = _store.purchaseStream.listen(
      (purchases) {
        _processing = _processing.then((_) => _handlePurchases(purchases)).catchError((Object _) {
          busy.value = false;
          message.value = 'donationError';
        });
      },
      onError: (Object error) {
        busy.value = false;
        message.value = 'donationError';
      },
    );
    unawaited(loadProducts());
  }

  Future<void> loadProducts() async {
    if (loading.value) return;
    loading.value = true;
    message.value = '';
    try {
      if (!hasConfiguredProducts) {
        message.value = 'donationNotConfigured';
        return;
      }
      for (final id in _ids.where((id) => id.isNotEmpty)) {
        if (await repository.setting('donated:$id') == '1') {
          purchasedIds.add(id);
        }
      }
      if (!await _store.isAvailable()) {
        message.value = 'donationStoreUnavailable';
        return;
      }
      final response = await _store.queryProductDetails(
        _ids.where((id) => id.isNotEmpty).toSet(),
      );
      products.assignAll(response.productDetails);
      if (response.error != null) {
        message.value = 'donationError';
      } else if (response.notFoundIDs.isNotEmpty && products.isEmpty) {
        message.value = 'donationProductsNotFound';
      }
    } catch (_) {
      message.value = 'donationStoreUnavailable';
    } finally {
      loading.value = false;
    }
  }

  Future<void> donate(ProductDetails product) async {
    if (busy.value || !_ids.contains(product.id) ||
        purchasedIds.contains(product.id) || pendingIds.contains(product.id)) return;
    busy.value = true;
    message.value = '';
    try {
      final started = await _store.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
      );
      if (!started) {
        message.value = 'donationError';
        busy.value = false;
      } else if (busy.value) {
        // 일부 스토어는 대기 이벤트를 늦게 전송한다.
        pendingIds.add(product.id);
        message.value = 'donationPending';
      }
    } catch (_) {
      busy.value = false;
      pendingIds.remove(product.id);
      message.value = 'donationError';
    } finally {
      busy.value = false;
    }
  }

  Future<void> restore() async {
    if (busy.value || !hasConfiguredProducts) return;
    busy.value = true;
    message.value = '';
    try {
      await _store.restorePurchases();
      message.value = 'donationRestoreStarted';
    } catch (_) {
      message.value = 'donationError';
    } finally {
      busy.value = false;
    }
  }

  Future<void> _handlePurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      final id = purchase.productID;
      if (!_ids.contains(id)) continue;
      if (purchase.status == PurchaseStatus.pending) {
        pendingIds.add(id);
        message.value = 'donationPending';
        continue;
      }
      pendingIds.remove(id);
      try {
        if (purchase.pendingCompletePurchase) {
          await _store.completePurchase(purchase);
        }
        switch (purchase.status) {
          case PurchaseStatus.purchased:
          case PurchaseStatus.restored:
            // 기능 권한에는 사용하지 않는다. 스토어에서 완료된 후원 기록만 기억한다.
            await repository.setSetting('donated:$id', '1');
            purchasedIds.add(id);
            message.value = 'donationThankYou';
          case PurchaseStatus.canceled:
            message.value = 'donationCanceled';
          case PurchaseStatus.error:
            message.value = 'donationError';
          case PurchaseStatus.pending:
            break;
        }
      } catch (_) {
        message.value = 'donationError';
        // 승인/완료 호출이 실패하면 다음 스토어 이벤트에서 다시 처리한다.
      } finally {
        pendingIds.remove(id);
      }
    }
    busy.value = false;
  }

  @override
  void onClose() {
    _subscription?.cancel();
    super.onClose();
  }

  @visibleForTesting
  static List<String> get configuredProductIds => _ids;
}
