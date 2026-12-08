import 'package:material_ui/material_ui.dart';

import '../../theme/theme.dart';
import '../../widgets/toast.dart';
import 'drive_controller.dart';

/// The tools of a mapping under way (the bottom bar shows them while `state.mapping` is there):
/// save the map so far, finish (save and stop), discard (stop without saving) after a
/// confirmation drawn as a deletion. Each says how it ended with the site named; a refusal shows
/// as every command's does.
extension MappingTools on DriveController {
  /// The names the three are busy under: finishing and cancelling are both `mapping_stop`.
  static const saving = 'mapping_save';
  static const finishing = 'mapping_finish';
  static const cancelling = 'mapping_cancel';

  /// One of the three is under way: the others wait for it.
  bool get mappingBusy =>
      busy.contains(saving) || busy.contains(finishing) || busy.contains(cancelling);

  /// Saves the map of [site] so far (`mapping_save`); the mapping goes on.
  Future<void> saveMap(String site) async {
    if (mappingBusy) return;
    final result = await run('mapping_save', label: s.t('act_map_save'), quiet: true);
    if (!mounted || !result.ok) return;
    show(Toast(s.t('mapping_saved', {'site': site}), color: Palette.ok, icon: Icons.save_rounded));
  }

  /// Saves the map of [site] and stops mapping (`mapping_stop {save: true}`).
  Future<void> finishMap(String site) async {
    if (mappingBusy) return;
    final result = await run(
      'mapping_stop',
      args: const {'save': true},
      label: s.t('act_map_finish'),
      quiet: true,
      busyAs: finishing,
    );
    if (!mounted || !result.ok) return;
    show(
      Toast(
        s.t('mapping_finished', {'site': site}),
        color: Palette.ok,
        icon: Icons.check_circle_rounded,
      ),
    );
  }

  /// Stops mapping [site] without saving (`mapping_stop {save: false}`), after the driver
  /// confirmed that the map since the last save is lost (in the stop colour, as a deletion). The
  /// site stays the active one.
  Future<void> cancelMap(String site) async {
    if (mappingBusy) return;
    final ok = await confirmLoss(
      s.t('mapping_cancel_title'),
      s.t('mapping_cancel_body'),
      s.t('mapping_cancel_go'),
    );
    if (!ok || !mounted) return;
    final result = await run(
      'mapping_stop',
      args: const {'save': false},
      label: s.t('act_map_cancel'),
      quiet: true,
      busyAs: cancelling,
    );
    if (!mounted || !result.ok) return;
    show(
      Toast(
        s.t('mapping_cancelled', {'site': site}),
        color: Palette.caution,
        icon: Icons.map_outlined,
      ),
    );
  }
}
