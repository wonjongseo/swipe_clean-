import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

/// 후원은 기능 잠금 해제 없이 일회성 비소모성 상품으로 처리합니다.
class DonationService extends GetxService {
  static const _ids = <String>[
    String.fromEnvironment('DONATION_SMALL_ID'),
    String.fromEnvironment('DONATION_MEDIUM_ID'),
    String.fromEnvironment('DONATION_LARGE_ID'),
  ];

  final InAppPurchase _store = InAppPurchase.instance;
  final products = <ProductDetails>[].obs;
  final purchasedIds = <String>{}.obs;
  final busy = false.obs;
  final message = ''.obs;
  StreamSubscription<List<PurchaseDetails>>? _subscription;

  bool get hasConfiguredProducts => _ids.any((id) => id.isNotEmpty);

  @override
  void onInit() {
    super.onInit();
    _subscription = _store.purchaseStream.listen(
      _handlePurchases,
      onError: (Object error) => message.value = 'donationError',
    );
    unawaited(loadProducts());
  }

  Future<void> loadProducts() async {
    if (!hasConfiguredProducts) {
      message.value = 'donationNotConfigured';
      return;
    }
    try {
      if (!await _store.isAvailable()) {
        message.value = 'donationStoreUnavailable';
        return;
      }
      final response = await _store.queryProductDetails(
        _ids.where((id) => id.isNotEmpty).toSet(),
      );
      products.assignAll(response.productDetails);
      if (response.error != null) message.value = 'donationError';
      if (response.notFoundIDs.isNotEmpty && products.isEmpty) {
        message.value = 'donationProductsNotFound';
      }
    } catch (_) {
      message.value = 'donationStoreUnavailable';
    }
  }

  Future<void> donate(ProductDetails product) async {
    if (busy.value) return;
    busy.value = true;
    message.value = '';
    try {
      await _store.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
      );
    } catch (_) {
      busy.value = false;
      message.value = 'donationError';
    }
  }

  Future<void> restore() async {
    message.value = '';
    try {
      await _store.restorePurchases();
      message.value = 'donationRestoreStarted';
    } catch (_) {
      message.value = 'donationError';
    }
  }

  Future<void> _handlePurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (_ids.contains(purchase.productID) &&
          (purchase.status == PurchaseStatus.purchased ||
              purchase.status == PurchaseStatus.restored)) {
        purchasedIds.add(purchase.productID);
        message.value = 'donationThankYou';
      } else if (purchase.status == PurchaseStatus.error) {
        message.value = 'donationError';
      }
      if (purchase.pendingCompletePurchase) {
        await _store.completePurchase(purchase);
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
