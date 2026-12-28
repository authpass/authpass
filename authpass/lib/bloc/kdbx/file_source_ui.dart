import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/utils/authpassicons.dart';
import 'package:flutter/widgets.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

sealed class IconDataWrapperBase {
  const IconDataWrapperBase._();
  const factory IconDataWrapperBase.iconData(IconData iconData) =
      IconDataWrapper;
  const factory IconDataWrapperBase.faIconData(FaIconData faIconData) =
      FaIconDataWrapper;

  Widget widget({Color? color, double? size});
}

class IconDataWrapper extends IconDataWrapperBase {
  const IconDataWrapper(this.iconData) : super._();

  final IconData iconData;

  @override
  Widget widget({Color? color, double? size}) =>
      Icon(iconData, color: color, size: size);
}

class FaIconDataWrapper extends IconDataWrapperBase {
  const FaIconDataWrapper(this.faIconData) : super._();

  final FaIconData faIconData;

  @override
  Widget widget({Color? color, double? size}) =>
      FaIcon(faIconData, color: color, size: size);
}

extension FileSourceIconUi on FileSourceIcon {
  IconDataWrapperBase get iconData {
    switch (this) {
      case FileSourceIcon.dropbox:
        return const .faIconData(FontAwesomeIcons.dropbox);
      case FileSourceIcon.googleDrive:
        return const .faIconData(FontAwesomeIcons.googleDrive);
      case FileSourceIcon.webDav:
        return const .iconData(AppIcons.cloud);
      case FileSourceIcon.oneDrive:
        return const .faIconData(FontAwesomeIcons.microsoft);
      case FileSourceIcon.hdd:
        return const .iconData(AppIcons.localFile);
      case FileSourceIcon.externalLink:
        return const .iconData(AppIcons.link);
      case FileSourceIcon.authPass:
        return const .iconData(AuthPassIcons.AuthPassLogo);
    }
    // throw StateError('Invalid icon: $this');
  }
}
