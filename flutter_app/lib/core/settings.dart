import 'dart:ui' show PlatformDispatcher;
import 'package:shared_preferences/shared_preferences.dart';
import 'ui.dart';

enum ReaderTheme { paper, sepia, night }

/// Device-local preferences: language, theme and reading comfort.
class AppSettings extends ChangeNotifier {
  AppSettings(this._p);
  final SharedPreferences _p;
  static const languages = {'ar': 'العربية', 'fr': 'Français', 'en': 'English'};

  Locale get locale {
    final saved = _p.getString('lang');
    if (saved != null) return Locale(saved);
    final device = PlatformDispatcher.instance.locale.languageCode;
    return Locale(languages.containsKey(device) ? device : 'ar');
  }

  String get lang => locale.languageCode;
  bool get languageChosen => _p.containsKey('lang');
  set lang(String v) => _set(() => _p.setString('lang', v));

  ThemeMode get themeMode => ThemeMode.values.asNameMap()[_p.getString('theme')] ?? ThemeMode.system;
  set themeMode(ThemeMode v) => _set(() => _p.setString('theme', v.name));

  double get fontSize => _p.getDouble('r_size') ?? 20;
  set fontSize(double v) => _set(() => _p.setDouble('r_size', v.clamp(14, 36).toDouble()));
  double get lineHeight => _p.getDouble('r_line') ?? 1.9;
  set lineHeight(double v) => _set(() => _p.setDouble('r_line', v.clamp(1.4, 2.6).toDouble()));
  double get margin => _p.getDouble('r_margin') ?? 24;
  set margin(double v) => _set(() => _p.setDouble('r_margin', v.clamp(8, 72).toDouble()));
  bool get serif => _p.getBool('r_serif') ?? true;
  set serif(bool v) => _set(() => _p.setBool('r_serif', v));
  ReaderTheme? get readerTheme => ReaderTheme.values.asNameMap()[_p.getString('r_theme')];
  set readerTheme(ReaderTheme? v) => _set(() => v == null ? _p.remove('r_theme') : _p.setString('r_theme', v.name));

  void _set(Future<bool> Function() write) {
    write();
    notifyListeners();
  }
}
