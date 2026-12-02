import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart'
    show reservedCustomProxyNames;
import 'package:flutter/widgets.dart';

bool isBulkRemovableProxy(Proxy proxy) =>
    proxy.providerName == null &&
    !reservedCustomProxyNames.contains(proxy.name) &&
    GroupTypeExtension.getGroupType(proxy.type) == null;

class ProxyBulkSelection extends InheritedWidget {
  const ProxyBulkSelection({
    super.key,
    required this.enabled,
    required this.group,
    required this.available,
    required this.selected,
    required this.onStart,
    required this.onToggle,
    required super.child,
  });

  final bool enabled;
  final String? group;
  final Set<String> available;
  final Set<String> selected;
  final ValueChanged<String> onStart;
  final ValueChanged<String> onToggle;

  static ProxyBulkSelection? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProxyBulkSelection>();

  @override
  bool updateShouldNotify(ProxyBulkSelection oldWidget) =>
      enabled != oldWidget.enabled ||
      group != oldWidget.group ||
      !identical(available, oldWidget.available) ||
      !identical(selected, oldWidget.selected);
}
