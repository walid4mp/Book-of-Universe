import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';
import '../data/models.dart';
import 'errors.dart';
import 'session.dart';
import 'ui.dart';

export 'errors.dart' show errorKey, isOffline, AppError;

void toast(BuildContext c, String text) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Runs a user action; failures become a translated message. Returns true on success.
Future<bool> guard(BuildContext c, Future<void> Function() action, {String? success}) async {
  try {
    await action();
    if (success != null && c.mounted) toast(c, success);
    return true;
  } catch (e) {
    if (c.mounted) toast(c, c.t(errorKey(e)));
    return false;
  }
}

Future<bool> confirm(BuildContext c, {required String title, String? body, required String action, bool danger = false}) async =>
    await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(title: Text(title), content: body == null ? null : Text(body), actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(c.t('cancel'))),
        FilledButton(style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error, foregroundColor: Theme.of(c).colorScheme.onError) : null, onPressed: () => Navigator.pop(d, true), child: Text(action)),
      ]),
    ) ??
    false;

Future<T?> push<T>(BuildContext c, Widget page) => Navigator.of(c).push<T>(MaterialPageRoute(builder: (_) => page));

/// Button that shows progress and ignores repeat taps while its action runs.
class BusyButton extends StatefulWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.icon, this.outlined = false});
  final String label;
  final IconData? icon;
  final bool outlined;
  final Future<void> Function()? onPressed;
  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;
  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (_busy) const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) else if (widget.icon != null) Icon(widget.icon, size: 20),
      if (_busy || widget.icon != null) const SizedBox(width: 8),
      Flexible(child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
    ]);
    final action = _busy || widget.onPressed == null ? null : _run;
    return widget.outlined ? OutlinedButton(onPressed: action, child: child) : FilledButton(onPressed: action, child: child);
  }
}

class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height = 16, this.radius = 8});
  final double? width;
  final double height, radius;
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _c.stop() : _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return AnimatedBuilder(
        animation: _c, builder: (_, _) => Container(width: widget.width, height: widget.height, decoration: BoxDecoration(color: Color.lerp(s.surfaceContainer, s.surfaceContainerHighest, _c.value), borderRadius: BorderRadius.circular(widget.radius))));
  }
}

class ListSkeleton extends StatelessWidget {
  const ListSkeleton({super.key, this.count = 6});
  final int count;
  @override
  Widget build(BuildContext context) => Semantics(
      label: context.t('loading'),
      child: ListView.separated(
          padding: const EdgeInsets.all(Kawn.gap), physics: const NeverScrollableScrollPhysics(), shrinkWrap: true, itemCount: count, separatorBuilder: (_, _) => const SizedBox(height: 16),
          itemBuilder: (_, _) => const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Skeleton(width: 64, height: 92),
                SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(height: 6), Skeleton(height: 16), SizedBox(height: 10), Skeleton(width: 120, height: 12), SizedBox(height: 10), Skeleton(width: 80, height: 12)])),
              ])));
}

/// Empty, error and informational states share one layout: say what happened and offer the next step.
class StateMessage extends StatelessWidget {
  const StateMessage({super.key, required this.icon, required this.title, this.body, this.action, this.onAction});
  factory StateMessage.error(BuildContext c, Object e, VoidCallback retry) =>
      StateMessage(icon: isOffline(e) ? Icons.wifi_off_rounded : Icons.error_outline_rounded, title: c.t(errorKey(e)), action: c.t('retry'), onAction: retry);
  final IconData icon;
  final String title;
  final String? body, action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Center(
        child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 44, color: th.colorScheme.onSurfaceVariant),
                  const SizedBox(height: 14),
                  Text(title, style: th.textTheme.titleMedium, textAlign: TextAlign.center),
                  if (body != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(body!, style: th.textTheme.bodyMedium!.copyWith(color: th.colorScheme.onSurfaceVariant), textAlign: TextAlign.center)),
                  if (action != null) Padding(padding: const EdgeInsets.only(top: 18), child: FilledButton.tonal(onPressed: onAction, child: Text(action!))),
                ]))));
  }
}

/// Loads once, shows skeleton/error/content, and supports pull to refresh.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder, this.skeleton});
  final Future<T> Function() load;
  final Widget Function(BuildContext, T, Future<void> Function() reload) builder;
  final Widget? skeleton;
  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  T? _data;
  Object? _error;
  bool _has = false;
  int _run = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final run = ++_run;
    if (!_has && _error != null) setState(() => _error = null);
    try {
      final v = await widget.load();
      if (mounted && run == _run) {
        setState(() {
          _data = v;
          _has = true;
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted || run != _run) return;
      _has ? toast(context, context.t(errorKey(e))) : setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_has) return RefreshIndicator(onRefresh: _load, child: widget.builder(context, _data as T, _load));
    if (_error != null) return StateMessage.error(context, _error!, _load);
    return widget.skeleton ?? const ListSkeleton();
  }
}

