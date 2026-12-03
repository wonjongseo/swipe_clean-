import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../core/services/platform/support_service.dart';

class SupportPage extends StatefulWidget {
  const SupportPage({super.key});

  @override
  State<SupportPage> createState() => _SupportPageState();
}

class _SupportPageState extends State<SupportPage> {
  bool _opening = false;
  String? _fallback;

  Future<void> _copy(String value) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('supportCopied'.tr)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('supportCopyFailed'.tr)),
      );
    }
  }

  Future<void> _open({required bool bug}) async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _fallback = null;
    });
    final subject = 'SwipeClean - ${(bug ? 'supportBug' : 'supportInquiry').tr}';
    final template = (bug ? 'supportBugTemplate' : 'supportInquiryTemplate').tr;
    final diagnostics = await SupportService.diagnostics();
    if (!mounted) return;
    final body = SupportService.draft(template, diagnostics);
    final opened = await SupportService.open(subject: subject, body: body);
    if (!mounted) return;
    setState(() {
      _opening = false;
      if (!opened) _fallback = '$subject\n\n$body';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('supportTitle'.tr)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text('supportSubtitle'.tr,
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Text('supportPrivacy'.tr),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _opening ? null : () => _open(bug: true),
              icon: const Icon(Icons.bug_report_outlined),
              label: Text('supportBug'.tr),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _opening ? null : () => _open(bug: false),
              icon: const Icon(Icons.mail_outline),
              label: Text('supportInquiry'.tr),
            ),
            if (_opening) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 20),
            const SelectableText(SupportService.address),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _copy(SupportService.address),
                icon: const Icon(Icons.copy),
                label: Text('supportCopyAddress'.tr),
              ),
            ),
            if (_fallback != null) ...[
              const SizedBox(height: 12),
              Text('supportOpenFailed'.tr),
              const SizedBox(height: 8),
              SelectableText(_fallback!),
              OutlinedButton.icon(
                onPressed: () => _copy(_fallback!),
                icon: const Icon(Icons.copy),
                label: Text('supportCopyDraft'.tr),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
