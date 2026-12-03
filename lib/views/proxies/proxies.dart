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

import 'bulk_selection.dart';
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
  String? _bulkGroup;
  Set<String> _bulkAvailable = const {};
  Set<String> _bulkNames = const {};

  Future<void> _importManagedNodes({
    required int? profileId,
    required bool fromFile,
  }) async {
    if (!mounted || _managedBusy || !_isCurrentEditTarget(profileId)) return;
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
      if (!mounted ||
          !_isCurrentEditTarget(profileId) ||
          (fromFile && text == null)) {
        return;
      }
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
        if (!mounted || confirmed != true || !_isCurrentEditTarget(null)) {
          return;
        }
        result = await action.createManagedProfileWithNodes(
          appLocalizations.unnamed,
          text,
          requireNoCurrentProfile: true,
        );
      } else {
        result = await action.importManagedNodes(profileId, text);
      }
      dialogs.showBanner(
        labels.importCounts(result.imported, result.skipped),
        level: BannerLevel.success,
      );
    } catch (error) {
      _showEditError(error, labels, labels.importFailed);
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  bool _isCurrentEditTarget(int? profileId) =>
      ref.read(currentProfileIdProvider) == profileId &&
      (profileId == null ||
          ref.read(currentProfileProvider)?.canEditProxyNodes == true);

  void _showEditError(Object error, ManagedProfileLabels labels, String other) {
    if (!mounted) return;
    dialogs.showBanner(
      error is EncryptedProxyEditException ? labels.encryptedProxyEdit : other,
      level: BannerLevel.error,
    );
  }

  Group? _currentGroup(Profile? profile, List<Group> groups) {
    final name = _isTab
        ? _proxiesTabKey.currentState?.currentGroup?.name ??
              profile?.currentGroupName
        : profile?.currentGroupName;
    return (name == null ? null : groups.getGroup(name)) ?? groups.firstOrNull;
  }

  Future<void> _startBulkSelection(String group) async {
    if (_managedBusy) return;
    final profile = ref.read(currentProfileProvider);
    if (profile == null || !profile.canEditProxyNodes) return;
    final labels = ManagedProfileLabels(context);
    setState(() => _managedBusy = true);
    try {
      final owned = await ref
          .read(profilesActionProvider.notifier)
          .previewManagedProxyNames(profile.id);
      if (!mounted || !_isCurrentEditTarget(profile.id)) return;
      final rawGroup = ref
          .read(currentGroupsStateProvider)
          .value
          .getGroup(group);
      final available = {
        for (final proxy in rawGroup?.all ?? const <Proxy>[])
          if (isBulkRemovableProxy(proxy) && owned.contains(proxy.name))
            proxy.name,
      };
      if (available.isEmpty) {
        dialogs.showBanner(labels.noProxiesToDelete);
        return;
      }
      setState(() {
        _bulkGroup = group;
        _bulkAvailable = available;
        _bulkNames = const {};
      });
    } catch (error) {
      _showEditError(error, labels, labels.deleteFailed);
    } finally {
      if (mounted) setState(() => _managedBusy = false);
    }
  }

  void _cancelBulkSelection() {
    if (_bulkGroup == null) return;
    setState(() {
      _bulkGroup = null;
      _bulkAvailable = const {};
      _bulkNames = const {};
    });
  }

  void _toggleBulkName(String name) {
    if (_managedBusy || !_bulkAvailable.contains(name)) return;
    setState(() {
      _bulkNames = {
        for (final item in _bulkNames)
          if (item != name) item,
        if (!_bulkNames.contains(name)) name,
      };
    });
  }

  Future<void> _deleteManaged(
    Profile profile,
    _ProxyDeletion kind, {
    Group? group,
  }) async {
    if (!mounted || _managedBusy || !_isCurrentEditTarget(profile.id)) return;
    final labels = ManagedProfileLabels(context);
    final appLocalizations = context.appLocalizations;
    final action = ref.read(profilesActionProvider.notifier);
    final targetId = profile.id;
    final members = group == null
        ? null
        : {
            for (final proxy in group.all)
              if (isBulkRemovableProxy(proxy)) proxy.name,
          };
    final groupName = group?.name ?? _bulkGroup;
    final title = switch (kind) {
      _ProxyDeletion.timeouts => labels.deleteTimeouts,
      _ProxyDeletion.all => labels.clearAll,
      _ProxyDeletion.selected => labels.deleteSelected,
    };
    setState(() => _managedBusy = true);
    try {
      final confirmedNames = switch (kind) {
        _ProxyDeletion.timeouts => await action.previewManagedTimeouts(
          targetId,
          groupMembers: members!,
          groupTestUrl: group?.testUrl,
        ),
        _ProxyDeletion.all => await action.previewManagedProxyNames(targetId),
        _ProxyDeletion.selected => Set<String>.unmodifiable(_bulkNames),
      };
      final count = confirmedNames.length;
      if (!mounted || !_isCurrentEditTarget(targetId)) return;
      if (count == 0) {
        dialogs.showBanner(
          kind == _ProxyDeletion.timeouts
              ? labels.noTimeouts
              : labels.noProxiesToDelete,
        );
        return;
      }
      final confirmed = await dialogs.showMessage(
        context: context,
        title: title,
        message: TextSpan(
          text: switch (kind) {
            _ProxyDeletion.timeouts => labels.confirmDeleteTimeouts(
              groupName!,
              count,
            ),
            _ProxyDeletion.all => labels.confirmClearAll(
              profile.realLabel,
              count,
            ),
            _ProxyDeletion.selected => labels.confirmDeleteSelected(
              groupName!,
              count,
            ),
          },
        ),
        destructive: true,
        confirmText: appLocalizations.delete,
      );
      if (!mounted || confirmed != true || !_isCurrentEditTarget(targetId)) {
        return;
      }
      if (kind == _ProxyDeletion.timeouts) {
        await action.deleteManagedTimeouts(
          targetId,
          confirmedNames,
          groupMembers: members!,
          groupTestUrl: group?.testUrl,
        );
      } else {
        await action.deleteManagedProxies(
          targetId,
          confirmedNames,
          requireAll: kind == _ProxyDeletion.all,
        );
      }
      if (!mounted) return;
      if (kind == _ProxyDeletion.selected) _cancelBulkSelection();
      dialogs.showBanner(labels.deleteComplete, level: BannerLevel.success);
    } catch (error) {
      _showEditError(error, labels, labels.deleteFailed);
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
    List<Group> groups,
  ) {
    final appLocalizations = context.appLocalizations;
    final labels = ManagedProfileLabels(context);
    final editableProfile = profile?.canEditProxyNodes == true ? profile : null;
    final editableId = editableProfile?.id;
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
      if (editableProfile != null ||
          (profile == null && ref.watch(currentProfileIdProvider) == null)) ...[
        PopupMenuItem(
          glyph: AppGlyphs.paste,
          label: labels.importClipboard,
          section: const PopupMenuSection(),
          onPressed: _managedBusy
              ? null
              : () => unawaited(
                  _importManagedNodes(profileId: editableId, fromFile: false),
                ),
        ),
        PopupMenuItem(
          glyph: AppGlyphs.importFile,
          label: labels.importFile,
          onPressed: _managedBusy
              ? null
              : () => unawaited(
                  _importManagedNodes(profileId: editableId, fromFile: true),
                ),
        ),
      ],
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
      if (editableProfile != null) ...[
        PopupMenuItem(
          danger: true,
          glyph: AppGlyphs.delete,
          label: labels.deleteTimeouts,
          onPressed: _managedBusy || groups.isEmpty
              ? null
              : () {
                  final group = _currentGroup(editableProfile, groups);
                  if (group != null) {
                    unawaited(
                      _deleteManaged(
                        editableProfile,
                        _ProxyDeletion.timeouts,
                        group: group,
                      ),
                    );
                  }
                },
        ),
        PopupMenuItem(
          danger: true,
          glyph: AppGlyphs.delete,
          label: labels.clearAll,
          onPressed: _managedBusy
              ? null
              : () => unawaited(
                  _deleteManaged(editableProfile, _ProxyDeletion.all),
                ),
        ),
      ],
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
    ref.listenManual(currentProfileIdProvider, (previous, next) {
      if (previous != next) _cancelBulkSelection();
    });
    ref.listenManual(
      currentProfileProvider.select((profile) => profile?.canEditProxyNodes),
      (previous, next) {
        if (next != true) _cancelBulkSelection();
      },
    );
    ref.listenManual(
      proxiesStyleSettingProvider.select(
        (state) => state.type == ProxiesType.tab,
      ),
      (prev, next) {
        if (prev != next) {
          _cancelBulkSelection();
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
    final canBulkEdit = profile?.canEditProxyNodes == true;
    final groups = canBulkEdit
        ? ref.watch(currentGroupsStateProvider).value
        : const <Group>[];
    final selecting = canBulkEdit && _bulkGroup != null;
    final primaryAction = selecting ? null : _buildPrimaryAction();
    final labels = ManagedProfileLabels(context);
    return Scaffold(
      isLoading: isLoading,
      resizeToAvoidBottomInset: false,
      primaryAction: primaryAction,
      searchActions: [?primaryAction],
      showStatusActionsInSearch: selecting,
      statusActions: [
        if (selecting)
          IconButton(
            tooltip: labels.cancelSelection,
            onPressed: _managedBusy ? null : _cancelBulkSelection,
            icon: const GlyphIcon(AppGlyphs.close),
          ),
        if (selecting && _bulkNames.isNotEmpty)
          IconButton(
            tooltip: labels.deleteSelected,
            onPressed: _managedBusy
                ? null
                : () => unawaited(
                    _deleteManaged(profile!, _ProxyDeletion.selected),
                  ),
            icon: GlyphIcon(AppGlyphs.delete, color: context.colorScheme.error),
          ),
      ],
      iconActions: [
        if (_isTab && !picker && !selecting)
          IconButtonData(
            glyph: AppGlyphs.locate,
            onPressed: () {
              _proxiesTabKey.currentState?.scrollToGroupSelected();
            },
            tooltip: context.appLocalizations.scrollToSelected,
          ),
      ],
      menuItems: picker || selecting
          ? const []
          : _buildMenuItems(context, style, profile, groups),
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
      body: ProxyBulkSelection(
        enabled: canBulkEdit,
        group: selecting ? _bulkGroup : null,
        available: _bulkAvailable,
        selected: _bulkNames,
        onStart: _startBulkSelection,
        onToggle: _toggleBulkName,
        child: Stack(
          fit: StackFit.expand,
          children: [
            switch (style.type) {
              ProxiesType.tab => _tabView,
              ProxiesType.list => const ProxiesListView(),
            },
            if (selecting)
              BackLayerScope(
                onBack: _cancelBulkSelection,
                child: const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }
}

enum _ProxyDeletion { timeouts, selected, all }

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
