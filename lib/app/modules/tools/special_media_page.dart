import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../data/models/media_record.dart';
import '../../widgets/media_thumbnail.dart';
import '../../widgets/clean_ui.dart';
import '../home/controllers/library_controller.dart';
import '../swipe/views/preview_page.dart';
import '../swipe/views/swipe_page.dart';

/// 명시적으로 요청한 현재 사진 메타데이터만 100개씩 읽는다. 원본 다운로드 없음.
class SpecialMediaPage extends StatefulWidget {
  const SpecialMediaPage({super.key});
  @override
  State<SpecialMediaPage> createState()=>_SpecialMediaPageState();
}

class _SpecialMediaPageState extends State<SpecialMediaPage> with WidgetsBindingObserver {
  final c=Get.find<LibraryController>();
  final groups=<String,List<MediaRecord>>{};
  final bursts=<String,List<MediaRecord>>{};
  int offset=0, generation=0;
  bool running=false, more=true;
  late Worker worker;
  bool get allowed=>c.ready.value && c.permission.value.hasAccess && !c.busy.value && !c.deleting.value;

  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    worker=ever(c.revision,(_){
      generation++;
      if(mounted) setState((){running=false;offset=0;more=true;groups.clear();bursts.clear();});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state!=AppLifecycleState.resumed && running) stop();
  }

  void stop(){
    generation++;
    if(mounted) setState(()=>running=false);
  }

  @override
  void dispose(){
    generation++;
    worker.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> load() async {
    if(!allowed || running || !more) return;
    final token=++generation;
    final rev=c.revision.value;
    setState(()=>running=true);
    try{
      final rows=await c.records(type:1,offset:offset,limit:100);
      if(!mounted || token!=generation || !allowed) return;
      final byId={for(final item in rows)item.id:item};
      final values=await const MethodChannel('swipe_clean/device').invokeListMethod<dynamic>(
        'specialMedia',{'ids':byId.keys.toList()});
      if(!mounted || token!=generation || rev!=c.revision.value || !allowed) return;
      if(values==null) throw StateError('unsupported');
      setState((){
        for(final raw in values){
          if(raw is! Map) continue;
          final item=byId[raw['id']];
          final kinds=raw['kinds'];
          if(item==null || kinds is! List) continue;
          for(final kind in kinds.whereType<String>().where((k)=>['live','raw','burst'].contains(k))){
            groups.putIfAbsent(kind,()=>[]).add(item);
          }
          final burst=raw['burst'];
          if(burst is String && burst.isNotEmpty) bursts.putIfAbsent(burst,()=>[]).add(item);
        }
        offset+=rows.length;
        more=rows.length==100;
      });
    }catch(_){
      if(mounted && token==generation) Get.snackbar('appName'.tr,'loadError'.tr);
    }finally{
      if(mounted && token==generation) setState(()=>running=false);
    }
  }

  Future<void> review(List<MediaRecord> items,String title) async {
    if(!allowed || running) return;
    final ids=items.where((item)=>item.state==ReviewState.unreviewed).take(500).map((item)=>item.id).toList();
    if(ids.isEmpty){Get.snackbar('appName'.tr,'routineNoItems'.tr);return;}
    await Get.to(()=>SwipePage(type:1,ids:ids,title:title));
  }

  Widget section(String title,List<MediaRecord> items)=>ExpansionTile(
    title:Text('$title · ${items.length}'),
    children:[
      TextButton(onPressed:running||!allowed?null:()=>review(items,title),child:Text('selectForReview'.tr)),
      for(final item in items.take(100)) ListTile(
        leading:SizedBox(width:56,height:56,child:MediaThumbnail(item.id)),
        title:Text(MaterialLocalizations.of(context).formatCompactDate(item.created)),
        subtitle:Text(item.state.name.tr),
        onTap:running||!allowed?null:()=>Get.to(()=>PreviewPage(item.id))),
    ],
  );

  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text('specialMedia'.tr)),
    body:SafeArea(child:Obx((){
      if(!c.permission.value.hasAccess) return CleanEmptyState(icon:Icons.lock_outline,title:'permission'.tr);
      if(!c.ready.value || c.busy.value || c.deleting.value) return const Center(child:CircularProgressIndicator());
      return ListView(padding:UiSpace.page,children:[
        Text((Platform.isIOS?'specialMediaIosNotice':'specialMediaAndroidNotice').tr),
        const SizedBox(height:UiSpace.md),
        FilledButton(onPressed:running?stop:allowed&&more?load:null,
          child:Text((running?'cancel':offset==0?'start':'more').tr)),
        const SizedBox(height:UiSpace.md),
        Text("${'smartScanned'.tr}: $offset"),
        if(running) const LinearProgressIndicator(),
        for(final kind in ['live','raw','burst'])
          if(groups[kind]?.isNotEmpty==true) section(('special_$kind').tr,groups[kind]!),
        for(final group in bursts.values.where((items)=>items.length>1))
          section('special_burst'.tr,group),
        if(!more && groups.isEmpty) Center(child:Text('empty'.tr)),
      ]);
    })),
  );
}
