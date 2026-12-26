import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/entry_avatar.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/text_sort.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openapi_base/openapi_base.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// An email address of AuthPass Cloud, and the entry which uses it.
class OwnAddress {
  OwnAddress(this.mailbox, this.entry);

  final Mailbox mailbox;

  /// Null if there is none, or if its vault is not open.
  final KdbxEntry? entry;

  @NonNls
  String get address => mailbox.address;

  bool get isOff => mailbox.isDisabled;

  late final String name =
      entry?.label?.trim().nullIfBlank() ??
      mailbox.label.trim().nullIfBlank() ??
      address.split(nonNls('@')).first;

  /// The websites which are expected to write to this.
  late final List<String> websites =
      entry?.unprotectedAutofillUrls.toList() ?? const [];
}

/// The addresses and the mail which were loaded so far.
class MailOverview {
  MailOverview({required this.addresses, required this.mail});

  /// Sorted by name. Null until they are loaded.
  final List<OwnAddress>? addresses;

  final EmailMessageList mail;

  late final Map<ApiUuid, OwnAddress> _byId = {
    for (final address in addresses ?? const <OwnAddress>[]) ...{
      address.mailbox.id: address,
    },
  };

  OwnAddress? addressOf(EmailMessage message) =>
      // Its name says entry, but it is the id of the address.
      _byId[message.mailboxEntryUuid];

  OwnAddress? find(@NonNls String address) =>
      addresses?.firstWhereOrNull((other) => other.address == address);

  Iterable<EmailMessage> mailTo(OwnAddress address) => mail.messages.where(
    (message) => message.mailboxEntryUuid == address.mailbox.id,
  );

  int unreadOf(OwnAddress address) =>
      mailTo(address).where((message) => !message.isRead).length;
}

/// Rebuilds when the mail or the addresses change.
class MailBuilder extends StatefulWidget {
  const MailBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, MailOverview overview) builder;

  @override
  State<MailBuilder> createState() => _MailBuilderState();
}

class _MailBuilderState extends State<MailBuilder> {
  AuthPassCloudBloc? _bloc;
  late ValueStream<MailboxList> _mailboxes;
  late Stream<Object?> _changes;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bloc = context.watch<AuthPassCloudBloc>();
    if (bloc != _bloc) {
      _bloc = bloc;
      _mailboxes = bloc.mailboxList;
      _changes = Rx.merge<Object?>([
        // Without them the mail is still there, only without names.
        _mailboxes.cast<Object?>().onErrorReturn(null),
        bloc.messageList,
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kdbxBloc = context.watch<KdbxBloc>();
    // Tells when vaults are opened or closed.
    context.watch<OpenedKdbxFiles>();
    return StreamBuilder<Object?>(
      stream: _changes,
      builder: (context, _) {
        kdbxBloc.clearEntryByUuidLookup();
        final addresses = _mailboxes.valueOrNull?.mailboxes
            ?.map(
              (mailbox) => OwnAddress(
                mailbox,
                mailbox.entryUuid.isEmpty
                    ? null
                    : kdbxBloc.findEntryByUuid(mailbox.entryUuid),
              ),
            )
            .sortedBy((address) => foldForSorting(address.name));
        return widget.builder(
          context,
          MailOverview(addresses: addresses, mail: _bloc!.messageList.value),
        );
      },
    );
  }
}

/// The picture of the entry which uses an address, or an @.
class OwnAddressAvatar extends StatelessWidget {
  const OwnAddressAvatar({
    super.key,
    required this.address,
    this.size = 40,
    this.isSelected = false,
  });

  final OwnAddress? address;
  final double size;

  /// Whether this is on the color of something selected.
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    if (address?.entry case final entry?) {
      return EntryAvatar(
        vm: EntryViewModel(entry, context.watch<KdbxBloc>()),
        size: size,
        isSelected: isSelected,
      );
    }
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? colors.surface : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(size * 0.27),
        ),
        child: Icon(
          AppIcons.address,
          size: size * 0.6,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }
}
