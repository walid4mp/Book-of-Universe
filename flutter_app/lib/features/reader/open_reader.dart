import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import 'pdf_reader.dart';
import 'text_reader.dart';

Future<void> openReader(BuildContext context, Book book, {String? chapterId}) async {
  await push(context, book.isPdf ? PdfReader(book: book) : TextReader(book: book, chapterId: chapterId));
}
