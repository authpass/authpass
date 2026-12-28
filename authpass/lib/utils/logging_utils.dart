import 'dart:io' as io;
import 'dart:isolate';

import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/private_log_file.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('logging_utils');

class LoggingUtils {
  factory LoggingUtils() => _instance;

  LoggingUtils._();

  static final _instance = LoggingUtils._();

  late final AsyncInitializingLogHandler<PrivateLogFileAppender>?
  _rotatingFileLogger = AuthPassPlatform.isWeb
      ? null
      : AsyncInitializingLogHandler<PrivateLogFileAppender>(
          builder: () async {
            await PathUtils.waitForRunAppFinished;
            final logsDir = await PathUtils().getLogDirectory();
            _logger.fine('Logging into $logsDir');
            return PrivateLogFileAppender.open(logsDir);
          },
        );

  List<io.File> get rotatingFileLoggerFiles =>
      _rotatingFileLogger?.delegatedLogHandler?.getAllLogFiles() ?? [];

  void setupLogging({bool fromMainIsolate = false}) {
    Logger.root.level = Level.ALL;
    PrintAppender(
      formatter: ConsoleLogFormatter(PrintAppender().formatter),
    ).attachToLogger(Logger.root);
    if (kIsWeb) {
      return;
    }
    if (fromMainIsolate) {
      _rotatingFileLogger?.attachToLogger(Logger.root);
    }
    final isolateDebug =
        '${Isolate.current.debugName} (${Isolate.current.hashCode})'; // NON-NLS
    _logger.info(
      'Running in isolate $isolateDebug ${Isolate.current.debugName} (${Isolate.current.hashCode})',
    );

    Isolate.current.addOnExitListener(
      RawReceivePort((dynamic val) {
        // ignore: avoid_print
        print(nonNls('exiting isolate $isolateDebug'));
      }).sendPort,
    );

    final exitPort = ReceivePort();
    exitPort.listen(
      (dynamic data) {
        _logger.info(
          'Exiting isolate $isolateDebug ${Isolate.current.debugName} (${Isolate.current.hashCode}',
        );
      },
      onDone: () {
        _logger.info('Done $isolateDebug');
      },
    );
    Isolate.current.addOnExitListener(
      exitPort.sendPort,
      response: nonNls('exit'),
    );
  }

  @NonNls
  static Future<Map<String, dynamic>> getDebugDeviceInfo() async {
    final di = DeviceInfoPlugin();
    if (AuthPassPlatform.isWeb) {
      return (await di.webBrowserInfo).importantInfo();
    }
    if (AuthPassPlatform.isAndroid) {
      return (await di.androidInfo).importantInfo();
    }
    if (AuthPassPlatform.isIOS) {
      return (await di.iosInfo).importantInfo();
    }
    if (AuthPassPlatform.isLinux) {
      return (await di.linuxInfo).importantInfo();
    }
    if (AuthPassPlatform.isWindows) {
      return (await di.windowsInfo).importantInfo();
    }
    if (AuthPassPlatform.isMacOS) {
      return (await di.macOsInfo).importantInfo();
    }
    return <String, dynamic>{
      'unknownPlatform': AuthPassPlatform.operatingSystem,
    };
  }
}

extension on AndroidDeviceInfo {
  @NonNls
  Map<String, dynamic> importantInfo() => <String, dynamic>{
    'id': id,
    'tags': tags,
    'type': type,
    'model': model,
    'board': board,
    'brand': brand,
    'device': device,
    'product': product,
    'display': display,
    'hardware': hardware,
    'version': version.importantInfo(),
    'manufacturer': manufacturer,
    'isPhysicalDevice': isPhysicalDevice,
  };
}

extension on AndroidBuildVersion {
  @NonNls
  Map<String, dynamic> importantInfo() => <String, dynamic>{
    'baseOS': baseOS,
    'sdkInt': sdkInt,
    'release': release,
    'codename': codename,
    'incremental': incremental,
    'previewSdkInt': previewSdkInt,
    'securityPatch': securityPatch,
  };
}

extension on IosDeviceInfo {
  @NonNls
  Map<String, dynamic> importantInfo() => <String, dynamic>{
    'model': model,
    'systemName': systemName,
    'systemVersion': systemVersion,
    'localizedModel': localizedModel,
    // The rest of utsname can contain the name of the device.
    'machine': utsname.machine,
  };
}

extension on WebBrowserInfo {
  @NonNls
  Map<String, dynamic> importantInfo() => <String, dynamic>{
    'userAgent': userAgent,
  };
}

extension on LinuxDeviceInfo {
  @NonNls
  Map<String, dynamic> importantInfo() => <String, dynamic>{
    'name': name,
    'version': version,
  };
}

extension on WindowsDeviceInfo {
  @NonNls
  Map<String, dynamic> importantInfo() => <String, dynamic>{
    'systemMemoryInMegabytes': systemMemoryInMegabytes,
  };
}

extension on MacOsDeviceInfo {
  @NonNls
  Map<String, dynamic> importantInfo() => <String, dynamic>{
    'arch': arch,
    'model': model,
    'osRelease': osRelease,
  };
}

/// The console shows everything except the links which open AuthPass.
///
/// `file_picker_writable` logs them, and at the end of a sign-in they contain
/// a code.
@visibleForTesting
class ConsoleLogFormatter extends LogRecordFormatter {
  const ConsoleLogFormatter(this._formatter);

  final LogRecordFormatter _formatter;

  @NonNls
  @override
  StringBuffer formatToStringBuffer(LogRecord rec, StringBuffer sb) {
    if (rec.loggerName != 'file_picker_writable') {
      return _formatter.formatToStringBuffer(rec, sb);
    }
    return sb..write(
      _formatter.format(rec).replaceAll(_link, 'handleUri <private>'),
    );
  }

  /// Not what resets the color at the end of the line.
  @NonNls
  static final _link = RegExp(r'handleUri[^\x1B\n]*');
}

class StringBufferWrapper with ChangeNotifier {
  final StringBuffer _buffer = StringBuffer();

  void writeln(String line) {
    _buffer.writeln(line);
    notifyListeners();
  }

  @override
  String toString() => _buffer.toString();
}

class MemoryAppender extends BaseLogAppender {
  MemoryAppender({this.minLevel = Level.ALL})
    : super(const DefaultLogRecordFormatter());

  final Level minLevel;
  final StringBufferWrapper log = StringBufferWrapper();

  @override
  void handle(LogRecord record) {
    if (record.level.value >= minLevel.value) {
      log.writeln(formatter.format(record));
    }
  }
}
