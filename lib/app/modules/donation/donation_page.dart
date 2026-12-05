import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/services/purchase/donation_service.dart';
import '../../widgets/clean_ui.dart';

class DonationPage extends StatelessWidget {
  const DonationPage({super.key});

  @override
  Widget build(BuildContext context) {
    final service = Get.find<DonationService>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text('donationTitle'.tr)),
      body: Obx(() {
        final products = service.products.toList()
          ..sort((a, b) => service.tierFor(a.id).compareTo(service.tierFor(b.id)));
        final message = service.message.value;
        final working = service.busy.value ||
            service.loading.value ||
            service.recovering.value;
        final pending = service.pendingIds.isNotEmpty;
        return ListView(
          padding: UiSpace.page,
          children: [
            CleanPanel(
              child: Column(
                children: [
                  const CleanIcon(Icons.volunteer_activism_outlined, size: 72),
                  const SizedBox(height: UiSpace.lg),
                  Text(
                    'donationHeadline'.tr,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: UiSpace.sm),
                  Text(
                    'donationDescription'.tr,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: UiSpace.xl),
            CleanSectionTitle('donationChoose'.tr),
            if (working)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: LinearProgressIndicator(),
              ),
            for (final product in products) ...[
              CleanPanel(
                padding: UiSpace.panel,
                onTap: service.canDonate(product)
                    ? () => service.donate(product)
                    : null,
                child: Row(
                  children: [
                    CleanIcon(switch (service.tierFor(product.id)) {
                      0 => Icons.coffee_outlined,
                      1 => Icons.favorite_outline,
                      _ => Icons.auto_awesome_outlined,
                    }),
                    const SizedBox(width: UiSpace.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(product.title, style: theme.textTheme.titleMedium),
                          const SizedBox(height: UiSpace.xs),
                          Text(
                            product.description,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: UiSpace.sm),
                    if (service.pendingIds.contains(product.id))
                      const Icon(Icons.schedule)
                    else
                      Text(
                        product.price,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: UiSpace.md),
            ],
            if (message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 12),
                child: CleanPanel(
                  child: Row(
                    children: [
                      Icon(
                        message == 'donationThankYou'
                            ? Icons.check_circle_outline
                            : Icons.info_outline,
                        color: colors.primary,
                      ),
                      const SizedBox(width: UiSpace.md),
                      Expanded(child: Text(message.tr)),
                    ],
                  ),
                ),
              ),
            if (pending || service.recoveryFailed.value)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: OutlinedButton.icon(
                  onPressed: working ? null : service.recoverPending,
                  icon: const Icon(Icons.refresh),
                  label: Text('donationCheckPending'.tr),
                ),
              ),
            if (products.isEmpty || message == 'donationError' || service.recoveryFailed.value)
              TextButton(
                onPressed: working ? null : service.loadProducts,
                child: Text('retry'.tr),
              ),
            const SizedBox(height: UiSpace.md),
            Text(
              'donationDisclaimer'.tr,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        );
      }),
    );
  }
}
