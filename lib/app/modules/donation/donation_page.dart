import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../core/services/purchase/donation_service.dart';

class DonationPage extends StatelessWidget {
  const DonationPage({super.key});

  @override
  Widget build(BuildContext context) {
    final service = Get.find<DonationService>();
    return Scaffold(
      appBar: AppBar(title: Text('donationTitle'.tr)),
      body: Obx(() {
        final products = service.products.toList()
          ..sort((a, b) => a.rawPrice.compareTo(b.rawPrice));
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Icon(Icons.volunteer_activism_outlined, size: 72),
            const SizedBox(height: 16),
            Text(
              'donationDescription'.tr,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 24),
            if (products.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text(_message(service.message.value))),
              ),
            for (final product in products)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.favorite_outline),
                  title: Text(product.title),
                  subtitle: Text(product.description),
                  trailing: Text(product.price),
                  onTap:
                      service.busy.value ||
                          service.purchasedIds.contains(product.id)
                      ? null
                      : () => service.donate(product),
                ),
              ),
            if (service.busy.value)
              const Center(child: CircularProgressIndicator()),
            if (service.message.value.isNotEmpty && products.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _message(service.message.value),
                  textAlign: TextAlign.center,
                ),
              ),
            TextButton(
              onPressed: service.busy.value ? null : service.restore,
              child: Text('donationRestore'.tr),
            ),
            const SizedBox(height: 12),
            Text(
              'donationDisclaimer'.tr,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
      }),
    );
  }

  String _message(String key) => key.tr;
}
