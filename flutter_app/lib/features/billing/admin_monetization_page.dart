import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/app_config.dart';

class AdminMonetizationPage extends StatefulWidget { const AdminMonetizationPage({super.key}); @override State<AdminMonetizationPage> createState() => _AdminMonetizationPageState(); }
class _AdminMonetizationPageState extends State<AdminMonetizationPage> {
  Map<String, dynamic> _settings = {}; bool _busy = true; bool _saving = false; String? _error;
  Map<String, String> get _headers => {'content-type': 'application/json', 'authorization': 'Bearer ${Supabase.instance.client.auth.currentSession?.accessToken ?? ''}'};
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { try { final r = await http.get(Uri.parse('${AppConfig.backendUrl}/admin/monetization/settings'), headers: _headers); final d = jsonDecode(r.body) as Map<String, dynamic>; if (r.statusCode != 200) throw Exception(r.statusCode == 403 ? 'هذه الصفحة للمدير فقط.' : 'تعذر تحميل الإعدادات.'); if (mounted) setState(() { _settings = Map<String, dynamic>.from(d['settings'] as Map? ?? {}); _busy = false; }); } catch (e) { if (mounted) setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _busy = false; }); } }
  Future<void> _save(String key, dynamic value) async { setState(() { _saving = true; _error = null; }); try { final r = await http.patch(Uri.parse('${AppConfig.backendUrl}/admin/monetization/settings'), headers: _headers, body: jsonEncode({key: value})); final d = jsonDecode(r.body) as Map<String, dynamic>; if (r.statusCode != 200) throw Exception(d['error']?.toString() ?? 'تعذر الحفظ.'); if (mounted) setState(() => _settings = Map<String, dynamic>.from(d['settings'] as Map? ?? _settings)); } catch (e) { if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', '')); } finally { if (mounted) setState(() => _saving = false); } }
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('إدارة الاشتراكات والإعلانات')), body: _busy ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(16), children: [if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: Colors.red))), if (_settings.isEmpty) const Text('لا توجد إعدادات متاحة أو لا تملك صلاحية المدير.') else ...[
    SwitchListTile(title: const Text('تفعيل الإعلانات'), subtitle: const Text('المشتركون الذين لديهم إزالة إعلانات لا تظهر لهم الإعلانات.'), value: _settings['ads_enabled'] == true, onChanged: _saving ? null : (v) => _save('ads_enabled', v)),
    SwitchListTile(title: const Text('إعلانات الشريط'), value: _settings['banner_ads_enabled'] == true, onChanged: _saving ? null : (v) => _save('banner_ads_enabled', v)),
    SwitchListTile(title: const Text('إعداد الإعلانات البينية'), subtitle: const Text('إعداد محفوظ؛ موضع عرض الإعلان داخل التطبيق لم يُنفّذ بعد.'), value: _settings['interstitial_ads_enabled'] == true, onChanged: _saving ? null : (v) => _save('interstitial_ads_enabled', v)),
    SwitchListTile(title: const Text('إعداد الإعلانات بمكافأة (لاحقاً)'), value: _settings['rewarded_ads_enabled'] == true, onChanged: _saving ? null : (v) => _save('rewarded_ads_enabled', v)),
    const Divider(),
    ListTile(title: const Text('عدد طلبات AI المجانية يومياً'), subtitle: Text('${_settings['free_ai_daily_limit'] ?? 10} طلبات'), trailing: const Icon(Icons.edit), onTap: _saving ? null : () => _editNumber('free_ai_daily_limit', 0, 1000)),
    ListTile(title: const Text('تكرار الإعلان البيني'), subtitle: Text('كل ${_settings['interstitial_frequency'] ?? 8} عمليات تقريباً'), trailing: const Icon(Icons.edit), onTap: _saving ? null : () => _editNumber('interstitial_frequency', 3, 100)),
    if (_saving) const LinearProgressIndicator(),
    const Padding(padding: EdgeInsets.only(top: 12), child: Text('تعديل أسعار الاشتراك ومعرّفات المنتجات يتم من Google Play Console، وليس من هذه الشاشة. لا تفعّل الإعلانات قبل ضبط معرّفات AdMob الفعلية.', style: TextStyle(color: Colors.grey))),
  ] ]));
  Future<void> _editNumber(String key, int min, int max) async { final controller = TextEditingController(text: '${_settings[key] ?? min}'); final value = await showDialog<int>(context: context, builder: (context) => AlertDialog(title: Text(key == 'free_ai_daily_limit' ? 'حد AI المجاني' : 'تكرار الإعلان'), content: TextField(controller: controller, keyboardType: TextInputType.number, decoration: InputDecoration(helperText: 'من $min إلى $max')), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')), FilledButton(onPressed: () { final n = int.tryParse(controller.text); if (n != null && n >= min && n <= max) Navigator.pop(context, n); }, child: const Text('حفظ'))])); if (value != null) await _save(key, value); }
}
