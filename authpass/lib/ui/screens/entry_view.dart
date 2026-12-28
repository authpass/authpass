import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/entry_actions.dart';
import 'package:authpass/ui/screens/entry_code.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/entry_passkey.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/screens/history/history_screen.dart';
import 'package:authpass/ui/screens/hud.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/earlier_values.dart';
import 'package:authpass/ui/widgets/entry_avatar.dart';
import 'package:authpass/ui/widgets/entry_values.dart';
import 'package:authpass/ui/widgets/key_shape.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/ui/widgets/shortcut/shortcuts.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:flutter/semantics.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Shows an entry for reading and copying, without a way to change it by
/// accident. The user name, the password and the code are the key.
class EntryView extends StatefulWidget {
  const EntryView({
    super.key,
    required this.vm,
    required this.onEdit,
    this.onAddWebsite,
  });

  final EntryViewModel vm;

  /// Null if nothing can be changed here.
  final VoidCallback? onEdit;

  /// Null if there is no point in adding one, as in the recycle bin.
  final VoidCallback? onAddWebsite;

  @override
  State<EntryView> createState() => _EntryViewState();
}

class _EntryViewState extends State<EntryView> {
  static final _notesKey = KdbxKey('Notes'); // NON-NLS
  static final _scheme = RegExp(r'^https?://');
  static final _trailingSlash = RegExp(r'/$');

  final _revealed = <KdbxKey>{};
  KdbxKey? _copied;
  Timer? _copiedTimer;
  IntentActionRegistration? _shortcuts;
  late CommonFields _commonFields;

  KdbxEntry get _entry => widget.vm.entry;

  KdbxKey? get _codeKey => KdbxTotp.preferredField(_entry.getString);

  /// Null if the value is missing or damaged.
  String? _text(KdbxKey key) {
    try {
      return _entry.getString(key)?.getText();
    } on FormatException {
      return null;
    }
  }

  bool _isProtected(KdbxKey key) =>
      key == _commonFields.password.key ||
      _entry.getString(key) is ProtectedValue;

  String _label(KdbxKey key) {
    if (_commonFields.isTotp(key)) {
      return AppLocalizations.of(context).entryCode;
    }
    return _commonFields[key]?.displayName ?? key.key;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _commonFields = Provider.of<CommonFields>(context);
    _shortcuts?.dispose();
    _shortcuts = Provider.of<KeyboardShortcutEvents>(context).registerActions({
      EditEntryIntent: CallbackAction(
        onInvoke: (_) => widget.onEdit?.call(),
      ),
      CopyPasswordIntent: CallbackAction(
        onInvoke: (_) {
          if (!copySelectedText(context)) {
            _copy(_commonFields.password.key);
          }
          return null;
        },
      ),
      CopyUsernameIntent: CallbackAction(
        onInvoke: (_) => _copy(_commonFields.userName.key),
      ),
      CopyTotpIntent: CallbackAction(
        onInvoke: (_) => _copy(_codeKey ?? _commonFields.otp.key),
      ),
      CopyUrlIntent: CallbackAction(
        onInvoke: (_) => _copy(_commonFields.url.key),
      ),
      OpenUrlIntent: CallbackAction(
        onInvoke: (_) {
          final url = _text(_commonFields.url.key);
          if (url != null && url.isNotEmpty) {
            openEntryUrl(context, url);
          }
          return null;
        },
      ),
    });
  }

