import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// 시스템 사진 권한과 DB를 사용하지 않는 연습 전용 카드.
class PracticePage extends StatefulWidget {
  const PracticePage({super.key});

  @override
  State<PracticePage> createState() => _PracticePageState();
}

class _PracticePageState extends State<PracticePage> {
  int index = 0;
  Offset start = Offset.zero;
  Offset end = Offset.zero;
  static const icons = [Icons.landscape, Icons.wb_sunny, Icons.local_florist];

  void advance() {
    if (index < icons.length) setState(() => index++);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('practiceTitle'.tr)),
    body: SafeArea(child: Padding(padding: const EdgeInsets.all(20),
      child: Column(children: [
        Text('practiceNotice'.tr),
        const SizedBox(height: 16),
        Expanded(child: index == icons.length
          ? Center(child: Text('practiceDone'.tr))
          : LayoutBuilder(builder: (context, constraints) => GestureDetector(
              onPanStart: (d) { start = d.localPosition; end = start; },
              onPanUpdate: (d) => end = d.localPosition,
              onPanEnd: (_) {
                if ((end.dx - start.dx).abs() >= 10 &&
                    (end.dx - constraints.maxWidth / 2).abs() >= 1) {
                  advance();
                }
              },
              child: Container(width: double.infinity,
                decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(16)),
                child: Icon(icons[index], size: 100)),
            ))),
        const SizedBox(height: 12),
        Text('$index / ${icons.length}'),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: index < icons.length ? advance : null,
            child: Text('trash'.tr))),
          const SizedBox(width: 12),
          Expanded(child: FilledButton(onPressed: index < icons.length ? advance : null,
            child: Text('keep'.tr))),
        ]),
        TextButton(onPressed: index == 0 ? null : () => setState(() => index--),
          child: Text('undo'.tr)),
        if (index == icons.length) TextButton(onPressed: () => setState(() => index = 0),
          child: Text('retry'.tr)),
      ]),
    )),
  );
}
