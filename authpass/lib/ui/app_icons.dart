import 'package:flutter/widgets.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:material_symbols_icons/symbols.dart';

/// The icons of the app, named by what they mean. One meaning has one icon.
///
/// All are Material Symbols Rounded. Only logos of other companies come from
/// Font Awesome, because Material Symbols has none.
abstract final class AppIcons {
  static const IconData add = Symbols.add_rounded;
  static const IconData addField = Symbols.add_circle_rounded;
  static const IconData address = Symbols.alternate_email_rounded;
  static const IconData appearance = Symbols.palette_rounded;
  static const IconData attachment = Symbols.attach_file_rounded;
  static const IconData autofill = Symbols.password_rounded;
  static const IconData autofillOff = Symbols.block_rounded;
  static const IconData back = Symbols.arrow_back_rounded;
  static const IconData backApple = Symbols.arrow_back_ios_new_rounded;
  static const IconData biometric = Symbols.fingerprint_rounded;
  static const IconData bug = Symbols.bug_report_rounded;
  static const IconData check = Symbols.check_rounded;
  static const IconData checkCircle = Symbols.check_circle_rounded;
  static const IconData chevronRight = Symbols.chevron_right_rounded;
  static const IconData close = Symbols.close_rounded;
  static const IconData cloud = Symbols.cloud_rounded;
  static const IconData cloudOff = Symbols.cloud_off_rounded;
  static const IconData code = Symbols.code_rounded;
  static const IconData compare = Symbols.compare_arrows_rounded;
  static const IconData computer = Symbols.computer_rounded;
  static const IconData copy = Symbols.content_copy_rounded;
  static const IconData decrease = Symbols.remove_rounded;
  static const IconData delete = Symbols.delete_rounded;
  static const IconData deleteForever = Symbols.delete_forever_rounded;
  static const IconData devices = Symbols.devices_rounded;
  static const IconData download = Symbols.download_rounded;
  static const IconData drag = Symbols.drag_indicator_rounded;
  static const IconData edit = Symbols.edit_rounded;
  static const IconData email = Symbols.mail_rounded;
  static const IconData emailUnread = Symbols.mark_email_unread_rounded;
  static const IconData error = Symbols.error_rounded;
  static const IconData exit = Symbols.logout_rounded;
  static const IconData expandLess = Symbols.expand_less_rounded;
  static const IconData expandMore = Symbols.expand_more_rounded;
  static const IconData export = Symbols.output_rounded;
  static const IconData extension = Symbols.extension_rounded;
  static const IconData favorite = Symbols.star_rounded;
  static const IconData field = Symbols.label_rounded;
  static const IconData file = Symbols.draft_rounded;
  static const IconData filePdf = Symbols.picture_as_pdf_rounded;
  static const IconData filter = Symbols.filter_alt_rounded;
  static const IconData folder = Symbols.folder_rounded;
  static const IconData forward = Symbols.forward_rounded;
  static const IconData generate = Symbols.casino_rounded;
  static const IconData groups = Symbols.category_rounded;
  static const IconData help = Symbols.help_rounded;
  static const IconData history = Symbols.history_rounded;
  static const IconData hidden = Symbols.visibility_off_rounded;
  static const IconData identity = Symbols.badge_rounded;
  static const IconData history = Symbols.history_rounded;
  static const IconData import = Symbols.input_rounded;
  static const IconData info = Symbols.info_rounded;
  static const IconData key = Symbols.key_rounded;
  static const IconData keyboard = Symbols.keyboard_rounded;
  static const IconData language = Symbols.translate_rounded;
  static const IconData link = Symbols.link_rounded;
  static const IconData linkOff = Symbols.link_off_rounded;
  static const IconData image = Symbols.image_rounded;
  static const IconData localFile = Symbols.hard_drive_rounded;
  static const IconData lock = Symbols.lock_rounded;
  static const IconData lockTimer = Symbols.lock_clock_rounded;
  static const IconData mailbox = Symbols.inbox_rounded;
  static const IconData memory = Symbols.memory_rounded;
  static const IconData menu = Symbols.menu_rounded;
  static const IconData more = Symbols.more_vert_rounded;
  static const IconData moveDown = Symbols.arrow_downward_rounded;
  static const IconData moveTo = Symbols.drive_file_move_rounded;
  static const IconData moveUp = Symbols.arrow_upward_rounded;
  static const IconData newFolder = Symbols.create_new_folder_rounded;
  static const IconData open = Symbols.open_in_new_rounded;
  static const IconData openFile = Symbols.folder_open_rounded;
  static const IconData passkey = Symbols.passkey_rounded;
  static const IconData paste = Symbols.content_paste_rounded;
  static const IconData people = Symbols.group_rounded;
  static const IconData memorize = Symbols.psychology_rounded;
  static const IconData paper = Symbols.edit_note_rounded;
  static const IconData phone = Symbols.smartphone_rounded;
  static const IconData protect = Symbols.enhanced_encryption_rounded;
  static const IconData qrCode = Symbols.qr_code_rounded;
  static const IconData qrCodeScan = Symbols.qr_code_scanner_rounded;
  static const IconData refresh = Symbols.refresh_rounded;
  static const IconData remove = Symbols.remove_circle_rounded;
  static const IconData restore = Symbols.restore_from_trash_rounded;
  static const IconData rowSize = Symbols.density_medium_rounded;
  static const IconData save = Symbols.save_rounded;
  static const IconData screenshots = Symbols.photo_camera_rounded;
  static const IconData search = Symbols.search_rounded;
  static const IconData security = Symbols.shield_rounded;
  static const IconData selected = Symbols.radio_button_checked_rounded;
  static const IconData settings = Symbols.settings_rounded;
  static const IconData share = Symbols.share_rounded;
  static const IconData signIn = Symbols.login_rounded;
  static const IconData signOut = Symbols.logout_rounded;
  static const IconData statistics = Symbols.bar_chart_rounded;
  static const IconData support = Symbols.support_rounded;
  static const IconData swap = Symbols.swap_vert_rounded;
  static const IconData swipeLeft = Symbols.arrow_left_alt_rounded;
  static const IconData swipeRight = Symbols.arrow_right_alt_rounded;
  static const IconData sync = Symbols.sync_rounded;
  static const IconData tap = Symbols.touch_app_rounded;
  static const IconData textSize = Symbols.format_size_rounded;
  static const IconData theme = Symbols.lightbulb_rounded;
  static const IconData threads = Symbols.account_tree_rounded;
  static const IconData time = Symbols.schedule_rounded;
  static const IconData timer = Symbols.timer_rounded;
  static const IconData tour = Symbols.route_rounded;
  static const IconData unprotect = Symbols.no_encryption_rounded;
  static const IconData unselected = Symbols.radio_button_unchecked_rounded;
  static const IconData update = Symbols.update_rounded;
  static const IconData upgrade = Symbols.upgrade_rounded;
  static const IconData user = Symbols.account_circle_rounded;
  static const IconData visible = Symbols.visibility_rounded;
  static const IconData warning = Symbols.warning_rounded;
  static const IconData weakPassword = Symbols.lock_open_rounded;
  static const IconData website = Symbols.language_rounded;
}

/// Keeps about 19 MB out of every release.
///
/// A release build reduces an icon font to the icons which are used, but it
/// ships the whole font if there are none. So this uses one icon of each style
/// which comes with the packages and which the app doesn't need.
void shrinkUnusedIconFonts() {
  Object.hashAll(const [
    Symbols.add,
    Symbols.add_sharp,
    FontAwesomeIcons.solidCircle,
    FontAwesomeIcons.circle,
  ]);
}
