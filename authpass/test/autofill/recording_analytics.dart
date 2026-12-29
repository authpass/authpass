import 'package:authpass/bloc/analytics.dart';
import 'package:flutter_test/flutter_test.dart';

class RecordingAnalytics extends Fake implements Analytics {
  final answers = <(IntegrationAction, IntegrationResult)>[];
  final settings = <UsageSetting, bool?>{};

  @override
  void trackIntegration(
    IntegrationAction action,
    IntegrationResult result, {
    String? chromeVersion,
  }) {
    answers.add((action, result));
    versions.add(chromeVersion);
  }

  final versions = <String?>[];

  @override
  void trackSetting(UsageSetting setting, bool? state) {
    settings[setting] = state;
  }
}
