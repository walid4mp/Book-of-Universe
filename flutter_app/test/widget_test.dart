import 'package:flutter_test/flutter_test.dart';
import 'package:kawn_library/features/ai/ai_service.dart';
void main() { test('AI task catalogue includes reader and writer tools', () { expect(aiTasks.any((t) => t.id == 'proofread'), isTrue); expect(aiTasks.any((t) => t.id == 'reading_guide'), isTrue); expect(aiTasks.length, 16); }); }
