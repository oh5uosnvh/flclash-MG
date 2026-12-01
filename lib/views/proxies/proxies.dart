import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/scroll_title.dart';
import 'package:fl_clash/views/config/managed_templates.dart';
import 'package:fl_clash/views/managed_profile_labels.dart';
import 'package:fl_clash/views/proxies/list.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tab.dart';

class ProxiesView extends ConsumerStatefulWidget {
  const ProxiesView({super.key, this.picker = false});

  /// Leaves the bar only its search and delay test, for picking a proxy from a
  /// sheet.
  final bool picker;

  @override
  ConsumerState<ProxiesView> createState() => _ProxiesViewState();
}

class _ProxiesViewState extends ConsumerState<ProxiesView> {
  final GlobalKey<ProxiesTabViewState> _proxiesTabKey = GlobalKey();

  // The same instance on every build, so the bar changing with the current
  // group or its delay test leaves the page alone.
  late final _tabView = ProxiesTabView(key: _proxiesTabKey);
  bool _isTab = false;
  bool _managedBusy = false;

  Future<void> _importManagedNodes({
    required int? profileId,
    required bool fromFile,
  }) async {
    if (!mounted || _managedBusy) return;
    final labels = ManagedProfileLabels(context);
    final appLocalizations = context.appLocalizations;
    final action = ref.read(profilesActionProvider.notifier);
    setState(() => _managedBusy = true);
    try {
      final String? text;
      try {
        text = fromFile
            ? await pickManagedTextFile()
            : (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      } catch (error) {
        dialogs.showBanner(switch (error) {
          ManagedFileIssue.tooLarge => labels.fileTooLarge,
          _ => fromFile ? labels.fileReadFailed : labels.importFailed,
        }, level: BannerLevel.error);
        return;
      }
      if (!mounted || (fromFile && text == null)) return;
      if (text == null || text.trim().isEmpty) {
        dialogs.showBanner(labels.importEmpty, level: BannerLevel.warning);
        return;
      }
      final ({int imported, int skipped}) result;
      if (profileId == null) {
        final confirmed = await dialogs.showMessage(
          context: context,
          title: labels.createProfile,
          message: TextSpan(text: labels.importNeedsManaged),
          confirmText: appLocalizations.create,
        );
        if (!mounted || confirmed != true) return;
        result = await action.createManagedProfileWithNodes(
          appLocalizations.unnamed,
          text,
        );
      } else {
        result = await action.importManagedNodes(profileId, text);
      }
      dialogs.showBanner(
        labels.importCounts(result.imported, result.skipped),
        level: BannerLevel.success,
      );
    } catch (_) {
      dialogs.showBanner(labels.importFailed, level: BannerLevel.error);
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  Future<void> _deleteManagedTimeouts(Profile profile) async {
    if (!mounted || _managedBusy || !profile.isManaged) return;
    final labels = ManagedProfileLabels(context);
    final appLocalizations = context.appLocalizations;
    final action = ref.read(profilesActionProvider.notifier);
    final targetId = profile.id;
    setState(() => _managedBusy = true);
    try {
      final confirmedNames = await action.previewManagedTimeouts(targetId);
      final count = confirmedNames.length;
      if (!mounted) return;
      if (count == 0) {
        dialogs.showBanner(labels.noTimeouts);
        return;
      }
      final confirmed = await dialogs.showMessage(
        context: context,
        title: labels.deleteTimeouts,
        message: TextSpan(
          text: labels.confirmDeleteTimeouts(profile.realLabel, count),
        ),
        destructive: true,
        confirmText: appLocalizations.delete,
      );
      if (!mounted || confirmed != true) return;
      await action.deleteManagedTimeouts(targetId, confirmedNames);
      dialogs.showBanner(labels.deleteComplete, level: BannerLevel.success);
    } catch (_) {
      dialogs.showBanner(labels.deleteFailed, level: BannerLevel.error);
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  void _updateStyle(
    ProxiesStyleProps Function(ProxiesStyleProps state) update,
  ) {
    ref.read(proxiesStyleSettingProvider.notifier).update(update);
  }

  List<PopupMenuItem> _buildMenuItems(
    BuildContext context,
    ProxiesStyleProps style,
    Profile? profile,
  ) {
    final appLocalizations = context.appLocalizations;
    final labels = ManagedProfileLabels(context);
    final managedProfile = profile?.isManaged == true ? profile : null;
    final managedId = managedProfile?.id;
    return [
      _optionsMenuItem(
        glyph: AppGlyphs.appsList,
        label: appLocalizations.style,
        section: const PopupMenuSection(),
        options: ProxiesType.values,
        value: style.type,
        textOf: (type) => type.label,
        onSelected: (type) =>
            _updateStyle((state) => state.copyWith(type: type)),
      ),
      _optionsMenuItem(
        glyph: AppGlyphs.sort,
        label: appLocalizations.sort,
        options: ProxiesSortType.values,
        value: style.sortType,
        textOf: (type) => switch (type) {
          ProxiesSortType.none => appLocalizations.defaultText,
          ProxiesSortType.delay => appLocalizations.delay,
          ProxiesSortType.name => appLocalizations.name,
        },
        onSelected: (type) =>
            _updateStyle((state) => state.copyWith(sortType: type)),
      ),
      _optionsMenuItem(
        glyph: AppGlyphs.dashboard,
        label: appLocalizations.layout,
        options: ProxiesLayout.values,
        value: style.layout,
        textOf: (layout) => switch (layout) {
          ProxiesLayout.tight => appLocalizations.tight,
          ProxiesLayout.standard => appLocalizations.standard,
          ProxiesLayout.loose => appLocalizations.loose,
        },
        onSelected: (layout) =>
            _updateStyle((state) => state.copyWith(layout: layout)),
      ),
      _optionsMenuItem(
        glyph: AppGlyphs.textSize,
        label: appLocalizations.size,
        options: ProxyCardType.values,
        value: style.cardType,
        textOf: (type) => type.label,
        onSelected: (type) =>
            _updateStyle((state) => state.copyWith(cardType: type)),
      ),
      if (style.type == ProxiesType.list)
        _optionsMenuItem(
          glyph: AppGlyphs.iconTile,
          label: appLocalizations.iconStyle,
          options: ProxiesIconStyle.values,
          value: style.iconStyle,
          textOf: (iconStyle) => switch (iconStyle) {
            ProxiesIconStyle.filled => appLocalizations.iconStyleFilled,
            ProxiesIconStyle.plain => appLocalizations.iconStylePlain,
            ProxiesIconStyle.hidden => appLocalizations.iconStyleHidden,
          },
          onSelected: (iconStyle) =>
              _updateStyle((state) => state.copyWith(iconStyle: iconStyle)),
        ),
      PopupMenuItem(
        glyph: AppGlyphs.paste,
        label: labels.importClipboard,
        section: const PopupMenuSection(),
        onPressed: _managedBusy
            ? null
            : () => unawaited(
                _importManagedNodes(profileId: managedId, fromFile: false),
              ),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.importFile,
        label: labels.importFile,
        onPressed: _managedBusy
            ? null
            : () => unawaited(
                _importManagedNodes(profileId: managedId, fromFile: true),
              ),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.eyeOff,
        label: appLocalizations.hideTimeoutProxies,
        checked: style.hideTimeoutProxies,
        section: const PopupMenuSection(),
        onPressed: () => _updateStyle(
          (state) =>
              state.copyWith(hideTimeoutProxies: !state.hideTimeoutProxies),
        ),
      ),
      if (managedProfile != null)
        PopupMenuItem(
          danger: true,
          glyph: AppGlyphs.delete,
          label: labels.deleteTimeouts,
          onPressed: _managedBusy
              ? null
              : () => unawaited(_deleteManagedTimeouts(managedProfile)),
        ),
    ];
  }

  IconButtonData? _buildPrimaryAction() {
    if (!_isTab) {
      return null;
    }
    final isDelayTesting = ref.watch(currentGroupDelayTestingProvider);
    return IconButtonData(
      glyph: AppGlyphs.bolt,
      onPressed: () {
        _proxiesTabKey.currentState?.delayTestCurrentGroup();
      },
      tooltip: context.appLocalizations.delayTest,
      isLoading: isDelayTesting,
    );
  }

  void _onSearch(String value) {
    ref.read(queryProvider(QueryTag.proxies).notifier).value = value;
  }

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      proxiesStyleSettingProvider.select(
        (state) => state.type == ProxiesType.tab,
      ),
      (prev, next) {
        if (prev != next) {
          setState(() {
            _isTab = next;
          });
        }
      },
      fireImmediately: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = ref.watch(proxiesStyleSettingProvider);
    final isLoading = ref.watch(loadingProvider(LoadingTag.proxies));
    final picker = widget.picker;
    final profile = picker ? null : ref.watch(currentProfileProvider);
    final primaryAction = _buildPrimaryAction();
    return Scaffold(
      isLoading: isLoading,
      resizeToAvoidBottomInset: false,
      primaryAction: primaryAction,
      searchActions: [?primaryAction],
      iconActions: [
        if (_isTab && !picker)
          IconButtonData(
            glyph: AppGlyphs.locate,
            onPressed: () {
              _proxiesTabKey.currentState?.scrollToGroupSelected();
            },
            tooltip: context.appLocalizations.scrollToSelected,
          ),
      ],
      menuItems: picker ? const [] : _buildMenuItems(context, style, profile),
      overflowMenuMaxVisibleItems: 12,
      title: context.appLocalizations.proxies,
      titleWidget: style.type == ProxiesType.tab
          ? ScrollTitle(
              title: context.appLocalizations.proxies,
              onTap: () => _proxiesTabKey.currentState?.handleTitleTap(),
              onLongPress: () =>
                  _proxiesTabKey.currentState?.scrollCurrentGroupToBottom(),
            )
          : null,
      searchState: AppBarSearchState(onSearch: _onSearch),
      body: switch (style.type) {
        ProxiesType.tab => _tabView,
        ProxiesType.list => const ProxiesListView(),
      },
    );
  }
}

PopupMenuItem _optionsMenuItem<T>({
  required Glyph glyph,
  required String label,
  required List<T> options,
  required T value,
  required String Function(T option) textOf,
  required ValueSetter<T> onSelected,
  PopupMenuSection? section,
}) {
  return PopupMenuItem(
    glyph: glyph,
    label: label,
    section: section,
    subItems: [
      for (final option in options)
        PopupMenuItem(
          label: textOf(option),
          checked: option == value,
          onPressed: () => onSelected(option),
        ),
    ],
  );
}