  @override
  void dispose() {
    _shortcuts?.dispose();
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy(KdbxKey key) async {
    final loc = AppLocalizations.of(context);
    final label = _label(key);
    final String? text;
    if (_commonFields.isTotp(key) && KdbxTotp.hasValue(_entry.getString(key))) {
      text = EntryCode.read(_entry.getString, key).totp?.code;
      if (text == null) {
        // The entry already says what is wrong with it.
        return;
      }
    } else {
      text = _text(key);
    }
    if (text == null || text.isEmpty) {
      context.showSnackBar(loc.copiedFieldEmpty(label));
      return;
    }
    await copyText(
      text,
      isSecret: _commonFields.isSecret(key, _entry.getString(key)),
    );
    if (!mounted) {
      return;
    }
    if (key == _commonFields.password.key) {
      context.events.trackCopyPassword(action: nonNls('view'));
    } else if (key == _commonFields.userName.key) {
      context.events.trackCopyUsername(action: nonNls('view'));
    }
    setState(() => _copied = key);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(
      const Duration(seconds: 2),
      () => setState(() => _copied = null),
    );
    await SemanticsService.sendAnnouncement(
      View.of(context),
      loc.copiedFieldToClipboard(label),
      Directionality.of(context),
    );
  }

  void _toggle(KdbxKey key) => setState(() {
    if (!_revealed.remove(key)) {
      _revealed.add(key);
    }
  });

  /// Offers what is needed less often, at the place of a right click or a long
  /// press.
  Future<void> _showMenu(KdbxKey key, Offset position) async {
    final loc = AppLocalizations.of(context);
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(position) & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: () => _copy(key),
          child: ListTile(
            leading: const Icon(AppIcons.copy),
            title: Text(loc.entryCopyValue(_label(key))),
          ),
        ),
        if (!_commonFields.isTotp(key)) ...[
          PopupMenuItem(
            value: () => FullScreenHud.show(
              context,
              (_) => FullScreenHud(value: _text(key) ?? CharConstants.empty),
            ),
            child: ListTile(
              leading: const Icon(AppIcons.qrCode),
              title: Text(loc.fieldPresent),
            ),
          ),
        ],
      ],
    );
    if (mounted) {
      action?.call();
    }
  }

  Widget _withMenu(KdbxKey key, Widget child) => GestureDetector(
    excludeFromSemantics: true,
    onSecondaryTapUp: (details) => _showMenu(key, details.globalPosition),
    onLongPressStart: (details) => _showMenu(key, details.globalPosition),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final codeKey = _codeKey;
    final urlKey = _commonFields.url.key;
    final urlInKey =
        codeKey == null &&
        !_isProtected(urlKey) &&
        _text(urlKey)?.isNotEmpty == true;
    final inKey = {
      _commonFields.title.key,
      _commonFields.userName.key,
      _commonFields.password.key,
      ?codeKey,
      if (urlInKey) ...{urlKey},
      // Only says how to read the seed.
      if (KdbxTotp.hasValue(_entry.getString(KdbxTotp.seed))) ...{
        KdbxTotp.settings,
      },
    };
    final keys = _entry.stringEntries
        .map((e) => e.key)
        .where(
          (key) =>
              !inKey.contains(key) &&
              !KdbxPasskey.isField(key) &&
              !_entry.getString(key).isNullOrEmpty(),
        )
        .toList();
    // What it was before belongs right below each value. The other codes would
    // have the same.
    final lines = [
      // The website comes first, wherever it is stored.
      for (final key in keys.where((key) => key == urlKey)) ...[
        _withEarlier(FieldPart(key), _line(key)),
      ],
      if (widget.vm.passkey case final passkey?) ...[
        _withEarlier(const PasskeyPart(), _passkeyLine(passkey)),
      ],
      for (final key in keys.where((key) => key != urlKey)) ...[
        _commonFields.isTotp(key)
            ? _line(key)
            : _withEarlier(FieldPart(key), _line(key)),
      ],
    ];
    final removed = [
      for (final part in EntryPart.of(_entry.versions)) ...[
        if (!part.isIn(_entry) &&
            part is! AttachmentPart &&
            !_isInKey(part) &&
            _entry.earlierValues(part).isNotEmpty) ...[
          part,
        ],
      ],
    ];
    return SingleChildScrollView(
      child: SafeArea(
        top: false,
        left: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(
                    vm: widget.vm,
                    canMove: widget.onEdit != null,
                  ),
                  const SizedBox(height: 20),
                  KeyShape(
                    top: _valueBand(
                      _commonFields.userName.key,
                      KeyBandPosition.top,
                    ),
                    middle: _valueBand(
                      _commonFields.password.key,
                      KeyBandPosition.middle,
                    ),
                    bottom: codeKey != null
                        ? _codeBand(codeKey)
                        : urlInKey
                        ? _websiteBand(urlKey)
                        : _entry.getString(urlKey).isNullOrEmpty()
                        ? _addWebsiteBand(urlKey)
                        : null,
                  ),
                  const SizedBox(height: 4),
                  _earlier(FieldPart(_commonFields.password.key)),
                  _earlier(FieldPart(_commonFields.userName.key)),
                  _earlier(const CodePart()),
                  if (urlInKey) ...[_earlier(FieldPart(urlKey))],
                  const SizedBox(height: 8),
                  for (final (i, line) in lines.indexed) ...[
                    if (i > 0) ...[const _LineDivider()],
                    line,
                  ],
                  for (final part in removed) ...[_earlier(part)],
                  ..._attachments(loc),
                  const SizedBox(height: 24),
                  _Footer(entry: _entry, hasHistory: widget.onEdit != null),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Whether what [part] was before is right below the key. The title is in
  /// neither place.
  bool _isInKey(EntryPart part) => switch (part) {
    CodePart() => true,
    FieldPart(:final key) =>
      key == _commonFields.title.key ||
          key == _commonFields.userName.key ||
          key == _commonFields.password.key,
    _ => false,
  };

  Widget _earlier(EntryPart part) => EarlierValues(
    key: ValueKey(part),
    entry: _entry,
    part: part,
    canChange: widget.onEdit != null,
    showsRecent: part == FieldPart(_commonFields.password.key),
  );

  Widget _withEarlier(EntryPart part, Widget line) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [line, _earlier(part)],
  );

  Widget _copyIcon(KdbxKey key) =>
      Icon(_copied == key ? AppIcons.check : AppIcons.copy, size: 20);

  Widget _bandLabel(KdbxKey key, String label) => Text(
    _copied == key ? AppLocalizations.of(context).entryCopied : label,
    // Always the same, because a screen reader would read out each second.
    semanticsLabel: _label(key),
    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
  );

  KeyBand _valueBand(KdbxKey key, KeyBandPosition position) {
    final loc = AppLocalizations.of(context);
    final label = _label(key);
    final isPassword = position == KeyBandPosition.middle;
    final isProtected = _isProtected(key);
    final isEmpty = _entry.getString(key).isNullOrEmpty();
    final text = isEmpty ? loc.entryValueNone : _text(key);
    final canCopy = !isEmpty && text != null;
    // A damaged value says so, and has nothing to show.
    final hidden = canCopy && isProtected && !_revealed.contains(key);
    return KeyBand(
      position: position,
      onTap: canCopy ? () => _copy(key) : null,
      onMenu: canCopy ? (position) => _showMenu(key, position) : null,
      tooltip: canCopy
          ? isPassword
                ? _tooltip<CopyPasswordIntent>(loc.entryCopyValue(label))
                : _tooltip<CopyUsernameIntent>(loc.entryCopyValue(label))
          : null,
      trailing: [
        if (canCopy) ...[
          if (isProtected) ...[_revealButton(key)],
          if (isPassword) ...[
            _CopyLabel(copied: _copied == key),
          ] else ...[
            _copyIcon(key),
          ],
        ],
      ],
      child: _bandText(
        key,
        label,
        hidden
            ? const HiddenValue(size: 20)
            : text != null && canCopy && isProtected
            ? SecretText(
                text,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              )
            : _FittedText(text ?? loc.entryValueUnreadable),
      ),
    );
  }

  Widget _bandText(KdbxKey key, String label, Widget value) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _bandLabel(key, label),
      const SizedBox(height: 2),
      value,
    ],
  );

  KeyBand _codeBand(KdbxKey key) {
    final canCopy = EntryCode.read(_entry.getString, key).totp != null;
    return KeyBand(
      position: KeyBandPosition.bottom,
      onTap: canCopy ? () => _copy(key) : null,
      onMenu: canCopy ? (position) => _showMenu(key, position) : null,
      tooltip: canCopy
          ? _tooltip<CopyTotpIntent>(
              AppLocalizations.of(context).entryCopyValue(_label(key)),
            )
          : null,
      child: _codeBandContent(key),
    );
  }

  Widget _codeBandContent(KdbxKey key) => EntryCodeBuilder(
    getString: _entry.getString,
    fieldKey: key,
    builder: (context, code) {
      final loc = AppLocalizations.of(context);
      final totp = code.totp;
      if (totp == null) {
        return _bandText(key, _label(key), Text(code.errorText(loc)));
      }
      return Row(
        children: [
          Expanded(
            child: _bandText(
              key,
              loc.entryCodeSeconds(totp.period - totp.elapsed),
              CodeText(
                code: totp.code,
                style: const TextStyle(
                  fontSize: 22,
                  height: 1.2,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          CodeRing(
            totp: totp,
            color: Theme.of(context).colorScheme.onKeyBottom,
          ),
          const SizedBox(width: 12),
          _copyIcon(key),
        ],
      );
    },
  );

  /// AutoFill finds a login by its website.
  KeyBand? _addWebsiteBand(KdbxKey key) {
    final onAddWebsite = widget.onAddWebsite;
    if (onAddWebsite == null) {
      return null;
    }
    return KeyBand(
      position: KeyBandPosition.bottom,
      onTap: onAddWebsite,
      trailing: const [Icon(AppIcons.add, size: 20)],
      child: _bandText(
        key,
        _label(key),
        _FittedText(AppLocalizations.of(context).entryAddWebsite),
      ),
    );
  }

  KeyBand _websiteBand(KdbxKey key) {
    final loc = AppLocalizations.of(context);
    final url = _text(key)!;
    return KeyBand(
      position: KeyBandPosition.bottom,
      onTap: () => openEntryUrl(context, url),
      onMenu: (position) => _showMenu(key, position),
      tooltip: _tooltip<OpenUrlIntent>(loc.entryOpenWebsite),
      trailing: [
        IconButton(
          icon: _copyIcon(key),
          tooltip: _tooltip<CopyUrlIntent>(loc.entryCopyValue(_label(key))),
          onPressed: () => _copy(key),
        ),
        const Icon(AppIcons.open, size: 20),
      ],
      child: _bandText(
        key,
        _label(key),
        Text(
          url
              .replaceFirst(_scheme, CharConstants.empty)
              .replaceFirst(_trailingSlash, CharConstants.empty),
          textDirection: valueDirection(url),
          textAlign: valueAlign(context),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            fontFeatures: AuthPassTheme.exactCharacters,
          ),
        ),
      ),
    );
  }

  String _tooltip<T extends Intent>(String label) =>
      AuthPassShortcut.tooltip<T>(context, label);

  Widget _revealButton(KdbxKey key) {
    final loc = AppLocalizations.of(context);
    final revealed = _revealed.contains(key);
    final label = _label(key);
    return IconButton(
      icon: Icon(revealed ? AppIcons.hidden : AppIcons.visible),
      tooltip: revealed ? loc.entryHideValue(label) : loc.entryShowValue(label),
      onPressed: () => _toggle(key),
    );
  }

  Widget _line(KdbxKey key) {
    final loc = AppLocalizations.of(context);
    final label = _label(key);
    if (_commonFields.isTotp(key)) {
      return EntryCodeBuilder(
        getString: _entry.getString,
        fieldKey: key,
        builder: (context, code) {
          final totp = code.totp;
          return _Line(
            label: totp == null
                ? label
                : loc.entryCodeSeconds(totp.period - totp.elapsed),
            semanticsLabel: label,
            copied: _copied == key,
            actions: [
              if (totp != null) ...[_copyButton(key)],
            ],
            child: totp == null
                ? Text(code.errorText(loc))
                : CodeText(code: totp.code),
          );
        },
      );
    }
    final text = _text(key);
    if (text == null) {
      return _Line(label: label, child: Text(loc.entryValueUnreadable));
    }
    final isProtected = _isProtected(key);
    final isUrl = key == _commonFields.url.key;
    final Widget value;
    if (isProtected) {
      value = _revealed.contains(key) ? SecretText(text) : const HiddenValue();
    } else if (key == _notesKey || text.contains(CharConstants.newLine)) {
      // Often only a part of it is needed.
      value = SelectableText(
        text,
        textDirection: valueDirection(text),
        textAlign: valueAlign(context),
        style: _Line.valueStyle(context),
      );
    } else {
      value = Text(
        text,
        textDirection: valueDirection(text),
        textAlign: valueAlign(context),
      );
    }
    return _withMenu(
      key,
      _Line(
        label: label,
        copied: _copied == key,
        actions: [
          if (isProtected) ...[_revealButton(key)],
          if (isUrl) ...[
            IconButton(
              icon: const Icon(AppIcons.open),
              tooltip: _tooltip<OpenUrlIntent>(loc.entryOpenWebsite),
              onPressed: () => openEntryUrl(context, text),
            ),
          ],
          _copyButton(key),
        ],
        child: value,
      ),
    );
  }

  Widget _copyButton(KdbxKey key) => IconButton(
    icon: Icon(_copied == key ? AppIcons.check : AppIcons.copy),
    tooltip: AppLocalizations.of(context).entryCopyValue(_label(key)),
    onPressed: () => _copy(key),
  );

  Widget _passkeyLine(EntryPasskey passkey) {
    final loc = AppLocalizations.of(context);
    return _Line(
      label: loc.entryPasskeyLabel,
      actions: [
        IconButton(
          icon: const Icon(AppIcons.info),
          tooltip: loc.entryPasskeyInfoTitle,
          onPressed: () => showPasskeyInfo(context, passkey),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(passkey.site ?? loc.entryPasskeyUnreadable),
          if (passkey.username.isNotEmpty) ...[
            Text(
              passkey.username,
              textDirection: valueDirection(passkey.username),
              textAlign: valueAlign(context),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _attachments(AppLocalizations loc) {
    final attachments = _entry.binaryEntries.toList();
    if (attachments.isEmpty) {
      return const [];
    }
    final theme = Theme.of(context);
    return [
      const SizedBox(height: 20),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Semantics(
          header: true,
          child: Text(loc.entryAttachments, style: theme.textTheme.titleSmall),
        ),
      ),
      for (final (i, attachment) in attachments.indexed) ...[
        if (i > 0) ...[const _LineDivider()],
        AttachmentTile(
          entry: _entry,
          attachment: attachment,
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        ),
      ],
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.vm, required this.canMove});

  final bool canMove;

  final EntryViewModel vm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    return Row(
      children: [
        EntryAvatar(vm: vm, size: 56),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  vm.label?.takeUnlessBlank() ?? loc.noTitle,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              _PlaceLine(vm: vm, canMove: canMove),
            ],
          ),
        ),
      ],
    );
  }
}

/// Says in which group the entry is, and moves it to another one.
class _PlaceLine extends StatelessWidget {
  const _PlaceLine({required this.vm, required this.canMove});

  final EntryViewModel vm;
  final bool canMove;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final entry = vm.entry;
    final parent = entry.parent;
    if (parent == null || !entry.isInTree) {
      return const SizedBox.shrink();
    }
    final actions = GroupActions.of(context);
    final isInTrash = entry.isInRecycleBin();
    final path = isInTrash
        ? loc.entryInTrash
        : [
            if (vm.kdbxBloc.openedFilesKdbx.length > 1) ...[
              actions.placeName(entry.file.body.rootGroup),
            ],
            ...groupPath(loc, parent),
          ].join(CharConstants.chevronRight);
    final hasGroup = isInTrash || parent.parent != null;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        if (path.isNotEmpty) ...[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasGroup) ...[
                IconTheme.merge(
                  data: IconThemeData(color: color),
                  child: SizedBox.square(
                    dimension: 18,
                    child: FittedBox(
                      child: isInTrash
                          ? const Icon(AppIcons.delete)
                          : GroupIcon(group: parent),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  path,
                  style: theme.textTheme.bodyMedium?.copyWith(color: color),
                ),
              ),
            ],
          ),
        ],
        if (canMove) ...[
          TextButton(
            style: TextButton.styleFrom(
              // In line with the title, if nothing is before it.
              padding: EdgeInsets.symmetric(horizontal: path.isEmpty ? 0 : 8),
              minimumSize: const Size(48, 40),
            ),
            onPressed: () => isInTrash
                ? actions.restore([entry])
                : actions.pickAndMove([entry]),
            child: Text(
              isInTrash
                  ? loc.restoreFromRecycleBinAction
                  : hasGroup
                  ? loc.selectionMove
                  : loc.entryPutInGroup,
            ),
          ),
        ],
      ],
    );
  }
}

