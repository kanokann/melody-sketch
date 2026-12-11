import 'package:material_ui/material_ui.dart';

/// Shared Material 3 scaffold enforcing Section 2.2:
/// - AppBar shares exact background color with page body (no scroll tint/elevation).
/// - Permanent 1dp bottom hairline separates header from content.
/// - Scrollable content below the divider is strictly clipped at the divider line.
class TopBarScaffold extends StatelessWidget {
  const TopBarScaffold({
    super.key,
    required this.title,
    this.leading,
    this.actions,
    required this.body,
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.resizeToAvoidBottomInset = true,
  });

  final Widget title;
  final Widget? leading;
  final List<Widget>? actions;
  final Widget body;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;
  final bool resizeToAvoidBottomInset;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
      body: Column(
        children: <Widget>[
          AppBar(
            primary: true,
            title: title,
            leading: leading,
            actions: actions,
            backgroundColor: scheme.surface,
            foregroundColor: scheme.onSurface,
            surfaceTintColor: Colors.transparent,
            shadowColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            notificationPredicate: (_) => false,
          ),
          Container(
            key: const ValueKey<String>('top_bar_divider'),
            height: 1,
            width: double.infinity,
            color: scheme.outlineVariant,
          ),
          Expanded(
            child: ClipRect(
              key: const ValueKey<String>('top_bar_body_clip'),
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: SafeArea(top: false, child: body),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
