import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/app_config.dart';

class AiTask { final String id, title, description; final List<String> roles; const AiTask(this.id, this.title, this.description, this.roles); }
const aiTasks = <AiTask>[
 AiTask('proofread','التدقيق اللغوي','إملاء ونحو وترقيم',['writer','committee','admin']),
 AiTask('style','تحسين الأسلوب','اقتراحات تحافظ على صوت الكاتب',['writer','committee','admin']),
 AiTask('summarize','تلخيص النص','ملخص واضح وأفكار رئيسية',['reader','writer','committee','admin']),
 AiTask('characters','تحليل الشخصيات','الشخصيات والعلاقات والتطور',['writer','committee','admin']),
 AiTask('contradictions','كشف التناقضات','الأحداث والزمن واستمرارية القصة',['writer','committee','admin']),
 AiTask('plot','تقييم الحبكة','تقييم الحبكة والحوار والشخصيات',['writer','committee','admin']),
 AiTask('ideas','أفكار إبداعية','اتجاهات وعقد ونهايات محتملة',['writer','committee','admin']),
 AiTask('repetition','كشف التكرار','عبارات مكررة وبدائل',['writer','committee','admin']),
 AiTask('explain','اشرح لي','تبسيط فكرة أو مقطع للقارئ',['reader','writer','committee','admin']),
 AiTask('translate','الترجمة الأدبية','ترجمة أمينة للنص',['reader','writer','committee','admin']),
 AiTask('continue','تابع الكتابة','مسودة متابعة اختيارية للقصة',['writer','admin']),
 AiTask('outline','مخطط الفصول','بناء مخطط منظم للعمل',['writer','committee','admin']),
 AiTask('title','اقتراح العناوين','عشرة عناوين مع أسبابها',['writer','admin']),
 AiTask('synopsis','ملخص الغلاف','نبذة جذابة دون حرق النهاية',['writer','committee','admin']),
 AiTask('study_questions','أسئلة الفهم','أسئلة مع إجابات نموذجية',['reader','writer','committee','admin']),
 AiTask('reading_guide','دليل القراءة','موضوعات وشخصيات وأسئلة تأمل',['reader','writer','committee','admin']),
];

class AiService {
 Future<String> chat(String message, List<Map<String, String>> history) async {
  final session = Supabase.instance.client.auth.currentSession;
  if (session == null) throw Exception('يجب تسجيل الدخول أولاً.');
  final uri = Uri.parse('${AppConfig.backendUrl}/ai/assistant');
  final response = await http.post(uri,
    headers: {'Content-Type':'application/json','Authorization':'Bearer ${session.accessToken}'},
    body: jsonEncode({'message':message,'history':history}),
  ).timeout(const Duration(seconds: 90));
  final data = jsonDecode(response.body) as Map<String,dynamic>;
  if (response.statusCode != 200) throw Exception(_error(data['error']?.toString() ?? 'request_failed'));
  return '${data['result'] ?? ''}';
 }
 Future<String> run(String task, String text, {String language = 'ar'}) async {
  final session = Supabase.instance.client.auth.currentSession;
  if (session == null) throw Exception('يجب تسجيل الدخول أولاً.');
  final uri = Uri.parse('${AppConfig.backendUrl}/ai/$task');
  final response = await http.post(uri, headers: {'Content-Type':'application/json','Authorization':'Bearer ${session.accessToken}'}, body: jsonEncode({'text':text,'language':language})).timeout(const Duration(seconds: 90));
  final data = jsonDecode(response.body) as Map<String,dynamic>;
  if (response.statusCode != 200) throw Exception(_error(data['error']?.toString() ?? 'request_failed'));
  return '${data['result'] ?? ''}';
 }
 String _error(String code) => switch(code) {'unauthorized'=>'انتهت الجلسة؛ سجّل الدخول مجدداً.','forbidden'=>'هذه الأداة غير متاحة لدور حسابك.','rate_limited'=>'وصلت إلى حد الاستخدام المؤقت، حاول لاحقاً.','ai_quota_exceeded'=>'استهلكت حد الذكاء الاصطناعي في خطتك. يمكنك الترقية من صفحة الاشتراكات.','text_too_long'=>'النص أطول من الحد المسموح (30,000 حرف).','message_too_long'=>'الرسالة أطول من الحد المسموح (8,000 حرف).','message_required'=>'اكتب سؤالك أولاً.', 'invalid_history'=>'تعذر قراءة سياق المحادثة.',_=>'تعذر تنفيذ الطلب. تحقق من اتصال الخادم.'};
}
