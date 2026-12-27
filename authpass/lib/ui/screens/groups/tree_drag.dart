import 'dart:async';

import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:flutter/gestures.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

/// Lets a mouse drag entries and groups to a [TreeDropTarget].
///
/// Only a mouse: a finger scrolls the list, and swipes a row to copy.
class TreeDraggable extends StatelessWidget {
  const TreeDraggable({
    super.key,
    required this.objects,
    required this.onTap,
    required this.child,
  });

  /// What to drag. Nothing if this can't be moved.
  final List<KdbxObject> objects;

  /// For a click during which the mouse moved a little.
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => objects.isEmpty
      ? child
      : _MouseDraggable(
          data: objects,
          onClick: onTap,
          // The list has a navigator of its own, which would cut it off.
          rootOverlay: true,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Padding(
            // Otherwise the mouse covers it.
            padding: const EdgeInsets.only(left: 12, top: 12),
            child: Builder(
              builder: (_) => _Dragged(
                label: GroupActions.of(context).describe(objects),
                theme: Theme.of(context),
              ),
            ),
          ),
          child: child,
        );
}

/// A button in a [TreeDraggable]. A click on it stays one, even if the mouse
/// moves a little.
class NotDraggable extends StatelessWidget {
  const NotDraggable({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    // This gets it before the row around it.
    onPointerDown: (event) => _MouseDragRecognizer.ignored = event.pointer,
    onPointerUp: (_) => _MouseDragRecognizer.ignored = null,
    onPointerCancel: (_) => _MouseDragRecognizer.ignored = null,
    child: child,
  );
}

class _Dragged extends StatelessWidget {
  const _Dragged({required this.label, required this.theme});

  final String label;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) => Material(
    color: theme.colorScheme.primary,
    borderRadius: BorderRadius.circular(10),
    elevation: 4,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onPrimary,
          ),
        ),
      ),
    ),
  );
}

class _MouseDraggable extends Draggable<List<KdbxObject>> {
  const _MouseDraggable({
    required super.data,
    required this.onClick,
    required super.rootOverlay,
    required super.dragAnchorStrategy,
    required super.feedback,
    required super.child,
  });

  final VoidCallback onClick;

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => _MouseDragRecognizer(onClick)..onStart = onStart;
}

/// Takes the mouse before the swipe of the row gets it, but only starts to
/// drag after a few pixels. Until then it is still a click.
class _MouseDragRecognizer extends MultiDragGestureRecognizer {
  _MouseDragRecognizer(this.onClick)
    : super(
        debugOwner: null,
        supportedDevices: const {PointerDeviceKind.mouse},
        allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
      );

  /// The pointer which is on a [NotDraggable].
  static int? ignored;

  final VoidCallback onClick;
  bool _isDisposed = false;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      event.pointer != ignored && super.isPointerAllowed(event);

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _MouseDragState(this, event.position, event.kind, gestureSettings);

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  @override
  String get debugDescription => 'mouse drag'; // NON-NLS
}

class _MouseDragState extends MultiDragPointerState {
  _MouseDragState(
    this._recognizer,
    super.initialPosition,
    super.kind,
    super.gestureSettings,
  );

  static const _dragDistance = 6;

  final _MouseDragRecognizer _recognizer;
  GestureMultiDragStartCallback? _start;
  bool _started = false;

  @override
  void checkForResolutionAfterMove() {
    if (_start != null) {
      _startIfFarEnough();
    } else if (pendingDelta!.distance > computeHitSlop(kind, gestureSettings)) {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) {
    _start = starter;
    _startIfFarEnough();
  }

  void _startIfFarEnough() {
    if (pendingDelta!.distance > _dragDistance) {
      _started = true;
      _start!(initialPosition);
    }
  }

  @override
  void dispose() {
    final wasClick = _start != null && !_started && !_recognizer._isDisposed;
    super.dispose();
    if (wasClick) {
      _recognizer.onClick();
    }
  }
}

/// Where something can be dropped, to move it into [group].
class TreeDropTarget extends StatefulWidget {
  const TreeDropTarget({
    super.key,
    required this.group,
    this.onLinger,
    required this.builder,
  });

  final KdbxGroup group;

  /// Called once the mouse stays here with something for a moment, to show
  /// the groups in this one.
  final VoidCallback? onLinger;

  /// Says whether what is dragged would go here.
  final Widget Function(BuildContext context, bool isTarget) builder;

  @override
  State<TreeDropTarget> createState() => _TreeDropTargetState();
}

class _TreeDropTargetState extends State<TreeDropTarget> {
  Timer? _linger;
  EdgeDraggingAutoScroller? _scroller;

  List<KdbxObject> _accepted(List<KdbxObject> objects) {
    final group = widget.group;
    final bin = group.file.recycleBin;
    if (group != bin && group.isInRecycleBin()) {
      return const [];
    }
    return [
      for (final object in objects) ...[
        if (TreeChange.canMove(object, group) &&
            (group != bin || !object.isInRecycleBin())) ...[
          object,
        ],
      ],
    ];
  }

  void _leave() {
    _linger?.cancel();
    _linger = null;
    _scroller?.stopAutoScroll();
    _scroller = null;
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DragTarget<List<KdbxObject>>(
    onWillAcceptWithDetails: (details) {
      _leave();
      _linger = Timer(
        const Duration(milliseconds: 700),
        () => widget.onLinger?.call(),
      );
      if (Scrollable.maybeOf(context) case final scrollable?) {
        _scroller = EdgeDraggingAutoScroller(scrollable, velocityScalar: 20);
      }
      return _accepted(details.data).isNotEmpty;
    },
    onMove: (details) => _scroller?.startAutoScrollIfNecessary(
      Rect.fromCenter(center: details.offset, width: 1, height: 40),
    ),
    onLeave: (_) => _leave(),
    onAcceptWithDetails: (details) {
      _leave();
      GroupActions.of(context).move(_accepted(details.data), widget.group);
    },
    builder: (context, candidates, _) =>
        widget.builder(context, candidates.isNotEmpty),
  );
}