/// Where the entry is stored and when it changed, which is rarely needed.
class _Footer extends StatelessWidget {
  const _Footer({required this.entry, required this.hasHistory});

  final KdbxEntry entry;

  /// Whether this leads to the history. Not where somebody just needs a login.
  final bool hasHistory;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final format = Provider.of<FormatUtils>(context);
    final changed = entry.times.lastModificationTime.get();
    final showsHistory =
        hasHistory && entry.history.isNotEmpty && changed != null;
    final versions = showsHistory ? entry.changeCount : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showsHistory) ...[
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            leading: const Icon(AppIcons.history),
            title: Text(
              loc.entryChangedAt(
                momentInSentence(context, changed, withTime: true),
              ),
            ),
            subtitle: versions > 0 ? Text(loc.entryVersions(versions)) : null,
            trailing: const Icon(AppIcons.chevronRight),
            onTap: () =>
                Navigator.of(context).push(EntryHistoryScreen.route(entry)),
          ),
          const SizedBox(height: 8),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: DefaultTextStyle.merge(
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                for (final (label, value) in [
                  (loc.entryVault, entry.file.body.meta.databaseName.get()),
                  if (!showsHistory) ...[
                    (
                      loc.entryChanged,
                      changed == null ? null : format.formatDateFull(changed),
                    ),
                  ],
                ]) ...[
                  if (value != null && value.isNotEmpty) ...[
                    Text(nonNls('$label: $value')),
                  ],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A name, a value and what can be done with it.
class _Line extends StatelessWidget {
  const _Line({
    required this.label,
    required this.child,
    this.semanticsLabel,
    this.copied = false,
    this.actions = const [],
  });

  final String label;
  final String? semanticsLabel;
  final bool copied;
  final Widget child;
  final List<Widget> actions;

  static TextStyle valueStyle(BuildContext context) => Theme.of(
    context,
  ).textTheme.bodyLarge!.copyWith(fontFeatures: AuthPassTheme.exactCharacters);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 20, end: 4),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      copied ? loc.entryCopied : label,
                      semanticsLabel: semanticsLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: copied
                            ? theme.colorScheme.success
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    DefaultTextStyle.merge(
                      style: valueStyle(context),
                      child: child,
                    ),
                  ],
                ),
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

