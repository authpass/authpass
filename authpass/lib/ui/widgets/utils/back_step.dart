import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Handles Back before it leaves the page around it, while [enabled].
///
/// Like an open drawer. Several of them on a page go in the order in which they
/// were enabled, the last one first.
class BackStep extends StatefulWidget {
  const BackStep({
    super.key,
    required this.enabled,
    required this.onBack,
    required this.child,
  });

  final bool enabled;
  final VoidCallback onBack;
  final Widget child;

  @override
  State<BackStep> createState() => _BackStepState();
}

class _BackStepState extends State<BackStep> {
  ModalRoute<Object?>? _route;
  LocalHistoryEntry? _entry;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route) {
      // The old route went away with its navigator, together with the entry.
      _route = route;
      _entry = null;
    }
    _update();
  }

  @override
  void didUpdateWidget(BackStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  @override
  void dispose() {
    final entry = _entry;
    _entry = null;
    if (entry != null && _route?.isActive == true) {
      // This rebuilds the page, which is not possible right now.
      final route = _route;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (route?.isActive == true) {
          entry.remove();
        }
      });
    }
    super.dispose();
  }

  void _update() {
    if (_scheduled || widget.enabled == (_entry != null)) {
      return;
    }
    _scheduled = true;
    // This rebuilds the page, which is not possible while it is built.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) {
        _apply();
      }
    });
  }

  void _apply() {
    final route = _route;
    if (route == null || widget.enabled == (_entry != null)) {
      return;
    }
    if (widget.enabled) {
      late final LocalHistoryEntry entry;
      entry = LocalHistoryEntry(
        impliesAppBarDismissal: false,
        onRemove: () {
          if (_entry != entry) {
            return;
          }
          _entry = null;
          if (mounted) {
            widget.onBack();
            // There can be more to go back to.
            setState(() {});
            _update();
            // Whoever is around this only knows after the next frame whether
            // there is something else to go back to.
            SchedulerBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _notify();
              }
            });
          }
        },
      );
      _entry = entry;
      route.addLocalHistoryEntry(entry);
    } else {
      final entry = _entry!;
      _entry = null;
      entry.remove();
    }
    _notify();
  }

  /// Flutter does not tell Android about these, so Back would close the app.
  void _notify() => NavigationNotification(
    canHandlePop: _route?.willHandlePopInternally ?? false,
  ).dispatch(context);

  @override
  Widget build(BuildContext context) => widget.child;
}
