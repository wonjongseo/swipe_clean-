import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:swipe_clean/app/core/services/purchase/donation_service.dart';

const _id = 'swipeclean.support.small';

class _FakeStore implements DonationStore {
  final updates = StreamController<List<PurchaseDetails>>.broadcast();
  final product = ProductDetails(
    id: _id,
    title: 'Coffee',
    description: 'Support the developer',
    price: '¥150',
    rawPrice: 150,
    currencyCode: 'JPY',
  );
  List<PurchaseDetails>? snapshot;
  bool failFinish = false;
  bool failRecovery = false;
  bool available = true;
  bool starts = true;
  int buys = 0;
  int finishes = 0;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => updates.stream;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<ProductDetailsResponse> queryProducts(Set<String> ids) async =>
      ProductDetailsResponse(productDetails: [product], notFoundIDs: []);

  @override
  Future<bool> buy(ProductDetails product) async {
    buys++;
    return starts;
  }

  @override
  Future<void> finish(PurchaseDetails purchase) async {
    if (failFinish) throw StateError('test finish failure');
    finishes++;
    snapshot?.removeWhere((item) => item.purchaseID == purchase.purchaseID);
  }

  @override
  Future<List<PurchaseDetails>?> unfinishedPurchases() async {
    if (failRecovery) throw StateError('test query failure');
    return snapshot?.toList();
  }

  void emit(PurchaseDetails purchase) => updates.add([purchase]);
}

PurchaseDetails _event(
  PurchaseStatus status,
  String transaction, {
  String productId = _id,
}) => PurchaseDetails(
  purchaseID: transaction,
  productID: productId,
  verificationData: PurchaseVerificationData(
    localVerificationData: '',
    serverVerificationData: transaction,
    source: 'test',
  ),
  transactionDate: null,
  status: status,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeStore store;
  late DonationService service;

  Future<void> start() async {
    service = DonationService(store: store, productIds: const [_id]);
    service.onInit();
    await pumpEventQueue();
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    store = _FakeStore();
  });

  tearDown(() async {
    service.onClose();
    await store.updates.close();
    debugDefaultTargetPlatformOverride = null;
  });

  test('동일 상품은 결제 완료 후 새 거래로 반복 후원할 수 있다', () async {
    await start();
    expect(service.products.single.price, '¥150');
    await service.donate(store.product);
    await service.donate(store.product);
    expect(store.buys, 1);
    expect(service.busy.value, isTrue);
    expect(service.message.value, isNot('donationThankYou'));
    final first = _event(PurchaseStatus.purchased, 'first');
    store.emit(first);
    await pumpEventQueue();
    expect(service.message.value, 'donationThankYou');
    expect(service.canDonate(store.product), isTrue);
    expect(store.finishes, 1);
    store.emit(first);
    await pumpEventQueue();
    expect(store.finishes, 1);
    await service.donate(store.product);
    store.emit(_event(PurchaseStatus.purchased, 'second'));
    await pumpEventQueue();
    expect(store.buys, 2);
    expect(store.finishes, 2);
    expect(service.canDonate(store.product), isTrue);
  });

  test('상품 ID가 없는 Android 결제 취소도 구매 잠금을 해제한다', () async {
    await start();
    await service.donate(store.product);
    store.emit(_event(PurchaseStatus.canceled, '', productId: ''));
    await pumpEventQueue();
    expect(service.message.value, 'donationCanceled');
    expect(service.canDonate(store.product), isTrue);
    expect(store.finishes, 0);
  });

  test('대기 거래는 소비하지 않고 승인 후에만 후원 성공을 표시한다', () async {
    await start();
    await service.donate(store.product);
    store.emit(_event(PurchaseStatus.pending, 'pending'));
    await pumpEventQueue();
    expect(service.pendingIds.contains(_id), isTrue);
    expect(service.canDonate(store.product), isFalse);
    expect(store.finishes, 0);
    expect(service.message.value, 'donationPending');
    store.emit(_event(PurchaseStatus.purchased, 'pending'));
    await pumpEventQueue();
    expect(store.finishes, 1);
    expect(service.canDonate(store.product), isTrue);
    expect(service.message.value, 'donationThankYou');
  });

  test('시작 시 미소비 거래를 재처리하고 같은 거래의 중복 통지를 무시한다', () async {
    final purchase = _event(PurchaseStatus.purchased, 'old');
    store.snapshot = [purchase];
    await start();
    expect(store.finishes, 1);
    expect(store.snapshot, isEmpty);
    expect(service.canDonate(store.product), isTrue);
    store.emit(purchase);
    await pumpEventQueue();
    expect(store.finishes, 1);
  });

  test('소비 실패 동안 재결제를 막고 수동 확인 성공 후에만 해제한다', () async {
    await start();
    await service.donate(store.product);
    final purchase = _event(PurchaseStatus.purchased, 'retry');
    store.snapshot = [purchase];
    store.failFinish = true;
    store.emit(purchase);
    await pumpEventQueue();
    expect(service.message.value, 'donationFinishPending');
    expect(service.canDonate(store.product), isFalse);
    expect(store.finishes, 0);
    store.failFinish = false;
    await service.recoverPending();
    expect(store.finishes, 1);
    expect(service.message.value, 'donationThankYou');
    expect(service.canDonate(store.product), isTrue);
  });

  test('미완료 조회 실패 또는 구매 시작 실패에서 성공을 표시하지 않는다', () async {
    store.failRecovery = true;
    await start();
    expect(service.recoveryFailed.value, isTrue);
    expect(service.canDonate(store.product), isFalse);
    expect(service.message.value, 'donationRecoveryError');
    store.failRecovery = false;
    await service.loadProducts();
    expect(service.canDonate(store.product), isTrue);
    store.starts = false;
    await service.donate(store.product);
    expect(service.message.value, 'donationError');
    expect(service.canDonate(store.product), isTrue);
  });

  test('스토어에 연결되지 않으면 결제가 불가능하다', () async {
    store.available = false;
    await start();
    expect(service.products, isEmpty);
    expect(service.message.value, 'donationStoreUnavailable');
    expect(service.canDonate(store.product), isFalse);
  });

  test('복원 및 다른 상품의 구매는 신규 후원 성공이 아니다', () async {
    await start();
    store.emit(_event(PurchaseStatus.purchased, 'other', productId: 'other'));
    await pumpEventQueue();
    expect(store.finishes, 0);
    store.emit(_event(PurchaseStatus.restored, 'restore'));
    await pumpEventQueue();
    expect(service.message.value, isNot('donationThankYou'));
  });
}
