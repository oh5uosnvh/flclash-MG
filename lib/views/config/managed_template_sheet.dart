part of 'managed_templates.dart';

Future<void> _openTemplate(
  BuildContext context,
  _ManagedSetting setting,
) async {
  if (!context.isMobileView) {
    await showFormSheet<void>(
      context: context,
      builder: (_) => _ManagedTemplateForm(setting: setting),
    );
    return;
  }
  await sheetNavigatorOf(context).push(
    _TemplateSheetRoute(
      setting: setting,
      barrierColor: context.colorScheme.modalScrim,
      barrierLabel: context.appLocalizations.close,
    ),
  );
}

class _TemplateToolsRoute extends AnchoredPopupRoute<void> {
  _TemplateToolsRoute({
    required super.anchorOf,
    required super.barrierLabel,
    required super.builder,
  }) : super(
         placement: PopupPlacement.belowPoint,
         elevated: true,
         bareSource: true,
       );

  @override
  bool get requestFocus => false;
}

class _TemplateSheetRoute extends PopupRoute<void>
    with SheetCoverRouteMixin<void> {
  _TemplateSheetRoute({
    required this.setting,
    required this.barrierColor,
    required this.barrierLabel,
  });

  final _ManagedSetting setting;
  @override
  final Color barrierColor;
  @override
  final String barrierLabel;
  @override
  bool get barrierDismissible => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => KeyboardInsetHold(
    child: ElevatedSurfaceTheme(child: _TemplateSheet(setting: setting)),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (context.disableAnimations) return child;
    return SlideTransition(
      position: Tween(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
      child: child,
    );
  }
}

class _TemplateSheet extends StatefulWidget {
  const _TemplateSheet({required this.setting});

  final _ManagedSetting setting;

  @override
  State<_TemplateSheet> createState() => _TemplateSheetState();
}

class _TemplateSheetState extends State<_TemplateSheet> {
  final _overhang = ValueNotifier(0.0);
  bool _expanded = false;

  @override
  void dispose() {
    _overhang.dispose();
    super.dispose();
  }

  void _expand() {
    if (!_expanded) setState(() => _expanded = true);
  }

  void _handleHeaderDrag(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity < -100) {
      _expand();
    } else if (velocity > 100 && MediaQuery.viewInsetsOf(context).bottom == 0) {
      if (_expanded) {
        FocusScope.of(context).unfocus();
        setState(() => _expanded = false);
      } else {
        Navigator.of(context).maybePop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // A keyboard consumes the editor's viewport, never another detent.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Align(
            alignment: Alignment.bottomCenter,
            child: TweenAnimationBuilder<double>(
              tween: Tween(
                end: _expanded ? snapSheetDetents.last : snapSheetDetents.first,
              ),
              duration: context.motionDuration(
                const Duration(milliseconds: 250),
              ),
              curve: Curves.easeOutCubic,
              builder: (context, fraction, child) {
                final reach =
                    (fraction - snapSheetDetents.first) /
                    (snapSheetDetents.last - snapSheetDetents.first);
                final inset = sheetFloatInset * (1 - reach);
                final height = constraints.maxHeight * fraction;
                return Padding(
                  padding: EdgeInsets.fromLTRB(inset, 0, inset, inset),
                  child: SizedBox(
                    width: double.infinity,
                    height: math.max(0, height - inset),
                    child: ClipRSuperellipse(
                      key: const ValueKey('managed-template-sheet-frame'),
                      borderRadius: floatingSheetRadius(
                        MediaQuery.displayCornerRadiiOf(context),
                        1 - reach,
                      ),
                      child: Surface(
                        color: SurfaceLevel.page.colorOf(context.colorScheme),
                        child: Padding(
                          padding: EdgeInsets.only(
                            bottom: (keyboard - inset).clamp(
                              0.0,
                              math.max(0, height - inset - sheetAppBarHeight),
                            ),
                          ),
                          child: child,
                        ),
                      ),
                    ),
                  ),
                );
              },
              child: MediaQuery.removeViewInsets(
                context: context,
                removeBottom: true,
                child: SheetProvider(
                  type: SheetType.bottomSheet,
                  onClose: () => Navigator.of(context).maybePop(),
                  child: SheetOverhangScope(
                    overhang: _overhang,
                    child: _ManagedTemplateForm(
                      setting: widget.setting,
                      onEditing: _expand,
                      onHeaderDrag: _handleHeaderDrag,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
