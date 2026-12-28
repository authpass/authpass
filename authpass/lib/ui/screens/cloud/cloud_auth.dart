import 'package:authpass/ui/screens/cloud/cloud_sign_in.dart';
import 'package:material_ui/material_ui.dart';

/// Signs in to AuthPass Cloud. Returns true once somebody is signed in.
class AuthPassCloudAuthScreen extends StatelessWidget {
  const AuthPassCloudAuthScreen({
    super.key,
    this.replaces = false,
    this.email,
  });

  /// See [CloudSignIn.replaces].
  final bool replaces;

  /// See [CloudSignIn.email].
  final String? email;

  static MaterialPageRoute<bool?> route({
    bool replaces = false,
    String? email,
  }) => MaterialPageRoute<bool?>(
    settings: const RouteSettings(name: '/auth_pass_cloud_auth/'),
    builder: (_) => AuthPassCloudAuthScreen(replaces: replaces, email: email),
  );

  @override
  Widget build(BuildContext context) {
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    // Somebody can go back just before the link counts, or there is a message
    // on top of this page. So close this page, not just the one on top.
    void close({required bool isSignedIn}) {
      if (route == null || !route.isActive) {
        return;
      }
      if (route.isCurrent) {
        navigator.pop(isSignedIn);
      } else {
        navigator.removeRoute(route, isSignedIn);
      }
    }

    return CloudSignIn(
      replaces: replaces,
      email: email,
      onSignedIn: () => close(isSignedIn: true),
      onClose: () => close(isSignedIn: false),
    );
  }
}
