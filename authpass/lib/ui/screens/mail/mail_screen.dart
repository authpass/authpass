import 'dart:async';
import 'dart:math' as math;

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/mail_places.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/mail/address_card.dart';
import 'package:authpass/ui/screens/mail/mail_actions.dart';
import 'package:authpass/ui/screens/mail/mail_overview.dart';
import 'package:authpass/ui/screens/mail/mail_reader.dart';
import 'package:authpass/ui/screens/mail/mail_tile.dart';
import 'package:authpass/ui/screens/mail/mail_time.dart';
import 'package:authpass/ui/screens/mail/new_address_dialog.dart';
import 'package:authpass/utils/mail_content.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:clock/clock.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openapi_base/openapi_base.dart';
import 'package:provider/provider.dart';

final _logger = Logger('mail_screen');

/// The mail of AuthPass Cloud, as a section of the main screen.
class MailScreen extends StatefulWidget {
  const MailScreen({super.key, required this.layout});

  final MainLayout layout;

  @override
  State<MailScreen> createState() => _MailScreenState();
}

class _MailScreenState extends State<MailScreen> with WidgetsBindingObserver {
  /// Somebody who waits for a code looks at this screen.
  static const _refreshInterval = Duration(seconds: 30);

  late final _bloc = context.read<AuthPassCloudBloc>();
  late final Timer _timer;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(_refreshInterval, (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) {
        _refresh();
      }
    });
    _refresh();
  }

  @override
  void dispose() {
    _timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    await _load(_bloc.refreshMessageList);
    if (mounted &&
        _error == null &&
        _bloc.mailboxList.valueOrNull?.mailboxes == null) {
      // They failed earlier, maybe for the same reason.
      _bloc.mailboxList.reload().ignore();
    }
  }

  Future<void> _load(Future<Object?> Function() load) async {
    Object? failure;
    try {
      await load();
    } catch (error, stackTrace) {
      _logger.warning('Unable to load mail.', error, stackTrace);
      failure = error;
    }
    if (mounted) {
      setState(() => _error = failure);
    }
  }

  void _retry() {
    setState(() => _error = null);
    _refresh();
  }

  @override
  Widget build(BuildContext context) => MailBuilder(builder: _build);

  Widget _build(BuildContext context, MailOverview overview) {
    final navigation = context.watch<AppNavigation>();
    final address = switch (navigation.mailAddress) {
      final address? => overview.find(address),
      null => null,
    };
    if (navigation.mailAddress != null &&
        address == null &&
        overview.addresses != null) {
      // It was deleted, maybe on another device.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && navigation.section == AppSection.mail) {
          navigation.showMail();
        }
      });
    }
    // The one in the list knows whether it was read meanwhile.
    final open = navigation.openMail;
    final message =
        overview.mail.messages
            .where((message) => message.id == open?.id)
            .firstOrNull ??
        open;
    final beside = widget.layout != MainLayout.phone;
    final list = _MailList(
      // Every place starts at the top.
      key: ValueKey(navigation.mailAddress),
      layout: widget.layout,
      overview: overview,
      address: address,
      openMail: message,
      error: _error,
      onRetry: _retry,
      onRefresh: () => _load(_bloc.reloadMessageList),
      onMore: () => _load(_bloc.loadMessageListMore),
    );
    if (!beside) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Visibility(
            visible: message == null,
            maintainState: true,
            child: list,
          ),
          if (message != null) ...[
            MailReader(
              message: message,
              overview: overview,
              onBack: navigation.back,
            ),
          ],
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final leftToRight = Directionality.of(context) == TextDirection.ltr;
        // One around both, or else each of them would show a message.
        return Scaffold(
          body: Row(
            children: [
              SizedBox(
                // Like the list of entries.
                width: math.min(384, constraints.maxWidth / 2),
                child: MediaQuery.removePadding(
                  context: context,
                  removeRight: leftToRight,
                  removeLeft: !leftToRight,
                  child: list,
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeLeft: leftToRight,
                  removeRight: !leftToRight,
                  child: message == null
                      ? _NoMailOpen(overview: overview)
                      : MailReader(message: message, overview: overview),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The inbox, or the mail to one address.
class _MailList extends StatefulWidget {
  const _MailList({
    super.key,
    required this.layout,
    required this.overview,
    required this.address,
    required this.openMail,
    required this.error,
    required this.onRetry,
    required this.onRefresh,
    required this.onMore,
  });

  final MainLayout layout;
  final MailOverview overview;

  /// Null for the inbox.
  final OwnAddress? address;
  final EmailMessage? openMail;
  final Object? error;
  final VoidCallback onRetry;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onMore;

  @override
  State<_MailList> createState() => _MailListState();
}

class _MailListState extends State<_MailList> {
  /// How long a mail counts as just arrived. Most codes don't last longer.
  static const _justArrived = Duration(hours: 1);
  static const _maxCards = 2;
  static const _maxLoaded = 5;

  /// Larger ones are loaded only if somebody opens them.
  static const _maxSize = 500 * 1024;

  /// What is in the mail which just arrived. Null until it is loaded.
  final _contents = <ApiUuid, MailContent?>{};

  /// Which mail has a card.
  var _inCards = <ApiUuid>{};

  bool _loadingMore = false;

  /// The new mail with a code, or with a link to the website of its entry.
  List<(EmailMessage, MailContent)> _findCards() {
    final from = clock.now().subtract(_justArrived);
    final cards = <(EmailMessage, MailContent)>[];
    final arrived = widget.overview.mail.messages
        .where(
          (mail) =>
              mail.createdAt.isAfter(from) &&
              (!mail.isRead ||
                  // It doesn't move away while somebody reads it beside this.
                  mail.id == widget.openMail?.id && _inCards.contains(mail.id)),
        )
        .take(_maxLoaded);
    for (final message in arrived) {
      if (!_contents.containsKey(message.id) && message.size <= _maxSize) {
        _contents[message.id] = null;
        _loadContent(message);
      }
      final content = _contents[message.id];
      if (content != null &&
          (content.code != null || _isTrusted(message, content.link)) &&
          cards.length < _maxCards) {
        cards.add((message, content));
      }
    }
    _inCards = {for (final (message, _) in cards) message.id};
    return cards;
  }

  bool _isTrusted(EmailMessage message, Uri? link) =>
      link != null &&
      belongsToWebsites(
            link.host,
            widget.overview.addressOf(message)?.websites ?? const [],
          ) ==
          true;

  Future<void> _loadContent(EmailMessage message) async {
    try {
      final mail = await context.read<AuthPassCloudBloc>().loadMail(message);
      if (mounted) {
        setState(() => _contents[message.id] = mail.content);
      }
    } catch (error, stackTrace) {
      // The mail is in the list, and tells more when it is opened.
      _logger.warning('Unable to look into new mail.', error, stackTrace);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore) {
      return;
    }
    setState(() => _loadingMore = true);
    await widget.onMore();
    if (mounted) {
      setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final address = widget.address;
    final rows = address == null ? _inbox(context) : _toAddress(address);
    return Scaffold(
      appBar: _buildAppBar(context),
      body: RefreshIndicator(
        onRefresh: widget.onRefresh,
        child: rows == null
            ? CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _nothing(context),
                  ),
                ],
              )
            : ListView.builder(
                padding: const EdgeInsets.only(bottom: 16),
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: rows.length,
                itemBuilder: (context, index) => rows[index](context),
              ),
      ),
    );
  }

  AppBar _buildAppBar(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final navigation = context.read<AppNavigation>();
    final showsPlaces = widget.layout == MainLayout.panel;
    final canGoBack = !showsPlaces && navigation.mailAddress != null;
    final title = Text(
      widget.address?.name ?? loc.mailInbox,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
    );
    return AppBar(
      automaticallyImplyLeading: false,
      centerTitle: false,
      titleSpacing: canGoBack ? 0 : 8,
      scrolledUnderElevation: 0,
      leading: canGoBack ? BackButton(onPressed: navigation.back) : null,
      title: showsPlaces
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: title,
            )
          : PlaceTitle(
              title: title,
              tooltip: loc.mailShowPlaces,
              onTap: () => showMailPlaces(context),
            ),
      actions: [
        PopupMenuButton<VoidCallback>(
          icon: const Icon(AppIcons.more),
          tooltip: loc.mailAccountMenu,
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            PopupMenuItem(
              value: () => showNewAddress(context),
              child: ListTile(
                leading: const Icon(AppIcons.add),
                title: Text(loc.mailNewAddress),
              ),
            ),
            PopupMenuItem(
              value: () => signOutOfCloud(context),
              child: ListTile(
                leading: const Icon(AppIcons.signOut),
                title: Text(loc.mailSignOut),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Instead of an empty inbox.
  Widget _nothing(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (!widget.overview.mail.hasMore) {
      return _Empty(
        icon: AppIcons.mailbox,
        title: loc.mailEmptyTitle,
        text: loc.mailEmptyBody,
        action: FilledButton.icon(
          icon: const Icon(AppIcons.add),
          label: Text(loc.mailNewAddress),
          onPressed: () => showNewAddress(context),
        ),
      );
    }
    return Center(
      child: switch (widget.error) {
        final error? => LoadingFailed(error: error, onRetry: widget.onRetry),
        null => const CircularProgressIndicator(),
      },
    );
  }

  Widget _tile(EmailMessage message, {MailContent? content}) => MailTile(
    key: ValueKey(message.id),
    message: message,
    address: widget.overview.addressOf(message),
    isSelected: message.id == widget.openMail?.id,
    inAddress: widget.address != null,
    content: content,
    onTap: () => context.read<AppNavigation>().setOpenMail(message),
  );

  /// Null if there is nothing to show.
  List<WidgetBuilder>? _inbox(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final mail = widget.overview.mail;
    if (mail.messages.isEmpty) {
      return null;
    }
    final cards = _findCards();
    final rows = <WidgetBuilder>[
      if (cards.isNotEmpty) ...[
        (_) => _DayHeading(loc.mailJustArrived),
        for (final (message, content) in cards) ...[
          (_) => _tile(message, content: content),
        ],
      ],
    ];
    String? day;
    for (final message in mail.messages) {
      if (_inCards.contains(message.id)) {
        continue;
      }
      final itsDay = mailDay(context, message.createdAt);
      if (itsDay != day) {
        day = itsDay;
        rows.add((_) => _DayHeading(itsDay));
      }
      rows.add((_) => _tile(message));
    }
    if (mail.hasMore) {
      rows.add(
        (_) => widget.error == null || _loadingMore
            ? _More(key: ObjectKey(mail), onVisible: _loadMore)
            : LoadingFailed(error: widget.error!, onRetry: _loadMore),
      );
    }
    return rows;
  }

  List<WidgetBuilder> _toAddress(OwnAddress address) {
    final loc = AppLocalizations.of(context);
    final messages = widget.overview.mailTo(address).toList();
    return [
      (_) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: AddressCard(address: address, overview: widget.overview),
      ),
      if (messages.isNotEmpty) ...[
        (_) => _DayHeading(loc.navMail),
        for (final message in messages) ...[
          (_) => _tile(message),
        ],
      ],
      if (widget.overview.mail.hasMore) ...[
        (_) => Padding(
          padding: const EdgeInsets.all(12),
          child: Center(
            child: switch (widget.error) {
              _ when _loadingMore => const CircularProgressIndicator(),
              final error? => LoadingFailed(error: error, onRetry: _loadMore),
              null => TextButton(
                onPressed: _loadMore,
                child: Text(loc.mailOlder),
              ),
            },
          ),
        ),
      ] else if (messages.isEmpty) ...[
        (_) => _Empty(
          icon: AppIcons.email,
          title: loc.mailAddressEmptyTitle,
          text: loc.mailAddressEmptyBody,
        ),
      ],
    ];
  }
}

/// Loads the next page as soon as somebody scrolls there.
class _More extends StatefulWidget {
  const _More({super.key, required this.onVisible});

  final VoidCallback onVisible;

  @override
  State<_More> createState() => _MoreState();
}

class _MoreState extends State<_More> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onVisible();
      }
    });
  }

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(24),
    child: Center(child: CircularProgressIndicator()),
  );
}

class _DayHeading extends StatelessWidget {
  const _DayHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      child: Semantics(
        // Screen readers read it by itself, not with the mail below.
        container: true,
        header: true,
        child: Text(
          text,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.icon,
    required this.title,
    required this.text,
    this.action,
  });

  final IconData icon;
  final String title;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 32, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                text,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (action case final action?) ...[
                const SizedBox(height: 20),
                action,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Fills the place of the mail beside the list while none is open.
class _NoMailOpen extends StatelessWidget {
  const _NoMailOpen({required this.overview});

  final MailOverview overview;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final messages = overview.mail.messages;
    return Scaffold(
      body: messages.isEmpty
          // The list says so.
          ? null
          : Center(
              // Low windows with large text.
              child: SingleChildScrollView(
                child: _Empty(
                  icon: AppIcons.email,
                  title: loc.mailUnreadCount(overview.mail.unread),
                  text: loc.mailChoose,
                ),
              ),
            ),
    );
  }
}
