import 'dart:io';

import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../util/autofill_mirror_util.dart';
import '../util/kdbx4_upgrade_util.dart';
import '../util/main_app_util.dart';
import '../util/setup_util.dart';

/// Hiding a locked vault in the list, with the real copies for the extensions.
void main() {
  const channel = MethodChannel('design.codeux.authpass/autofill_identities');
  final loc = AppLocalizationsEn();
  final family = recentVault('Family', '/synthetic/family.kdbx');
  final work = recentVault('Work', '/synthetic/work.kdbx');

  for (final system in ['iOS', 'macOS']) {
    testWidgets('hiding a locked vault removes its copy and key on $system', (
      tester,
    ) async {
      final folder = Directory.systemTemp.createTempSync('hidden-vault-test');
      addTearDown(() => folder.deleteSync(recursive: true));
      final keys = TestKeychain();
      final mirror = TestMirror(folder, keys);
      final mac = MacAutofill(appGroup: 'group.test', container: folder.path);
      if (system == 'macOS') {
        mirror.macAutofill = mac;
      }
      final bloc = (await tester.runAsync(() async {
        final vault = KdbxFormat().create(
          Credentials(ProtectedValue.fromString('synthetic')),
          'Synthetic',
        );
        final bytes = await vault.save();
        for (final uuid in [family.uuid, work.uuid]) {
          await mirror.syncFile(
            fileUuid: uuid,
            name: uuid,
            credentials: vault.transformedKeyCredentials,
            bytes: bytes,
          );
        }
        return await SetupBloc.create(mirror: mirror);
      }))!;
      // Stands for both systems, as the tests run on neither.
      bloc.autofillIdentities.macAutofill = mac;
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        return true;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      final appData = recentVaults([family, work]);
      final stored = bloc.appDataBloc as FakeAppDataBloc..appData = appData;
      await pumpMainApp(
        tester,
        bloc,
        home: const SelectFileScreen(skipQuickUnlock: true),
        appData: appData,
      );
      expect(keys.items, hasLength(2));

      await tester.tap(find.byTooltip(loc.recentVaultDetails('Family')));
      await tester.pumpAndSettle();
      final hide = tester.widget<TextButton>(
        find.widgetWithText(TextButton, loc.removerecentfile),
      );
      // Not with a tap, because the files are real and need real time.
      await tester.runAsync(() async {
        final limit = Stopwatch()..start();
        hide.onPressed!();
        while (stored.appData.previousFiles.length > 1 &&
            limit.elapsed < const Duration(seconds: 20)) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
      expect(stored.appData.previousFiles, [work]);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      final copies = (await tester.runAsync(mirror.readManifest))!.entries;
      expect(copies.map((copy) => copy.fileUuid), [work.uuid]);
      final left = copies.single;
      expect(keys.items.keys.single, endsWith(left.keyId));
      expect(
        Directory(
          p.join(folder.path, 'vaults', 'revisions'),
        ).listSync().map((file) => p.basename(file.path)),
        [p.basename(left.fileName)],
      );
      // Only its own suggestions, as the other vault is still locked.
      expect(calls.map((call) => (call.method, call.arguments)), [
        ('removeVault', family.uuid),
      ]);
    });
  }
}
