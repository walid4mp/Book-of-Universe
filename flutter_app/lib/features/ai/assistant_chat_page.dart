import 'package:flutter/material.dart';
import 'ai_service.dart';

class AssistantChatPage extends StatefulWidget {
  const AssistantChatPage({super.key});
  @override State<AssistantChatPage> createState() => _AssistantChatPageState();
}

class _AssistantChatPageState extends State<AssistantChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _service = AiService();
  final List<Map<String, String>> _messages = [];
  bool _busy = false;
  String? _error;

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() { _messages.add({'role':'user','content':text}); _input.clear(); _busy = true; _error = null; });
    try {
      final prior = _messages.length > 1 ? _messages.sublist(0, _messages.length - 1) : <Map<String,String>>[];
      final history = prior.skip(prior.length > 8 ? prior.length - 8 : 0).toList();
      final answer = await _service.chat(text, history);
      if (mounted) setState(() => _messages.add({'role':'assistant','content':answer}));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ',''));
    } finally {
      if (mounted) { setState(() => _busy = false); WidgetsBinding.instance.addPostFrameCallback((_) { if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut); }); }
    }
  }

  @override void dispose() { _input.dispose(); _scroll.dispose(); super.dispose(); }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('WHSTO AI'), actions: [IconButton(tooltip:'محادثة جديدة', onPressed: _busy ? null : () => setState(() { _messages.clear(); _error = null; }), icon: const Icon(Icons.refresh))]),
    body: SafeArea(child: Column(children: [
      Container(width: double.infinity, padding: const EdgeInsets.all(14), color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Text('اسأل عن مكتبة الكون وتطبيقات WHSTO، اطلب المساعدة التقنية أو صحّح نصوصك. لا ترسل كلمات المرور أو رموز التحقق.', textAlign: TextAlign.center)),
      Expanded(child: _messages.isEmpty ? const Center(child: Padding(padding: EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.auto_awesome, size: 54), SizedBox(height:12), Text('مرحباً! أنا WHSTO AI', style: TextStyle(fontSize:22,fontWeight:FontWeight.bold)), SizedBox(height:8), Text('أعرف معلومات المشروع الموثقة، وأساعدك في الأسئلة العامة والكتابة والتدقيق.', textAlign: TextAlign.center)]))) : ListView.builder(controller:_scroll, padding: const EdgeInsets.all(14), itemCount:_messages.length, itemBuilder:(context,index) { final m = _messages[index]; final mine = m['role'] == 'user'; return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(margin: const EdgeInsets.symmetric(vertical:6), padding: const EdgeInsets.all(13), constraints: const BoxConstraints(maxWidth: 340), decoration: BoxDecoration(color: mine ? Theme.of(context).colorScheme.primaryContainer : Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(16)), child: SelectableText(m['content'] ?? ''))); })),
      if (_busy) const Padding(padding: EdgeInsets.all(8), child: Row(mainAxisAlignment:MainAxisAlignment.center, children:[SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)), SizedBox(width:10), Text('WHSTO AI يفكر...')])),
      if (_error != null) Padding(padding: const EdgeInsets.symmetric(horizontal:12), child: Text(_error!, style: const TextStyle(color:Colors.red))),
      Padding(padding: const EdgeInsets.fromLTRB(12,8,12,12), child: Row(children:[Expanded(child: TextField(controller:_input, minLines:1,maxLines:5, textInputAction:TextInputAction.newline, decoration: const InputDecoration(hintText:'اكتب سؤالك هنا...', border:OutlineInputBorder(), isDense:true), onSubmitted: (_) => _send())), const SizedBox(width:8), IconButton.filled(onPressed:_busy ? null : _send, icon:const Icon(Icons.send))]))
    ])),
  );
}
