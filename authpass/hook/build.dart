// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

Future<void> main(List<String> arguments) => build(arguments, (
  input,
  output,
) async {
  if (!input.config.buildCodeAssets) {
    return;
  }
  final windows = input.config.code.targetOS == OS.windows;
  await CBuilder.library(
    name: 'authpass_vault_metadata', // NON-NLS
    assetName: 'utils/vault_file_metadata_native.dart', // NON-NLS
    sources: ['src/vault_file_metadata.c'], // NON-NLS
    libraries: windows ? ['Advapi32'] : const [], // NON-NLS
  ).run(input: input, output: output);
});
