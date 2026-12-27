import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/file_source_web_none.dart'
    if (dart.library.js_interop) 'package:authpass/bloc/kdbx/file_source_web.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';

/// What is left to do after creating a vault, in the order in which AuthPass
/// suggests it. The names are stored, see [VaultSetup].
enum SetupTask {
  /// Save the first login.
  login,

  /// Let AuthPass fill in logins.
  autofill,

  /// Keep the vault somewhere else, too.
  place,
}

/// How far somebody got with a [vault] which was created here.
class SetupProgress {
  const SetupProgress({
    required this.vault,
    required this.setup,
    required this.tasks,
    required this.done,
  });

  /// Null for a vault which was not created here, or before there was a
  /// [VaultSetup].
  static SetupProgress? of(
    KdbxOpenedFile vault,
    AppData data, {
    required bool? autofillOn,
  }) {
    final setup = data.recentFileByUuid(vault.fileSource.uuid)?.setup;
    if (setup == null) {
      return null;
    }
    return SetupProgress(
      vault: vault,
      setup: setup,
      tasks: [
        SetupTask.login,
        if (autofillOn != null) ...[
          SetupTask.autofill,
        ],
        SetupTask.place,
      ],
      done: {
        // Deleting it afterwards doesn't make somebody new to this again. An
        // entry is there before its form opens, but it can still be canceled.
        if (setup.done.contains(SetupTask.login.name) ||
            const AllEntries()
                .entries([vault.kdbxFile])
                .any((entry) => !entry.isDirty)) ...{
          SetupTask.login,
        },
        if (autofillOn ?? false) ...{
          SetupTask.autofill,
        },
        if (!_isOnlyHere(vault.fileSource)) ...{
          SetupTask.place,
        },
      },
    );
  }

  final KdbxOpenedFile vault;
  final VaultSetup setup;

  /// What there is to do on this device.
  final List<SetupTask> tasks;
  final Set<SetupTask> done;

  bool get isComplete => tasks.every(done.contains);

  /// How long nothing is suggested after somebody put something off.
  static const quietTime = Duration(hours: 20);

  /// What to suggest at [now], if anything.
  SetupTask? next(DateTime now) {
    final putOffAt = setup.putOffAt;
    if (putOffAt != null && now.difference(putOffAt).abs() < quietTime) {
      return null;
    }
    for (final task in tasks) {
      if (!done.contains(task) && !setup.putOff.contains(task.name)) {
        return task;
      }
    }
    return null;
  }

  static bool _isOnlyHere(FileSource source) =>
      source is FileSourceLocal || source is FileSourceWeb;
}
