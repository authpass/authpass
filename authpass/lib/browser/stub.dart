import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:flutter/widgets.dart';

Widget attach(
  KdbxBloc bloc,
  GlobalKey<NavigatorState> navigator,
  Widget app,
) => app;

/// Only a Mac opens this page without Chrome.
Widget autofillPanel({required bool chromeFailed}) => const SizedBox.shrink();
