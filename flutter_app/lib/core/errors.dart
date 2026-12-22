import 'dart:async';
import 'dart:io' show SocketException;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'strings.dart';

/// Backend/database failure identified by a stable code that maps to a translated message.
class AppError implements Exception {
  const AppError(this.code, {this.data = const {}});
  final String code;
  final Map<String, dynamic> data;
  @override
  String toString() => 'AppError($code)';
}

bool isOffline(Object e) =>
    e is SocketException || e is TimeoutException || e is http.ClientException || e is AuthRetryableFetchException || (e is AppError && e.code == 'offline');

/// Stable error key ("err_...") for any exception. Never exposes raw server text to the reader.
String errorKey(Object e) {
  if (isOffline(e)) return 'err_offline';
  if (e is AppError) return Strings.has('err_${e.code}') ? 'err_${e.code}' : 'err_generic';
  if (e is AuthException) {
    final k = 'err_auth_${e.code}';
    if (Strings.has(k)) return k;
    return e is AuthWeakPasswordException ? 'err_auth_weak_password' : 'err_auth';
  }
  if (e is PostgrestException) {
    for (final code in const ['book_locked_after_submission', 'chapter_required', 'file_required', 'cannot_review_own_work', 'cannot_change_own_status', 'cannot_remove_own_admin', 'not_awaiting_review', 'not_an_admin_grant', 'invalid_text']) {
      if (e.message.contains(code)) return 'err_$code';
    }
    if (e.code == '23505') return 'err_duplicate';
    if (e.code == '42501' || e.code == 'PGRST301' || e.code == 'PGRST303') return 'err_forbidden';
  }
  if (e is StorageException) return 'err_upload';
  return 'err_generic';
}