class _LineDivider extends StatelessWidget {
  const _LineDivider();

  @override
  Widget build(BuildContext context) =>
      const Divider(height: 1, indent: 20, endIndent: 12);
}

/// As large as it fits in one line, so that a mail address does not break in
/// the middle of a word. What is still too long gets more lines.
class _FittedText extends StatelessWidget {
  const _FittedText(this.text);

  final String text;

  static const _style = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    fontFeatures: AuthPassTheme.exactCharacters,
  );

  /// Tried from left to right. The width is measured for each of them, because
  /// systems don't enlarge all sizes by the same factor.
  static const _sizes = [17.0, 16.5, 16.0, 15.5, 15.0, 14.5, 14.0, 13.5, 13.0];
  static const _sizeOfLines = 15.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Text(
      text,
      textDirection: valueDirection(text),
      textAlign: valueAlign(context),
      style: _style.copyWith(
        fontSize: _sizes.firstWhere(
          (size) => _widthOf(context, size) <= constraints.maxWidth,
          orElse: () => _sizeOfLines,
        ),
      ),
    ),
  );

  double _widthOf(BuildContext context, double size) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style
            .merge(_style)
            .copyWith(
              fontSize: size,
              // What Text does with this setting of the system.
              fontWeight: MediaQuery.boldTextOf(context)
                  ? FontWeight.bold
                  : null,
            ),
      ),
      textDirection: valueDirection(text),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}

/// What makes the whole band look like something to tap.
class _CopyLabel extends StatelessWidget {
  const _CopyLabel({required this.copied});

  final bool copied;

  /// What the band needs besides the word and the value: the paddings, both
  /// icons and the space around them.
  static const _otherWidth = 132.0;

  /// The word must leave most of the band to the value.
  static const _maxShare = 0.4;

  bool _hasRoomFor(BuildContext context, String word, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(
        text: word,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width <= (KeyShape.widthOf(context) - _otherWidth) * _maxShare;
  }

  @override
  Widget build(BuildContext context) {
    final word = AppLocalizations.of(context).entryCopyAction;
    final colors = Theme.of(context).colorScheme;
    final style = TextStyle(
      color: colors.keyMiddle,
      fontWeight: FontWeight.w600,
    );
    return ExcludeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: colors.onKeyMiddle,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              copied ? AppIcons.check : AppIcons.copy,
              size: 20,
              color: colors.keyMiddle,
            ),
            if (_hasRoomFor(context, word, style)) ...[
              const SizedBox(width: 8),
              Text(word, style: style),
            ],
          ],
        ),
      ),
    );
  }
}
