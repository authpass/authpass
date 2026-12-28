import 'dart:async';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('cloud_address');

/// Has the email address which somebody is signed in with to AuthPass Cloud.
/// Null while it isn't known, and if nobody is signed in.
class CloudAddressBuilder extends StatefulWidget {
  const CloudAddressBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, String? address) builder;

  @override
  State<CloudAddressBuilder> createState() => _CloudAddressBuilderState();
}

class _CloudAddressBuilderState extends State<CloudAddressBuilder> {
  String? _address;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bloc = context.watch<AuthPassCloudBloc>();
    if (bloc.tokenStatus == TokenStatus.confirmed) {
      // Asks the server until it has answered once.
      unawaited(_load(bloc));
    } else {
      _address = null;
    }
  }

  Future<void> _load(AuthPassCloudBloc bloc) async {
    try {
      final address = await bloc.loadAccountEmail();
      if (mounted &&
          bloc.tokenStatus == TokenStatus.confirmed &&
          // Then the answer is for somebody who signed out meanwhile.
          address != null &&
          address != _address) {
        setState(() => _address = address);
      }
    } catch (error) {
      // Without details, which can have the address.
      _logger.info('Unable to load the address. ${error.runtimeType}');
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _address);
}