/// Paginated list with infinite scroll. Give it a new key to restart with other criteria.
class PagedList<T> extends StatefulWidget {
  const PagedList({super.key, required this.load, required this.item, required this.empty, this.pageSize = 20, this.header, this.pairWhenWide = false});
  final Future<List<T>> Function(int offset) load;
  final Widget Function(BuildContext, T, VoidCallback reload) item;
  final Widget empty;
  final int pageSize;
  final Widget? header;

  /// Two items per row on tablets.
  final bool pairWhenWide;
  @override
  State<PagedList<T>> createState() => _PagedListState<T>();
}

class _PagedListState<T> extends State<PagedList<T>> {
  final _items = <T>[];
  bool _loading = false, _done = false;
  int _offset = 0, _run = 0;
  Object? _error;
  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<void> _more({bool reset = false}) async {
    if ((_loading || _done) && !reset) return;
    final run = reset ? ++_run : _run;
    if (reset) {
      _offset = 0;
      _done = false;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.load(_offset);
      if (!mounted || run != _run) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(page);
        _offset += widget.pageSize;
        _done = page.length < widget.pageSize;
        _loading = false;
      });
    } catch (e) {
      if (mounted && run == _run) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<void> _reload() => _more(reset: true);

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_items.isEmpty && _loading) {
      body = const ListSkeleton();
    } else if (_items.isEmpty) {
      final msg = _error != null ? StateMessage.error(context, _error!, _reload) : widget.empty;
      body = LayoutBuilder(builder: (_, c) => ListView(children: [SizedBox(height: math.max(c.maxHeight - 1, 260), child: msg)]));
    } else {
      body = NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < 500 && _error == null) _more();
            return false;
          },
          child: LayoutBuilder(builder: (_, box) {
            final per = widget.pairWhenWide && box.maxWidth >= 720 ? 2 : 1, rows = (_items.length + per - 1) ~/ per;
            return ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: rows + 1,
              itemBuilder: (c, i) {
                if (i < rows) {
                  if (per == 1) return widget.item(c, _items[i], _reload);
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [for (var k = i * per; k < (i + 1) * per; k++) Expanded(child: k < _items.length ? widget.item(c, _items[k], _reload) : const SizedBox())]);
                }
                if (_error != null) return Padding(padding: const EdgeInsets.all(12), child: Center(child: TextButton(onPressed: _more, child: Text('${c.t(errorKey(_error!))} ${c.t('retry')}'))));
                return _done ? const SizedBox(height: 24) : const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
              });
          }));
    }
    final list = RefreshIndicator(onRefresh: _reload, child: body);
    return widget.header == null ? list : Column(children: [widget.header!, Expanded(child: list)]);
  }
}

/// Title page drawn for books without artwork: orbits of an astrolabe, tinted per book.
class _GeneratedCover extends CustomPainter {
  _GeneratedCover(this.seed);
  final int seed;
  static const inks = [Color(0xFF24409A), Color(0xFF7A2E1F), Color(0xFF1C5A56), Color(0xFF4A3A6B), Color(0xFF33475B), Color(0xFF6B4A1E)];
  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(seed);
    final ink = inks[seed % inks.length];
    canvas.drawRect(Offset.zero & size, Paint()..color = ink);
    final c = Offset(size.width * (.25 + r.nextDouble() * .5), size.height * (.68 + r.nextDouble() * .16));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(size.width / 160, .6)
      ..color = Colors.white.withValues(alpha: .38);
    for (var i = 1; i <= 5; i++) {
      final rad = size.width * (.11 * i + .03);
      canvas.drawCircle(c, rad, line);
      final a = r.nextDouble() * math.pi * 2;
      canvas.drawCircle(c + Offset(math.cos(a), math.sin(a)) * rad, size.width * .017 * (1 + r.nextDouble()), Paint()..color = i == 3 ? Kawn.vermilionLight : Colors.white.withValues(alpha: .85));
    }
    canvas.drawCircle(c, size.width * .035, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_GeneratedCover old) => old.seed != seed;
}

class BookCover extends StatelessWidget {
  const BookCover(this.book, {super.key, required this.width, this.hero});
  final Book book;
  final double width;
  final Object? hero;
  @override
  Widget build(BuildContext context) {
    final h = width * 1.48;
    final seed = book.id.codeUnits.fold(7, (a, b) => (a * 31 + b) & 0x3fffffff);
    final drawn = Stack(fit: StackFit.expand, children: [
      CustomPaint(painter: _GeneratedCover(seed)),
      Padding(
          padding: EdgeInsets.all(width * .1),
          child: Text(book.title, maxLines: 3, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, textDirection: book.language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
              style: TextStyle(fontFamily: 'Kufi', color: Colors.white, fontSize: width * .125, wordSpacing: width * .015, height: 1.3, fontWeight: FontWeight.w600))),
    ]);
    final url = book.coverUrl;
    Widget cover = SizedBox(
        width: width, height: h,
        child: ClipRRect(
            borderRadius: BorderRadius.circular(math.min(width * .06, 10)),
            child: url == null || !url.startsWith('http')
                ? drawn
                : CachedNetworkImage(
                    imageUrl: url, fit: BoxFit.cover, memCacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(), fadeInDuration: const Duration(milliseconds: 180), placeholder: (_, _) => Skeleton(height: h, radius: 0), errorWidget: (_, _, _) => drawn)));
    if (hero != null) cover = Hero(tag: hero!, child: Material(type: MaterialType.transparency, child: cover));
    return ExcludeSemantics(child: cover);
  }
}

