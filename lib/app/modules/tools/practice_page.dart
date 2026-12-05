import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../widgets/clean_ui.dart';
import '../swipe/widgets/swipe_gesture_card.dart';

/// 시스템 사진 권한과 DB를 사용하지 않는 연습 전용 카드.
class PracticePage extends StatefulWidget {
  const PracticePage({super.key});

  @override
  State<PracticePage> createState() => _PracticePageState();
}

class _PracticePageState extends State<PracticePage> {
  int index = 0;
  final decisions = <bool>[];
  int target = 500;
  bool confirmed = false;
  bool dragging = false;
  static const icons = [Icons.landscape, Icons.wb_sunny, Icons.local_florist];

  void advance(bool remove) {
    if (index < icons.length) setState(() { decisions.add(remove); index++; });
  }

  void reset() => setState(() { index=0; decisions.clear(); confirmed=false; });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('practiceTitle'.tr)),
    body: SafeArea(child: Padding(padding: UiSpace.page,
      child: Column(children: [
        Text('practiceNotice'.tr),
        const SizedBox(height: UiSpace.lg),
        Expanded(child: index == icons.length
          ? ListView(children:[
              Text('practiceGoalNotice'.tr),
              Wrap(spacing: UiSpace.sm, runSpacing: UiSpace.sm, children:[
                for(final mb in [500,1000,5000]) ChoiceChip(label:Text('$mb MB'),
                  selected:target==mb,onSelected:confirmed?null:(_)=>setState(()=>target=mb)),
              ]),
              Text("${'goalSelected'.tr}: ${decisions.where((d)=>d).length*200} / $target MB"),
              const SizedBox(height: UiSpace.sm),
              LinearProgressIndicator(value:(decisions.where((d)=>d).length*200/target).clamp(0,1).toDouble()),
              const SizedBox(height:12),
              Text("${'pending'.tr}: ${decisions.where((d)=>d).length}"),
              Text('practiceConfirmNotice'.tr),
              FilledButton(onPressed:confirmed||!decisions.contains(true)?null:() async {
                final yes=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
                  title:Text('practiceTitle'.tr),content:Text('practiceConfirmNotice'.tr),
                  actions:[
                    TextButton(onPressed:()=>Navigator.pop(context,false),child:Text('cancel'.tr)),
                    TextButton(onPressed:()=>Navigator.pop(context,true),child:Text('confirm'.tr)),
                  ]));
                if(mounted && yes==true) setState(()=>confirmed=true);
              },child:Text('confirm'.tr)),
              if(confirmed) Text('practiceDone'.tr),
            ])
          : SwipeGestureCard(
              key: ValueKey(index),
              enabled: !confirmed,
              onDecision: (action) async {
                if (action != SwipeAction.favorite) {
                  advance(action == SwipeAction.pendingDeletion);
                }
              },
              onInteractionChanged: (active) {
                if (mounted && dragging != active) setState(() => dragging = active);
              },
              onTap: () {},
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icons[index], size: 100),
              ),
            )),
        const SizedBox(height: UiSpace.md),
        Text('$index / ${icons.length}'),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: !dragging && index < icons.length ? ()=>advance(true) : null,
            child: Text('trash'.tr))),
          const SizedBox(width: UiSpace.md),
          Expanded(child: FilledButton(onPressed: !dragging && index < icons.length ? ()=>advance(false) : null,
            child: Text('keep'.tr))),
        ]),
        TextButton(onPressed: dragging || index == 0 || confirmed ? null : () => setState(() {index--;decisions.removeLast();}),
          child: Text('undo'.tr)),
        if (index == icons.length) TextButton(onPressed: reset,
          child: Text('retry'.tr)),
      ]),
    )),
  );
}
