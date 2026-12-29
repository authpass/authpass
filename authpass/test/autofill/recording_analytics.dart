import 'package:authpass/bloc/analytics.dart';
import 'package:flutter_test/flutter_test.dart';

class RecordingAnalytics extends Fake implements Analytics {
  final answers = <(IntegrationAction, IntegrationResult)>[];
  final settings = <UsageSetting, bool?>{};

  @override
  void trackIntegration(IntegrationAction action, IntegrationResult result) {
    answers.add((action, result));
  }

  @override
  void trackSetting(UsageSetting setting, bool? state) {
    settings[setting] = state;
  }
}
