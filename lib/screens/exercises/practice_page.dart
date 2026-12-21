import 'package:flutter/material.dart';

class PracticePage extends StatelessWidget {
  const PracticePage(
      {super.key,
      required this.title,
      required this.body,
      required this.icon,
      this.actions,
      this.scrollBody = true});
  final Widget title, body;
  final IconData icon;
  final List<Widget>? actions;
  final bool scrollBody;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final en = Localizations.localeOf(context).languageCode == 'en';
    const buttonPadding = WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 10, vertical: 15));
    return Theme(
        data: theme.copyWith(
          filledButtonTheme: FilledButtonThemeData(
              style: theme.filledButtonTheme.style
                  ?.copyWith(padding: buttonPadding)),
          outlinedButtonTheme: OutlinedButtonThemeData(
              style: theme.outlinedButtonTheme.style
                  ?.copyWith(padding: buttonPadding)),
        ),
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: 76,
            titleSpacing: Navigator.canPop(context) ? 4 : 20,
            title:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, size: 15, color: cs.onSurfaceVariant),
                const SizedBox(width: 6),
                Text(en ? 'PRACTICE' : 'ПРАКТИКА',
                    style: theme.textTheme.labelSmall?.copyWith(
                        letterSpacing: 1.6,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurfaceVariant)),
              ]),
              const SizedBox(height: 4),
              DefaultTextStyle(
                  style: theme.textTheme.titleMedium!
                      .copyWith(fontWeight: FontWeight.w800),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  child: title),
            ]),
            actions: actions,
            bottom: const PreferredSize(
                preferredSize: Size.fromHeight(1), child: Divider()),
          ),
          body: SafeArea(
              top: false,
              child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: scrollBody
                          ? LayoutBuilder(
                              builder: (context, box) => SingleChildScrollView(
                                  keyboardDismissBehavior:
                                      ScrollViewKeyboardDismissBehavior.onDrag,
                                  child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                          minHeight: box.maxHeight),
                                      child: IntrinsicHeight(child: body))))
                          : body))),
        ));
  }
}
