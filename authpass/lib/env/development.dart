import 'package:authpass/env/_base.dart';
import 'package:authpass/env/env.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

Future<void> main() async => await Development().start();

class Development extends EnvAppBase {
  Development() : super(EnvType.development);

  @NonNls
  @override
  String get storageNamespace => featureChromeAutofill
      ? const bool.fromEnvironment('AUTHPASS_CHROME_TEST')
            ? 'chrome-test'
            : 'chrome-beta'
      : '${super.storageNamespace ?? ''}development';

  @override
  bool get featureOnboarding => !featureChromeAutofill;

  @override
  bool get featureCloudStorageProprietary => !featureChromeAutofill;

  @override
  bool get featureFetchWebsiteIconEnabledByDefault => !featureChromeAutofill;

  @override
  EnvSecrets? get secrets => EnvSecrets.nullSecrets;
}
