import 'package:flutter/material.dart';
import '../api.dart';
import '../theme.dart';
import '../widgets.dart';
import '../localization.dart';
import 'office/office_widgets.dart' show box, confirm, showFormSheet;

class PollsScreen extends StatefulWidget {
 const PollsScreen({super.key, required this.membership});
 final Membership membership;
 @override State<PollsScreen> createState()=>_PollsScreenState();
}
class _PollsScreenState extends State<PollsScreen>{
 bool loading=true; List<dynamic> items=[]; String? error;
 bool get canManage=>['society_admin','committee_member'].contains(widget.membership.role);
 @override void initState(){super.initState();load();}
 Future<void> load() async {
  if(!mounted)return;
  setState(()=>loading=true);
  try{final r=jsonMap(await Api.instance.get('/society/polls')); if(mounted)setState(() { items=jsonItems(r); error=null; loading=false; });}
  catch(e){if(mounted)setState(() { error=friendlyError(e); loading=false; });}
 }
 Future<void> createPoll() async {
  final title=TextEditingController(), desc=TextEditingController();
  final opts=[TextEditingController(text:'Yes'),TextEditingController(text:'No')];
  try {
  DateTime end=DateTime.now().add(const Duration(days:7));
  final ok=await showFormSheet<bool>(context,title:tr(context, 'Create poll'),builder:(ctx,setSheet)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   TextField(controller:title,maxLength:180,decoration:box(tr(context, 'Poll question'),hint:tr(context, 'e.g. Should we install CCTV?'))),
   TextField(controller:desc,maxLines:2,decoration:box(tr(context, 'Description (optional)'))),
   const SizedBox(height:12),
   for(var i=0;i<opts.length;i++) Padding(padding:const EdgeInsets.only(bottom:8),child:TextField(controller:opts[i],decoration:box('${tr(context, 'Option')} ${i+1}'))),
   OutlinedButton.icon(onPressed:()=>setSheet(()=>opts.add(TextEditingController())),icon:const Icon(Icons.add),label:Text(tr(ctx, 'Add option'))),
   OutlinedButton.icon(onPressed:()async{final now=DateTime.now();final d=await showDatePicker(context:ctx,initialDate:end,firstDate:now,lastDate:DateTime(now.year+2));if(d!=null&&ctx.mounted)setSheet(()=>end=DateTime(d.year,d.month,d.day,23,59));},icon:const Icon(Icons.event),label:Text('${tr(ctx, 'Voting closes:')} ${end.day}/${end.month}/${end.year}')),
   const SizedBox(height:12),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(tr(ctx, 'Publish poll'))),
  ]));
  if(ok!=true||!mounted)return;
  final options=opts.map((e)=>e.text.trim()).where((e)=>e.isNotEmpty).toList();
  if(title.text.trim().isEmpty||options.length<2){showMessage(context,tr(context, 'Enter a question and at least two options'));return;}
  await attempt(context,()=>Api.instance.post('/society/polls',{'title':title.text.trim(),'description':desc.text.trim(),'options':options,'endsAt':end.toUtc().toIso8601String()}),success:tr(context, 'Poll published.'));
  load();
  } finally {
    disposeLater([title, desc, ...opts]);
  }
 }
 Future<void> vote(Map p,String optionId) async {
  final yes=await confirm(context,tr(context, 'Submit your vote?'),body:tr(context, 'You can vote only once per flat. Your choice cannot be changed.'));
  if(!yes||!mounted)return;
  await attempt(context,()=>Api.instance.post('/society/polls/${p['pollId']}/vote',{'optionId':optionId}),success:tr(context, 'Your vote has been recorded.'));
  load();
 }
 Future<void> cancel(Map p) async {
  if(!await confirm(context,tr(context, 'Close this poll?'),body:jsonText(p['title'])))return;
  if(!mounted)return;
  await attempt(context,()=>Api.instance.patch('/society/polls/${p['pollId']}/cancel'),success:tr(context, 'Poll closed.'));
  load();
 }
 @override Widget build(BuildContext context){
  return Scaffold(
   floatingActionButton:canManage?FloatingActionButton.extended(heroTag:'poll-create',onPressed:createPoll,icon:const Icon(Icons.add),label:Text(tr(context, 'Create poll'))):null,
   body:RefreshIndicator(onRefresh:load,child:loading?const Center(child:CircularProgressIndicator()):error!=null?ListView(children:[ErrorRetry(message:error!,onRetry:load)]):items.isEmpty?ListView(children:[const SizedBox(height:90),Center(child:Text(tr(context, 'No polls yet.')))]):ListView.builder(itemCount:items.length,itemBuilder:(ctx,i){
    final p=Map<String,dynamic>.from(items[i] as Map), options=p['options'] is List ? (p['options'] as List).whereType<Map>().toList() : const <Map>[];
    final open=p['isOpen']==true, voted=p['hasVoted']==true, results=p['resultsVisible']==true;
    return Card(margin:const EdgeInsets.fromLTRB(12,8,12,0),child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Row(children:[Expanded(child:Text('${p['title'] ?? ''}',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:17))),Text(results?tr(ctx, 'Closed'):open?tr(ctx, 'Open'):tr(ctx, 'Upcoming'),style:TextStyle(color:results?textMuted:open?statusOkInk:statusWaitInk))]),
     if(!results&&p['endsAt']!=null)Padding(padding:const EdgeInsets.only(top:4),child:Text('${tr(ctx, 'Voting closes:')} ${shortDate(jsonText(p['endsAt']))}',style:Theme.of(ctx).textTheme.bodySmall)),
     if('${p['description'] ?? ''}'.isNotEmpty)Padding(padding:const EdgeInsets.only(top:6),child:Text('${p['description']}')),
     const SizedBox(height:8),
     for(final raw in options) Builder(builder:(context){
      final o=raw, count=o['votes'];
      final label='${o['label'] ?? ''}', optionId='${o['optionId'] ?? ''}';
      return Padding(padding:const EdgeInsets.symmetric(vertical:3),child:results
       ? Row(children:[Expanded(child:Text(label)),Text('${count??0} ${tr(context, 'votes')}')])
       : p['canVote']==true ? RadioGroup<String>(groupValue:null,onChanged:(v){if(v!=null&&v.isNotEmpty)vote(p,v);},child:RadioListTile<String>(dense:true,contentPadding:EdgeInsets.zero,title:Text(label),value:optionId))
       : voted ? Padding(padding:const EdgeInsets.symmetric(vertical:7),child:o['optionId']==p['myOptionId']
         // The flat's own choice, so they can see what they voted.
         ? Row(children:[const Icon(Icons.check_circle,color:Colors.green,size:20),const SizedBox(width:8),Expanded(child:Text(label,style:const TextStyle(fontWeight:FontWeight.bold)))])
         : Text(label)) : ListTile(dense:true,title:Text(label),subtitle:Text(open?tr(context, 'Voting unavailable'):tr(context, 'Results will appear after voting closes'))));
     }),
     if(canManage&&open)Align(alignment:Alignment.centerRight,child:TextButton(onPressed:()=>cancel(p),child:Text(tr(ctx, 'Close poll')))),
     if(voted&&!results)Text(tr(ctx, 'Thank you. Your flat has voted.'),style:const TextStyle(color:statusOkInk)),
    ])));
   })),
  );
 }
}
