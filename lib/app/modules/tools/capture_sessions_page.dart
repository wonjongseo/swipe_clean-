import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../data/models/media_record.dart';
import '../../data/repositories/smart_tools_repository.dart';
import '../../widgets/media_thumbnail.dart';
import '../../widgets/clean_ui.dart';
import '../home/controllers/library_controller.dart';
import '../swipe/views/swipe_page.dart';

class CaptureSessionsPage extends StatefulWidget {
  const CaptureSessionsPage({super.key});
  @override
  State<CaptureSessionsPage> createState()=>_CaptureSessionsPageState();
}
class _CaptureSessionsPageState extends State<CaptureSessionsPage> {
  final c=Get.find<LibraryController>();
  late final tools=SmartToolsRepository(c.repository);
  int type=1,offset=0;
  late Future<List<List<MediaRecord>>> future;
  late Worker worker;
  @override
  void initState(){
    super.initState();
    future=tools.captureSessions();
    worker=ever(c.revision, (_) { if (mounted) load(nextOffset:0); });
  }
  @override
  void dispose(){worker.dispose();super.dispose();}
  void load({int? nextType,int? nextOffset}){
    setState((){
      type=nextType??type;offset=nextOffset??offset;
      future=tools.captureSessions(type:type,offset:offset);
    });
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text('captureSessions'.tr)),
    body:Obx((){
      if(!c.permission.value.hasAccess) return CleanEmptyState(icon:Icons.lock_outline,title:'permission'.tr);
      if(!c.ready.value || c.busy.value || c.deleting.value) return const Center(child:CircularProgressIndicator());
      return SafeArea(child:Column(children:[
        Padding(padding:UiSpace.sectionHeader,child:Text('captureSessionsNotice'.tr)),
        SegmentedButton<int>(segments:[
          ButtonSegment(value:1,label:Text('photos'.tr)),
          ButtonSegment(value:2,label:Text('videos'.tr)),
        ],selected:{type},onSelectionChanged:(values)=>load(nextType:values.first,nextOffset:0)),
        const SizedBox(height: UiSpace.md),
        Expanded(child:FutureBuilder<List<List<MediaRecord>>>(future:future,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done) return const Center(child:CircularProgressIndicator());
          if(snapshot.hasError) return Center(child:TextButton(onPressed:()=>load(),child:Text('retry'.tr)));
          final groups=snapshot.data??[];
          final count=groups.fold<int>(0,(sum,g)=>sum+g.length);
          return ListView(padding:UiSpace.sectionBody,children:[
            for(final group in groups) ...[CleanPanel(padding:EdgeInsets.zero,child:ListTile(
              leading:SizedBox(width:56,height:56,child:MediaThumbnail(group.first.id)),
              title:Text(MaterialLocalizations.of(context).formatCompactDate(group.last.created)),
              subtitle:Text("${TimeOfDay.fromDateTime(group.last.created).format(context)} – ${TimeOfDay.fromDateTime(group.first.created).format(context)} · ${group.length}"),
              onTap:() async {
                await Get.to(()=>SwipePage(type:type,ids:group.map((item)=>item.id).toList(),title:'captureSessions'.tr));
                if(mounted) load(nextOffset:0);
              })),const SizedBox(height:UiSpace.md)],
            if(groups.isEmpty) Center(child:Text('empty'.tr)),
            if(offset>0) TextButton(onPressed:()=>load(nextOffset:offset-500),child:Text('reviewPrevious'.tr)),
            if(count==500) TextButton(onPressed:()=>load(nextOffset:offset+500),child:Text('more'.tr)),
          ]);
        })),
      ]));
    }),
  );
}