class RatingLabel extends StatelessWidget {
  const RatingLabel(this.book, {super.key});
  final Book book;
  @override
  Widget build(BuildContext context) {
    if (book.ratingCount == 0) return const SizedBox.shrink();
    final th = Theme.of(context);
    return Semantics(
        label: '${context.t('rating')} ${book.rating.toStringAsFixed(1)}',
        excludeSemantics: true,
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.star_rounded, size: 16, color: th.colorScheme.secondary), const SizedBox(width: 3), Text(book.rating.toStringAsFixed(1), style: th.textTheme.labelMedium)]));
  }
}

class PremiumTag extends StatelessWidget {
  const PremiumTag({super.key});
  @override
  Widget build(BuildContext context) => Text(context.t('premium'), style: Theme.of(context).textTheme.labelMedium!.copyWith(color: Theme.of(context).colorScheme.secondary, fontWeight: FontWeight.w600));
}

class BookTile extends StatelessWidget {
  const BookTile(this.book, {super.key, required this.onTap, this.trailing, this.below});
  final Book book;
  final VoidCallback onTap;
  final Widget? trailing, below;
  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return InkWell(
        onTap: onTap,
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Kawn.gap, vertical: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              BookCover(book, width: 64),
              const SizedBox(width: 14),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                BookTitle(book, style: th.textTheme.titleSmall!.copyWith(fontSize: 16), maxLines: 2),
                if (book.authorName.isNotEmpty) Text(book.authorName, style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [if (book.ratingCount > 0) RatingLabel(book), if (!book.isFree) const PremiumTag(), if (book.isPdf) Text('PDF', style: th.textTheme.labelMedium!.copyWith(color: th.colorScheme.onSurfaceVariant))]),
                ?below,
              ])),
              ?trailing,
            ])));
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.onMore});
  final String text;
  final VoidCallback? onMore;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(Kawn.gap, 28, 8, 10),
      child: Row(children: [
        Expanded(child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleLarge))),
        if (onMore != null) TextButton(onPressed: onMore, child: Text(context.t('see_all'))) else const SizedBox(height: 40),
      ]));
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.url, this.size = 40});
  final String name;
  final String? url;
  final double size;
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final letter = Container(alignment: Alignment.center, color: s.primary, child: Text(name.trim().isEmpty ? '؟' : name.trim().characters.first.toUpperCase(), textScaler: TextScaler.noScaling, style: TextStyle(color: s.onPrimary, fontSize: size * .42, fontWeight: FontWeight.w600)));
    return ExcludeSemantics(
        child: ClipOval(child: SizedBox.square(dimension: size, child: url == null || !url!.startsWith('http') ? letter : CachedNetworkImage(imageUrl: url!, fit: BoxFit.cover, memCacheWidth: (size * 3).round(), errorWidget: (_, _, _) => letter, placeholder: (_, _) => letter))));
  }
}

/// Centres page content on tablets.
class Centered extends StatelessWidget {
  const Centered({super.key, required this.child, this.maxWidth = 760});
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) => Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child));
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 72});
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: Image.asset('assets/brand/mark.png', width: size, height: size, cacheWidth: (size * 3).round()));
}

/// Arabic dates come with ٠-٩ while every other number in the app uses 0-9.
String _digits(String s) => s.replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x660}');
String shortDate(BuildContext c, DateTime? d) => d == null ? '' : _digits(MaterialLocalizations.of(c).formatMediumDate(d));
String shortMonthDay(BuildContext c, DateTime d) => _digits(MaterialLocalizations.of(c).formatShortMonthDay(d));

/// A title in its own language's direction, aligned with the interface around it.
/// Direction of text people wrote, from its first letter: Arabic inside the English interface keeps its full stop at the end.
TextDirection directionOf(String text) {
  final m = RegExp(r'[A-Za-z\u00C0-\u024F\u0590-\u08FF\uFB1D-\uFEFC]').firstMatch(text);
  return m != null && m[0]!.codeUnitAt(0) >= 0x590 ? TextDirection.rtl : TextDirection.ltr;
}

/// The start side of the interface, whatever the direction of the text.
TextAlign startOf(BuildContext context) => Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left;

class BookTitle extends StatelessWidget {
  const BookTitle(this.book, {super.key, this.style, this.maxLines});
  final Book book;
  final TextStyle? style;
  final int? maxLines;
  @override
  Widget build(BuildContext context) => Text(book.title,
      style: style, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis,
      textDirection: book.language == 'ar' ? TextDirection.rtl : TextDirection.ltr, textAlign: startOf(context));
}

extension SessionX on BuildContext {
  Session get session => read<Session>();
}
