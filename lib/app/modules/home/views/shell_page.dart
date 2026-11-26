import 'package:flutter/material.dart';
import '../../analysis/analysis_page.dart';
import '../../statistics/statistics_page.dart';
import '../../donation/donation_page.dart';
import '../../../core/services/analysis/local_analysis_service.dart';
import '../../../core/services/ads/reward_service.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../controllers/library_controller.dart';
import '../../swipe/views/swipe_page.dart';
import '../../trash/views/trash_page.dart';
import '../../../widgets/media_thumbnail.dart';

class ShellPage extends StatefulWidget {
  const ShellPage({super.key});
  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> {
  int index = 0;
  @override
  Widget build(BuildContext context) {
    final c = Get.find<LibraryController>();
    final labels = ['home', 'clean', 'trash', 'settings'];
    return Scaffold(
      appBar: AppBar(
        title: Text(index == 0 ? 'SwipeClean' : labels[index].tr),
        actions: [
          IconButton(
            onPressed: () => c.sync(),
            icon: const Icon(Icons.refresh),
            tooltip: 'retry'.tr,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Obx(
              () => c.busy.value
                  ? Column(
                      children: [
                        const LinearProgressIndicator(),
                        Text('${'loading'.tr} · ${c.indexed.value}'),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
            Obx(
              () => c.error.value.isEmpty
                  ? const SizedBox.shrink()
                  : ListTile(
                      title: Text(c.error.value.tr),
                      trailing: TextButton(
                        onPressed: () => c.sync(),
                        child: Text('retry'.tr),
                      ),
                    ),
            ),
            Expanded(
              child: Obx(() {
                final access = c.permission.value.hasAccess;
                if (index != 3 && !access) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.photo_library_outlined, size: 80),
                          const SizedBox(height: 24),
                          Text('permission'.tr, textAlign: TextAlign.center),
                          const SizedBox(height: 24),
                          FilledButton(
                            onPressed: () => c.sync(request: true),
                            child: Text('access'.tr),
                          ),
                          TextButton(
                            onPressed: () => PhotoManager.openSetting(),
                            child: Text('manage'.tr),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return [
                  const HomePage(),
                  const CleanPage(),
                  const TrashPage(),
                  const SettingsPage(),
                ][index];
              }),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BannerAdSlot(),
          NavigationBar(
            selectedIndex: index,
            onDestinationSelected: (v) => setState(() => index = v),
            destinations: [
              for (var i = 0; i < 4; i++)
                NavigationDestination(
                  icon: Icon(
                    [
                      Icons.home_outlined,
                      Icons.layers_outlined,
                      Icons.delete_outline,
                      Icons.settings_outlined,
                    ][i],
                  ),
                  label: labels[i].tr,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});
  @override
  Widget build(BuildContext context) {
    final c = Get.find<LibraryController>();
    return Obx(() {
      c.revision.value;
      return FutureBuilder<Map<String, Object?>>(
        future: c.stats(),
        builder: (context, s) {
          final data = s.data ?? {};
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (c.permission.value == PermissionState.limited)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.lock_outline),
                    title: Text('limited'.tr),
                    onTap: () => PhotoManager.presentLimited(),
                  ),
                ),
              Card.filled(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'storage'.tr,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '${formatBytes(c.storage['free'] as num?)} ${'available'.tr} / ${formatBytes(c.storage['total'] as num?)}',
                      ),
                      if (c.storage['total'] != null)
                        LinearProgressIndicator(
                          value:
                              (1 -
                                      (c.storage['free'] as num) /
                                          (c.storage['total'] as num))
                                  .clamp(0, 1)
                                  .toDouble(),
                        ),
                    ],
                  ),
                ),
              ),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final key in [
                    'photos',
                    'videos',
                    'kept',
                    'remaining',
                    'pending',
                  ])
                    SizedBox(
                      width: 150,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text((key == 'kept' ? 'keep' : key).tr),
                              Text(
                                '${data[key] ?? 0}',
                                style: Theme.of(
                                  context,
                                ).textTheme.headlineMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              if (Get.isRegistered<LocalAnalysisService>())
                Card.filled(
                  child: ListTile(
                    leading: const Icon(Icons.auto_awesome),
                    title: Text('analysis'.tr),
                    subtitle: Text('analysisSummary'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Get.to(() => const AnalysisPage()),
                  ),
                ),
              TextButton.icon(
                onPressed: () async {
                  final month = await c.repository.setting('lastMonth');
                  final type =
                      int.tryParse(
                        await c.repository.setting('lastType') ?? '',
                      ) ??
                      1;
                  Get.to(
                    () => SwipePage(
                      month: month == null || month.isEmpty ? null : month,
                      type: type,
                    ),
                  );
                },
                icon: const Icon(Icons.history),
                label: Text('resumeSession'.tr),
              ),
              FilledButton.icon(
                onPressed: () => Get.to(() => const MediaStartPage()),
                icon: const Icon(Icons.swipe),
                label: Text('start'.tr),
              ),
              const SizedBox(height: 24),
              Text('history'.tr, style: Theme.of(context).textTheme.titleLarge),
              FutureBuilder<List<Map<String, Object?>>>(
                future: c.repository.db.query(
                  'cleanup_history',
                  orderBy: 'created DESC',
                  limit: 10,
                ),
                builder: (context, h) {
                  if (h.data?.isEmpty ?? true) {
                    return ListTile(title: Text('noHistory'.tr));
                  }
                  return Column(
                    children: [
                      for (final row in h.data!)
                        ListTile(
                          leading: const Icon(Icons.check_circle_outline),
                          title: Text(
                            DateTime.fromMillisecondsSinceEpoch(
                              row['created'] as int,
                            ).toLocal().toString().split('.').first,
                          ),
                          subtitle: Text(formatBytes(row['bytes'] as num?)),
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      );
    });
  }
}

class MediaStartPage extends StatelessWidget {
  const MediaStartPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('start'.tr)),
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'chooseMedia'.tr,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => Get.to(() => const SwipePage(type: 1)),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text('photos'.tr),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () => Get.to(() => const SwipePage(type: 2)),
                  icon: const Icon(Icons.video_library_outlined),
                  label: Text('videos'.tr),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class CleanPage extends StatefulWidget {
  const CleanPage({super.key});
  @override
  State<CleanPage> createState() => _CleanPageState();
}

class _CleanPageState extends State<CleanPage> {
  String? year;
  int mediaType = 1;
  @override
  Widget build(BuildContext context) {
    final c = Get.find<LibraryController>();
    return Obx(() {
      c.revision.value;
      return FutureBuilder<List<Map<String, Object?>>>(
        future: c.months(type: mediaType),
        builder: (context, s) {
          final rows = s.data ?? [];
          final years = rows
              .map((r) => (r['month'] as String).substring(0, 4))
              .toSet()
              .toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SegmentedButton<int>(
                segments: [
                  ButtonSegment(
                    value: 1,
                    label: Text('photos'.tr),
                    icon: const Icon(Icons.photo_outlined),
                  ),
                  ButtonSegment(
                    value: 2,
                    label: Text('videos'.tr),
                    icon: const Icon(Icons.videocam_outlined),
                  ),
                ],
                selected: {mediaType},
                onSelectionChanged: (values) => setState(() {
                  mediaType = values.first;
                  year = null;
                }),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.collections),
                title: Text(mediaType == 1 ? 'photos'.tr : 'videos'.tr),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Get.to(() => SwipePage(type: mediaType)),
              ),
              DropdownButton<String>(
                value: years.contains(year) ? year : null,
                hint: Text('year'.tr),
                isExpanded: true,
                items: [
                  DropdownMenuItem(value: null, child: Text('all'.tr)),
                  ...years.map(
                    (y) => DropdownMenuItem(value: y, child: Text(y)),
                  ),
                ],
                onChanged: (v) => setState(() => year = v),
              ),
              for (final r in rows.where(
                (r) => year == null || (r['month'] as String).startsWith(year!),
              ))
                Card(
                  child: ListTile(
                    leading: SizedBox(
                      width: 56,
                      height: 56,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: MediaThumbnail(r['cover'] as String),
                      ),
                    ),
                    title: Text(r['month'] as String),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${r['reviewed']} / ${r['total']}'),
                        LinearProgressIndicator(
                          value: (r['reviewed'] as num) / (r['total'] as num),
                        ),
                      ],
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Get.to(
                      () => SwipePage(
                        month: r['month'] as String,
                        type: mediaType,
                      ),
                    ),
                  ),
                ),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('empty'.tr),
                ),
              ExpansionTile(
                title: Text(
                  mediaType == 1 ? 'photoAlbums'.tr : 'videoAlbums'.tr,
                ),
                children: [
                  for (final album in c.albums)
                    ListTile(
                      title: Text(album.name),
                      onTap: () =>
                          Get.to(() => AlbumPage(album, type: mediaType)),
                    ),
                ],
              ),
            ],
          );
        },
      );
    });
  }
}

class AlbumPage extends StatefulWidget {
  const AlbumPage(this.album, {super.key, this.type = 1});
  final AssetPathEntity album;
  final int type;
  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> {
  final assets = <AssetEntity>[];
  bool more = true;
  bool busy = false;
  int page = 0;
  int total = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final batch = await widget.album.getAssetListPaged(page: page, size: 200);
      final filtered = batch
          .where(
            (asset) => widget.type == 1
                ? asset.type == AssetType.image
                : asset.type == AssetType.video,
          )
          .toList();
      if (mounted) {
        setState(() {
          assets.addAll(filtered);
          page++;
          more = batch.length == 200;
        });
      }
    } catch (_) {
      Get.snackbar('SwipeClean', 'loadError'.tr);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.album.name)),
    body: Column(
      children: [
        Text('${assets.length} ${'loaded'.tr}'),
        FilledButton(
          onPressed: assets.isEmpty
              ? null
              : () => Get.to(
                  () => SwipePage(
                    ids: assets.map((a) => a.id).toList(),
                    title: widget.album.name,
                    type: widget.type,
                  ),
                ),
          child: Text('start'.tr),
        ),
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 150,
            ),
            itemCount: assets.length,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.all(3),
              child: MediaThumbnail(assets[i].id),
            ),
          ),
        ),
        if (more)
          TextButton(onPressed: busy ? null : load, child: Text('more'.tr)),
      ],
    ),
  );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final c = Get.find<LibraryController>();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          title: Text('language'.tr),
          trailing: DropdownButton<String>(
            value: ['ko', 'ja', 'en'].contains(Get.locale?.languageCode)
                ? Get.locale!.languageCode
                : 'en',
            items: const [
              DropdownMenuItem(value: 'ko', child: Text('한국어')),
              DropdownMenuItem(value: 'ja', child: Text('日本語')),
              DropdownMenuItem(value: 'en', child: Text('English')),
            ],
            onChanged: (v) async {
              if (v != null) {
                await c.repository.setSetting('language', v);
                Get.updateLocale(Locale(v));
              }
            },
          ),
        ),
        ListTile(
          title: Text('theme'.tr),
          trailing: DropdownButton<ThemeMode>(
            value: Get.find<ThemePreferences>().mode.value,
            items: ThemeMode.values
                .map((t) => DropdownMenuItem(value: t, child: Text(t.name.tr)))
                .toList(),
            onChanged: (v) async {
              if (v != null) {
                await c.repository.setSetting('theme', v.name);
                Get.find<ThemePreferences>().mode.value = v;
                Get.changeThemeMode(v);
              }
            },
          ),
        ),
        ListTile(
          leading: const Icon(Icons.photo_library_outlined),
          title: Text('manage'.tr),
          onTap: () => PhotoManager.openSetting(),
        ),
        if (c.permission.value == PermissionState.limited)
          ListTile(
            title: Text('limited'.tr),
            onTap: () => PhotoManager.presentLimited(),
          ),
        if (Get.isRegistered<LocalAnalysisService>())
          ListTile(
            leading: const Icon(Icons.auto_awesome),
            title: Text('analysis'.tr),
            onTap: () => Get.to(() => const AnalysisPage()),
          ),
        ListTile(
          title: Text('statistics'.tr),
          onTap: () => Get.to(() => const StatisticsPage()),
        ),
        ListTile(
          leading: const Icon(Icons.volunteer_activism_outlined),
          title: Text('donationTitle'.tr),
          subtitle: Text('donationShortDescription'.tr),
          onTap: () => Get.to(() => const DonationPage()),
        ),
        ListTile(
          title: Text('adPrivacy'.tr),
          onTap: () => Get.find<BannerAdService>().privacyOptions(),
        ),
        ListTile(
          title: Text('terms'.tr),
          onTap: () => Get.dialog(
            AlertDialog(
              title: Text('terms'.tr),
              content: Text('termsText'.tr),
              actions: [
                TextButton(
                  onPressed: () => Get.back(),
                  child: Text('confirm'.tr),
                ),
              ],
            ),
          ),
        ),
        ListTile(
          title: Text('cache'.tr),
          onTap: () async {
            if (Get.isRegistered<LocalAnalysisService>()) {
              await Get.find<LocalAnalysisService>().clearCache();
            }
            await c.repository.db.delete('media_analysis');
            Get.snackbar('SwipeClean', 'saved'.tr);
          },
        ),
        ListTile(
          title: Text('reset'.tr),
          onTap: () async {
            final yes = await Get.dialog<bool>(
              AlertDialog(
                title: Text('reset'.tr),
                content: Text('resetWarning'.tr),
                actions: [
                  TextButton(
                    onPressed: () => Get.back(result: false),
                    child: Text('cancel'.tr),
                  ),
                  TextButton(
                    onPressed: () => Get.back(result: true),
                    child: Text('confirm'.tr),
                  ),
                ],
              ),
            );
            if (yes == true) {
              await c.repository.reset();
              c.revision.value++;
              Get.snackbar('SwipeClean', 'saved'.tr);
            }
          },
        ),
        ListTile(
          title: Text('privacy'.tr),
          onTap: () => Get.dialog(
            AlertDialog(
              title: Text('privacy'.tr),
              content: Text('privacyDetails'.tr),
              actions: [
                TextButton(
                  onPressed: () => Get.back(),
                  child: Text('confirm'.tr),
                ),
              ],
            ),
          ),
        ),
        ListTile(title: Text('version'.tr), trailing: const Text('1.1.0')),
      ],
    );
  }
}

class ThemePreferences extends GetxService {
  ThemePreferences(ThemeMode initial) : mode = initial.obs;
  final Rx<ThemeMode> mode;
}
