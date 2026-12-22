import '../../core/ui.dart';
import '../../data/models.dart';
import '../account/account_page.dart';
import '../ai/assistant_page.dart';
import '../explore/explore_page.dart';
import '../home/home_page.dart';
import '../library/library_page.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _i = 0;
  final _visited = {0};
  final _explore = ExploreController();
  // Pages with server state are rebuilt when reopened so they reflect what the reader just did.
  int _library = 0;
  static const _tabs = [('home', Icons.home_outlined, Icons.home_rounded), ('explore', Icons.search_rounded, Icons.manage_search_rounded), ('my_library', Icons.collections_bookmark_outlined, Icons.collections_bookmark_rounded), ('assistant', Icons.auto_awesome_outlined, Icons.auto_awesome_rounded), ('account', Icons.person_outline_rounded, Icons.person_rounded)];

  @override
  void dispose() {
    _explore.dispose();
    super.dispose();
  }

  void _go(int i) => setState(() {
        if (i == 2 && _i != 2) _library++;
        _i = i;
        _visited.add(i);
      });
  void _openExplore(SearchFilter f, {bool focus = false}) {
    _go(1);
    _explore.open(f, focus: focus);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final pages = [HomePage(onExplore: _openExplore), ExplorePage(controller: _explore), LibraryPage(key: ValueKey(_library), onExplore: () => _go(1)), const AssistantPage(), const AccountPage()];
    final body = IndexedStack(index: _i, children: [for (var i = 0; i < pages.length; i++) _visited.contains(i) ? pages[i] : const SizedBox.shrink()]);
    return PopScope(
        canPop: _i == 0,
        onPopInvokedWithResult: (did, _) => did ? null : _go(0),
        child: Scaffold(
            body: wide
                ? Row(children: [
                    SafeArea(child: NavigationRail(selectedIndex: _i, onDestinationSelected: _go, labelType: NavigationRailLabelType.all, destinations: [for (final t in _tabs) NavigationRailDestination(icon: Icon(t.$2), selectedIcon: Icon(t.$3), label: Text(context.t(t.$1)))])),
                    const VerticalDivider(width: 1),
                    Expanded(child: body),
                  ])
                : body,
            bottomNavigationBar: wide ? null : NavigationBar(selectedIndex: _i, onDestinationSelected: _go, destinations: [for (final t in _tabs) NavigationDestination(icon: Icon(t.$2), selectedIcon: Icon(t.$3), label: context.t(t.$1))])));
  }
}
