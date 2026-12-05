import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/theme/ui_spacing.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import '../../core/services/media/jpeg_copy.dart';
import '../../core/services/analysis/local_analysis_service.dart';
import '../home/controllers/library_controller.dart';

class MediaCopyPage extends StatefulWidget {
  const MediaCopyPage(this.id,{required this.isVideo,super.key});
  final String id;
  final bool isVideo;
  @override
  State<MediaCopyPage> createState()=>_MediaCopyPageState();
}

class _MediaCopyPageState extends State<MediaCopyPage> with WidgetsBindingObserver {
  static const channel=MethodChannel('swipe_clean/device');
  final c=Get.find<LibraryController>();
  bool preparing=false,saving=false,privacy=false,saved=false;
  int quality=80,edge=1920,height=720,generation=0;
  int originalBytes=0,outputBytes=0;
  Uint8List? jpeg;
  String? videoPath;
  VideoPlayerController? player;

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); }

  bool get allowed => c.ready.value && c.permission.value.hasAccess &&
      !c.busy.value && !c.deleting.value &&
      (!Get.isRegistered<LocalAnalysisService>() || !Get.find<LocalAnalysisService>().running.value);

  Future<void> _release(String path) async {
    try { await channel.invokeMethod<void>('releaseVideoCopy',{'path':path}); } catch (_) {}
  }

  Future<void> _clear() async {
    final old=player, path=videoPath;
    player=null; videoPath=null; jpeg=null;
    originalBytes=0;outputBytes=0;saved=false;
    await old?.dispose();
    if (path!=null) await _release(path);
  }

  Future<void> _cancel() async {
    generation++;
    try { await channel.invokeMethod<void>('cancelVideoCopy'); } catch (_) {}
    await _clear();
    if (mounted) setState(()=>preparing=false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state!=AppLifecycleState.resumed && preparing) unawaited(_cancel());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    generation++;
    if(preparing) {
      unawaited(channel.invokeMethod<void>('cancelVideoCopy').catchError((Object _){}));
    }
    if(!saving) unawaited(_clear());
    super.dispose();
  }

  Future<void> prepare() async {
    if (!allowed || preparing || saving) return;
    final token=++generation;
    setState(()=>preparing=true);
    try {
      await _clear();
      final permission=await PhotoManager.getPermissionState(requestOption:const PermissionRequestOption());
      if(!permission.hasAccess || !mounted || generation!=token) return;
      if(widget.isVideo) {
        final result=await channel.invokeMapMethod<String,Object?>('prepareVideoCopy',{'id':widget.id,'height':height});
        final path=result?['path'] as String?;
        if(path==null) throw StateError('unsupported or not smaller');
        if(!mounted || generation!=token || !allowed) { await _release(path); return; }
        videoPath=path;
        originalBytes=result!['originalBytes'] as int;
        outputBytes=result['outputBytes'] as int;
        if(outputBytes<=0 || outputBytes>=originalBytes || await File(path).length()!=outputBytes) throw StateError('size');
        final controller=VideoPlayerController.file(File(path));
        try { await controller.initialize(); }
        catch (_) { await controller.dispose(); rethrow; }
        if(!mounted || generation!=token || !allowed) {
          await controller.dispose();
          await _release(path);
          return;
        }
        player=controller;
      } else {
        final source=await channel.invokeMethod<Uint8List>('copyJpegSource',{'id':widget.id});
        if(source==null) throw StateError('unsupported');
        if(!mounted || generation!=token || !allowed) return;
        final result=await compute(makeJpegCopy, <String,Object>{'bytes':source,'edge':edge,'quality':quality});
        if(result==null || (!privacy && result.length>=source.length)) throw StateError('unsupported or not smaller');
        if(!mounted || generation!=token || !allowed) return;
        jpeg=result;originalBytes=source.length;outputBytes=result.length;
      }
    } catch (_) {
      if(generation==token) {
        await _clear();
        if(mounted) Get.snackbar('appName'.tr,'copyUnavailable'.tr);
      }
    } finally {
      if(mounted && generation==token) setState(()=>preparing=false);
    }
  }

  Future<void> save() async {
    if(!allowed || preparing || saving || saved || outputBytes<=0) return;
    final image=jpeg,path=videoPath;
    if(image==null && path==null) return;
    setState(()=>saving=true);
    try {
      final permission=await PhotoManager.getPermissionState(requestOption:const PermissionRequestOption());
      if(!permission.hasAccess) throw StateError('permission');
      final name='SwipeClean_${DateTime.now().millisecondsSinceEpoch}';
      final asset=image!=null
          ? await PhotoManager.editor.saveImage(image,filename:'$name.jpg')
          : await PhotoManager.editor.saveVideo(File(path!),title:'$name.mp4');
      if(asset.id.isEmpty || asset.id==widget.id) throw StateError('unexpected result');
      // 저장 ID를 받은 뒤에는 검증 실패여도 재저장 버튼을 열지 않는다.
      if(mounted) setState(()=>saved=true);
      AssetEntity? verified;
      try {
        final fresh=await AssetEntity.fromId(asset.id);
        if(fresh!=null && fresh.type==(widget.isVideo?AssetType.video:AssetType.image) && fresh.width>0 && fresh.height>0 &&
            (!widget.isVideo || fresh.duration>0) && await fresh.isLocallyAvailable()) {
          final file=await fresh.originFile;
          if(file!=null && await file.length()==outputBytes) verified=fresh;
        }
      } catch (_) { /* OS 저장은 성공했으나 사본 검증 불가 */ }
      if(mounted) {
        setState(()=>saved=true);
        Get.snackbar('appName'.tr,(verified==null?'copySavedUnverified':'copySaved').tr);
      }
      unawaited(c.sync());
    } catch (_) {
      if(mounted) Get.snackbar('appName'.tr, 'copySaveFailed'.tr);
    } finally {
      if(mounted) {
        setState(()=>saving=false);
      } else {
        await _clear();
      }
    }
  }

  Future<void> share() async {
    final bytes=jpeg;
    if(bytes==null || !isMetadataFreeJpeg(bytes) || saving || preparing || !allowed) return;
    try {
      final ok=await channel.invokeMethod<bool>('shareJpegCopy',{'bytes':bytes}) ?? false;
      if(!ok && mounted) Get.snackbar('appName'.tr, 'shareFailed'.tr);
    } catch (_) { if(mounted) Get.snackbar('appName'.tr, 'shareFailed'.tr); }
  }

  @override
  Widget build(BuildContext context)=>PopScope(
    canPop:!saving,
    child:Scaffold(appBar:AppBar(title:Text('copyTitle'.tr)),
      body:SafeArea(child:Obx((){
        final enabled=allowed && !preparing && !saving;
        return ListView(padding:UiSpace.page,children:[
          Text((widget.isVideo?'videoCopyNotice':'photoCopyNotice').tr),
          const SizedBox(height: UiSpace.md),
          if(widget.isVideo) Wrap(spacing: UiSpace.sm,children:[
            for(final v in [720,1080]) ChoiceChip(label:Text('${v}p'),selected:height==v,
              onSelected:enabled?(_)=>setState(()=>height=v):null),
          ]) else ...[
            SwitchListTile(title:Text('privacyCopy'.tr),value:privacy,
              onChanged:enabled?(v)=>setState(()=>privacy=v):null),
            Wrap(spacing: UiSpace.sm,children:[
              for(final v in [1280,1920,4096]) ChoiceChip(label:Text('$v px'),selected:edge==v,
                onSelected:enabled?(_)=>setState(()=>edge=v):null),
            ]),
            Text("${'copyQuality'.tr}: $quality%"),
            Slider(value:quality.toDouble(),min:40,max:95,divisions:11,
              onChanged:enabled?(v)=>setState(()=>quality=v.round()):null),
          ],
          FilledButton.icon(onPressed:preparing?_cancel:enabled?prepare:null,
            icon:Icon(preparing?Icons.stop:Icons.compress),label:Text((preparing?'cancel':'copyPrepare').tr)),
          if(preparing || saving) const LinearProgressIndicator(),
          if(jpeg!=null) Image.memory(jpeg!,fit:BoxFit.contain,cacheWidth:1200),
          if(player!=null) ...[
            AspectRatio(aspectRatio:player!.value.aspectRatio,child:VideoPlayer(player!)),
            ValueListenableBuilder<VideoPlayerValue>(valueListenable:player!,builder:(context,value,_)=>
              IconButton(onPressed:()=>value.isPlaying?player!.pause():player!.play(),
                icon:Icon(value.isPlaying?Icons.pause:Icons.play_arrow))),
          ],
          if(outputBytes>0) ...[
            Text("${'copyOriginal'.tr}: ${(originalBytes/1000000).toStringAsFixed(2)} MB"),
            Text("${'copyResult'.tr}: ${(outputBytes/1000000).toStringAsFixed(2)} MB"),
            if(originalBytes>outputBytes)
              Text("${'copyDifference'.tr}: ${((originalBytes-outputBytes)/1000000).toStringAsFixed(2)} MB"),
            FilledButton(onPressed:enabled&&!saved?save:null,child:Text((saved?'copySaved':'copySave').tr)),
            if(jpeg!=null) OutlinedButton.icon(onPressed:enabled?share:null,icon:const Icon(Icons.share_outlined),
              label:Text('privacyShare'.tr)),
          ],
        ]);
      })),
    ),
  );
}
