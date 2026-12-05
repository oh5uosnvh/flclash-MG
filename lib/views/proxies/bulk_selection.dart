import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart'
    show reservedCustomProxyNames;
import 'package:flutter/widgets.dart';

bool isBulkRemovableProxy(Proxy proxy) =>
    !reservedCustomProxyNames.contains(proxy.name) &&
    GroupTypeExtension.getGroupType(proxy.type) == null;

class ProxyBulkSelection extends InheritedWidget {
  const ProxyBulkSelection({
    super.key,
    required this.profileId,
    required this.group,
    required this.available,
    required this.selected,
    required this.onStart,
    required this.onToggle,
    required super.child,
  });

  final int? profileId;
  final String? group;
  final Set<String> available;
  final Set<String> selected;
  final void Function(int profileId, String group) onStart;
  final ValueChanged<String> onToggle;

  static ProxyBulkSelection? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProxyBulkSelection>();

  @override
  bool updateShouldNotify(ProxyBulkSelection oldWidget) =>
      profileId != oldWidget.profileId ||
      group != oldWidget.group ||
      !identical(available, oldWidget.available) ||
      !identical(selected, oldWidget.selected);
}
