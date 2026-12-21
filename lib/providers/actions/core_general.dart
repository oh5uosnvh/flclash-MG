part of '../action.dart';

/// Takes the general settings the Core reports into the saved ones.
@Riverpod(keepAlive: true)
class CoreGeneralAction extends _$CoreGeneralAction {
  @override
  void build() {}

  void adopt(GeneralSettings general, {bool fromSnapshot = false}) {
    final setup = ref.read(setupActionProvider.notifier);
    if (Mode.values.asNameMap()[general.mode] case final mode?
        when mode != ref.read(patchClashConfigProvider).mode) {
      setup.changeMode(mode);
    }
    final mixedPort = general.mixedPort;
    final refusedPort = !isUsableMixedPort(mixedPort);
    final saved = ref.read(patchClashConfigProvider);
    final keptPort = saved.mixedPort;
    if (!refusedPort && mixedPort != keptPort) {
      commonPrint.log('mixed-port $keptPort -> $mixedPort from the Core');
    }
    final lookupForced = ref.read(appSettingProvider).trafficStatistics;
    // A resync can see a stale config replayed on startup. It is not a
    // dashboard edit. Unified delay is host-only in the target DTO and is
    // never adopted here.
    final repairOverrides =
        fromSnapshot &&
        ((!lookupForced &&
                general.findProcessMode != saved.findProcessMode.name) ||
            (saved.generalOverrideKeys.contains(
                  GeneralOverrideKey.tcpConcurrent,
                ) &&
                general.tcpConcurrent != saved.tcpConcurrent));
    ref.read(patchClashConfigProvider.notifier).update((state) {
      final overrides = state.generalOverrideKeys;
      return state.copyWith(
        logLevel:
            LogLevel.values.asNameMap()[general.logLevel] ?? state.logLevel,
        allowLan: general.allowLan,
        mixedPort: refusedPort ? state.mixedPort : mixedPort,
        // The Core echoes the forced mode, which is not the user's pick.
        findProcessMode: lookupForced || fromSnapshot
            ? state.findProcessMode
            : FindProcessMode.values.asNameMap()[general.findProcessMode] ??
                  FindProcessMode.strict,
        ipv6: overrides.contains(GeneralOverrideKey.ipv6)
            ? general.ipv6
            : state.ipv6,
        tcpConcurrent:
            !fromSnapshot &&
                overrides.contains(GeneralOverrideKey.tcpConcurrent)
            ? general.tcpConcurrent
            : state.tcpConcurrent,
      );
    });
    if (refusedPort) {
      dialogs.showMixedPortReset(mixedPort, keptPort);
    }
    if (refusedPort || repairOverrides) {
      setup.updateConfigDebounce();
    }
  }
}
