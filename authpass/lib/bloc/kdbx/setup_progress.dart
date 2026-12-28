import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/file_source_web_none.dart'
    if (dart.library.js_interop) 'package:authpass/bloc/kdbx/file_source_web.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';

/// What is left to do after creating a vault. The names are stored, see
/// [VaultSetup].
enum SetupTask {
  /// Have the master password on paper.
  paper,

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
        SetupTask.paper,
        SetupTask.login,
        if (autofillOn != null) ...[
          SetupTask.autofill,
        ],
        SetupTask.place,
      ],
      done: {
        if (setup.paperAt != null) ...{
          SetupTask.paper,
        },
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
        if (!isOnlyHere(vault.fileSource) || setup.copySavedAt != null) ...{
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

  /// The [tasks] in the order in which to suggest them. The sheet names the
  /// second place, so it comes after that. But who has nothing except the
  /// master password needs it at once. Who just asked for the link to AuthPass
  /// Cloud is in the middle of that.
  Iterable<SetupTask> _suggestions(DateTime now) => [
    if (isLinkNew(setup.cloudLinkSentAt, now)) ...[
      SetupTask.place,
    ],
    if (setup.paperFirst ?? false) ...[
      SetupTask.paper,
    ],
    ...tasks.where((task) => task != SetupTask.paper),
    SetupTask.paper,
  ];

  /// How long nothing is suggested after somebody put something off.
  static const quietTime = Duration(hours: 20);

  /// What to suggest at [now], if anything.
  SetupTask? next(DateTime now) {
    final putOffAt = setup.putOffAt;
    final isQuiet =
        putOffAt != null && now.difference(putOffAt).abs() < quietTime;
    for (final task in _suggestions(now)) {
      if (done.contains(task) || setup.putOff.contains(task.name)) {
        continue;
      }
      // An empty vault has nothing else to show.
      if (!isQuiet || task == SetupTask.login) {
        return task;
      }
    }
    return null;
  }

  bool get isInAuthPassCloud => switch (vault.fileSource) {
    FileSourceCloudStorage(:final provider) =>
      provider is AuthPassCloudProvider,
    _ => false,
  };

  /// Whether the link to AuthPass Cloud was [sentAt] a recent time. Later it is
  /// more likely forgotten than on its way.
  static bool isLinkNew(DateTime? sentAt, DateTime now) =>
      sentAt != null && now.difference(sentAt).abs() < const Duration(hours: 1);

  /// Whether the vault at [source] is lost together with this device.
  static bool isOnlyHere(FileSource source) =>
      source is FileSourceLocal || source is FileSourceWeb;
}
