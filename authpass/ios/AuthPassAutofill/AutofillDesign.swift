import UIKit

/// The colors of lib/theme.dart.
enum AutofillColors {
  /// The same in dark mode, like in the app.
  static let brand = color(0x20245C)
  static let onBrand = UIColor.white
  static let onBrandSecondary = color(0xCDD2FF)
  static let keyTop = color(0x8790F0)
  static let keyMiddle = color(0xCDD2FF)
  static let keyBottom = color(0x6871DA)

  static let primary = color(0x4A52AE, dark: 0xB4BBFB)
  static let onPrimary = color(0xFFFFFF, dark: 0x1A1E55)
  static let primaryContainer = color(0xDDE0FA, dark: 0x2F3568)
  static let onPrimaryContainer = color(0x252B78, dark: 0xE3E6FF)
  static let errorContainer = color(0xF9DEDC, dark: 0x5C1F1B)
  static let onErrorContainer = color(0x8C1D18, dark: 0xFFDAD6)
  static let surface = color(0xFFFFFF, dark: 0x12131F)
  static let surfaceContainer = color(0xEFF0FC, dark: 0x1C1E30)
  static let onSurface = color(0x181A33, dark: 0xE9EAF6)
  static let onSurfaceVariant = color(0x565A78, dark: 0xA9ADCB)
  static let success = color(0x1C6B43, dark: 0x8ED8AE)

  private static func color(_ light: Int, dark: Int? = nil) -> UIColor {
    UIColor { traits in
      let value = traits.userInterfaceStyle == .dark ? dark ?? light : light
      return UIColor(
        red: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
        blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
  }
}

extension UIFont {
  /// Grows with the text size the user chose.
  static func autofill(_ style: TextStyle, _ weight: Weight = .regular) -> UIFont {
    let standard = UITraitCollection(preferredContentSizeCategory: .large)
    let size = UIFontDescriptor.preferredFontDescriptor(
      withTextStyle: style, compatibleWith: standard
    ).pointSize
    return UIFontMetrics(forTextStyle: style).scaledFont(
      for: .systemFont(ofSize: size, weight: weight))
  }
}

extension UILabel {
  convenience init(
    _ text: String?, _ style: UIFont.TextStyle, _ weight: UIFont.Weight = .regular,
    color: UIColor
  ) {
    self.init()
    self.text = text
    font = .autofill(style, weight)
    adjustsFontForContentSizeCategory = true
    textColor = color
    numberOfLines = 0
  }
}

/// The key of the logo, drawn like `KeyLogo` in the app.
final class KeyView: UIView {
  private static let drawing = CGSize(width: 896, height: 640)
  private let layers = [CAShapeLayer(), CAShapeLayer(), CAShapeLayer()]

  init(height: CGFloat) {
    super.init(frame: .zero)
    isAccessibilityElement = false
    let colors = [AutofillColors.keyTop, AutofillColors.keyBottom, AutofillColors.keyMiddle]
    var scale = CGAffineTransform(
      scaleX: height / Self.drawing.height, y: height / Self.drawing.height)
    for ((path, color), layer) in zip(zip(Self.paths, colors), layers) {
      layer.path = path.copy(using: &scale)
      layer.fillColor = color.cgColor
      self.layer.addSublayer(layer)
    }
    let ratio = Self.drawing.width / Self.drawing.height
    let size = [
      heightAnchor.constraint(equalToConstant: height),
      widthAnchor.constraint(equalToConstant: height * ratio),
    ]
    // A stack view hides a view by making its size zero.
    size.forEach { $0.priority = .required - 1 }
    NSLayoutConstraint.activate(size)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not used")
  }

  /// Top, bottom and middle. The middle covers the edges of the others.
  private static let paths: [CGPath] = {
    let top = CGMutablePath()
    top.move(to: CGPoint(x: 116.5, y: 0))
    top.addLine(to: CGPoint(x: 320, y: 0))
    top.addLine(to: CGPoint(x: 430.3, y: 220.6))
    top.addCurve(
      to: CGPoint(x: 487.5, y: 256), control1: CGPoint(x: 441, y: 242),
      control2: CGPoint(x: 463, y: 256))
    top.addLine(to: CGPoint(x: 12.8, y: 256))
    top.addLine(to: CGPoint(x: 53.7, y: 51.4))
    top.addCurve(
      to: CGPoint(x: 116.5, y: 0), control1: CGPoint(x: 59.7, y: 21.5),
      control2: CGPoint(x: 86, y: 0))
    top.closeSubpath()

    let bottom = CGMutablePath()
    bottom.addPath(top, transform: CGAffineTransform(translationX: 0, y: 640).scaledBy(x: 1, y: -1))
    bottom.addLines(between: [
      CGPoint(x: 640, y: 384), CGPoint(x: 832, y: 384), CGPoint(x: 832, y: 512),
      CGPoint(x: 768, y: 512), CGPoint(x: 768, y: 448), CGPoint(x: 704, y: 448),
      CGPoint(x: 704, y: 576), CGPoint(x: 640, y: 576),
    ])
    bottom.closeSubpath()

    let middle = CGMutablePath()
    middle.addPath(
      UIBezierPath(
        roundedRect: CGRect(x: 12.8, y: 256, width: 883.2, height: 128),
        byRoundingCorners: [.topRight, .bottomRight], cornerRadii: CGSize(width: 32, height: 32)
      ).cgPath)
    // The bow comes to a point.
    middle.addLines(between: [
      CGPoint(x: 12.8, y: 256), CGPoint(x: 0, y: 320), CGPoint(x: 12.8, y: 384),
    ])
    middle.closeSubpath()
    return [top, bottom, middle]
  }()
}

/// The dark top of every screen: the key, and who asks.
final class AutofillHeader: UIView {
  private let key: KeyView

  /// [title] is never cut off, because its end says whose website it is.
  init(keyHeight: CGFloat, caption: String, title: String, account: String = "") {
    key = KeyView(height: keyHeight)
    super.init(frame: .zero)
    backgroundColor = AutofillColors.brand

    let caption = UILabel(caption, .callout, color: AutofillColors.onBrandSecondary)
    let name = UILabel(
      // Breaks a long address at its dots.
      title.replacingOccurrences(of: ".", with: "\u{200B}."), .title2, .bold,
      color: AutofillColors.onBrand)
    name.accessibilityLabel = title
    name.accessibilityTraits = .header
    let stack = UIStackView(arrangedSubviews: [key, caption, name])
    stack.axis = .vertical
    stack.alignment = .leading
    stack.spacing = 2
    stack.setCustomSpacing(20, after: key)
    if !account.isEmpty {
      let label = UILabel(
        autofillText("Account"), .footnote, color: AutofillColors.onBrandSecondary)
      let value = UILabel(account, .callout, color: AutofillColors.onBrand)
      // Chosen by the website, so it must not push the rest away.
      value.numberOfLines = 2
      stack.setCustomSpacing(12, after: name)
      stack.addArrangedSubview(label)
      stack.addArrangedSubview(value)
    }
    addAutofillContent(stack, top: 12, bottom: 28, isCentered: true)

    // Pulling the page down shows more of the same color.
    let above = UIView()
    above.backgroundColor = AutofillColors.brand
    above.translatesAutoresizingMaskIntoConstraints = false
    addSubview(above)
    NSLayoutConstraint.activate([
      above.bottomAnchor.constraint(equalTo: topAnchor),
      above.leadingAnchor.constraint(equalTo: leadingAnchor),
      above.trailingAnchor.constraint(equalTo: trailingAnchor),
      above.heightAnchor.constraint(equalToConstant: 1000),
    ])

    registerForTraitChanges(
      [UITraitPreferredContentSizeCategory.self, UITraitVerticalSizeClass.self]
    ) { (self: Self, _) in self.showKeyIfItFits() }
    showKeyIfItFits()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not used")
  }

  /// Large text and a phone on its side need the space.
  private func showKeyIfItFits() {
    key.isHidden =
      traitCollection.preferredContentSizeCategory.isAccessibilityCategory
      || traitCollection.verticalSizeClass == .compact
  }
}

extension UIView {
  /// Adds [content] in the middle of a wide screen, not wider than is easy to read.
  func addAutofillContent(
    _ content: UIView, top: CGFloat, bottom: CGFloat, isCentered: Bool = false
  ) {
    content.translatesAutoresizingMaskIntoConstraints = false
    addSubview(content)
    let width = content.widthAnchor.constraint(equalTo: widthAnchor, constant: -48)
    width.priority = .defaultHigh
    NSLayoutConstraint.activate([
      width,
      // The sheet of an iPad has 540, so this lines up with the list there.
      content.widthAnchor.constraint(lessThanOrEqualToConstant: 492),
      content.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -48),
      content.centerXAnchor.constraint(equalTo: centerXAnchor),
    ])
    if isCentered {
      NSLayoutConstraint.activate([
        content.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: top),
        content.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -bottom),
        content.centerYAnchor.constraint(equalTo: centerYAnchor, constant: (top - bottom) / 2),
      ])
    } else {
      NSLayoutConstraint.activate([
        content.topAnchor.constraint(equalTo: topAnchor, constant: top),
        content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -bottom),
      ])
    }
  }
}

extension UINavigationController {
  /// A bar which looks like a part of the `AutofillHeader` below it.
  convenience init(autofillScreen screen: UIViewController) {
    self.init(rootViewController: screen)
    let look = UINavigationBarAppearance()
    look.configureWithOpaqueBackground()
    look.backgroundColor = AutofillColors.brand
    look.shadowColor = .clear
    navigationBar.standardAppearance = look
    navigationBar.scrollEdgeAppearance = look
    navigationBar.compactAppearance = look
    navigationBar.compactScrollEdgeAppearance = look
    navigationBar.tintColor = AutofillColors.onBrand
    // Newer versions of iOS draw the buttons themselves.
    navigationBar.overrideUserInterfaceStyle = .dark
  }
}

/// A list below an `AutofillHeader`.
class AutofillList: UITableViewController {
  enum Row {
    /// Something to tap, which leads on.
    case choice(String, detail: String?, symbol: String)
    /// Instead of the list.
    case message(String)
    /// The one thing to do about the message.
    case button(String)
  }

  init() {
    super.init(style: .insetGrouped)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not used")
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
    tableView.backgroundColor = AutofillColors.surface
    tableView.cellLayoutMarginsFollowReadableWidth = true
  }

  /// A table does not do this for its header.
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    guard let header = tableView.tableHeaderView else { return }
    let height = header.systemLayoutSizeFitting(
      CGSize(width: tableView.bounds.width, height: 0),
      withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
    ).height
    if header.frame.height != height || header.frame.width != tableView.bounds.width {
      header.frame.size = CGSize(width: tableView.bounds.width, height: height)
      tableView.tableHeaderView = header
    }
  }

  /// The title above a section. None by default.
  override func tableView(
    _ tableView: UITableView, viewForHeaderInSection section: Int
  ) -> UIView? {
    nil
  }

  /// Without a title, the first row would touch the header.
  override func tableView(
    _ tableView: UITableView, heightForHeaderInSection section: Int
  ) -> CGFloat {
    section == 0 && self.tableView(tableView, viewForHeaderInSection: section) == nil
      ? 20 : UITableView.automaticDimension
  }

  func cell(_ row: Row, at indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
    var content = UIListContentConfiguration.subtitleCell()
    var background = UIBackgroundConfiguration.listGroupedCell()
    background.backgroundColor = AutofillColors.surfaceContainer
    content.textProperties.font = .autofill(.body)
    content.textProperties.color = AutofillColors.onSurface
    content.secondaryTextProperties.font = .autofill(.footnote)
    content.secondaryTextProperties.color = AutofillColors.onSurfaceVariant
    content.textToSecondaryTextVerticalPadding = 2
    cell.selectionStyle = .default
    cell.accessoryView = nil
    cell.accessibilityTraits = .button
    switch row {
    case .choice(let text, let detail, let symbol):
      content.text = text
      content.secondaryText = detail
      content.image = UIImage(systemName: symbol)
      content.imageProperties.tintColor = AutofillColors.primary
      content.imageProperties.reservedLayoutSize.width = 28
      cell.accessoryView = Self.arrow()
    case .message(let text):
      content.text = text
      cell.selectionStyle = .none
      cell.accessibilityTraits = .staticText
    case .button(let text):
      content.text = text
      content.textProperties.font = .autofill(.body, .bold)
      content.textProperties.color = AutofillColors.onPrimary
      content.textProperties.alignment = .center
      background.backgroundColor = AutofillColors.primary
    }
    cell.contentConfiguration = content
    cell.backgroundConfiguration = background
    return cell
  }

  /// A text above or below the rows.
  static func small(_ text: String, weight: UIFont.Weight = .regular) -> UIView {
    var content = UIListContentConfiguration.cell()
    content.text = text
    content.textProperties.font = .autofill(.footnote, weight)
    content.textProperties.color = AutofillColors.onSurfaceVariant
    content.directionalLayoutMargins.leading = 4
    let view = UITableViewHeaderFooterView()
    view.contentConfiguration = content
    return view
  }

  private static func arrow() -> UIView {
    let arrow = UIImageView(image: UIImage(systemName: "chevron.forward"))
    arrow.preferredSymbolConfiguration = .init(textStyle: .footnote)
    arrow.tintColor = AutofillColors.onSurfaceVariant
    return arrow
  }
}

/// A screen with an `AutofillHeader`, and everything to tap at the bottom, near
/// the thumb. Scrolls if it needs more space.
class AutofillPage: UIViewController {
  /// Below the header.
  let content = UIStackView()

  func layOut(_ header: AutofillHeader) {
    view.backgroundColor = AutofillColors.surface
    content.axis = .vertical
    content.spacing = 8
    let area = UIView()
    area.addAutofillContent(content, top: 20, bottom: 16)

    let stack = UIStackView(arrangedSubviews: [header, area])
    stack.axis = .vertical
    stack.translatesAutoresizingMaskIntoConstraints = false
    header.setContentHuggingPriority(.defaultLow, for: .vertical)
    area.setContentHuggingPriority(.required, for: .vertical)

    let scroll = UIScrollView()
    scroll.alwaysBounceVertical = false
    scroll.translatesAutoresizingMaskIntoConstraints = false
    scroll.addSubview(stack)
    view.addSubview(scroll)
    NSLayoutConstraint.activate([
      scroll.topAnchor.constraint(equalTo: view.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
      stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
      stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
      stack.heightAnchor.constraint(
        greaterThanOrEqualTo: view.safeAreaLayoutGuide.heightAnchor),
    ])
  }

  /// The one thing to do on this screen.
  func mainButton(_ title: String, action: @escaping () -> Void) -> UIButton {
    var look = UIButton.Configuration.filled()
    look.title = title
    look.titleAlignment = .center
    look.titleTextAttributesTransformer = .init { attributes in
      var attributes = attributes
      attributes.font = .autofill(.body, .bold)
      return attributes
    }
    look.baseBackgroundColor = AutofillColors.primary
    look.baseForegroundColor = AutofillColors.onPrimary
    look.background.cornerRadius = 14
    look.cornerStyle = .fixed
    look.imagePadding = 8
    look.contentInsets = .init(top: 14, leading: 16, bottom: 14, trailing: 16)
    let button = UIButton(configuration: look, primaryAction: UIAction { _ in action() })
    button.heightAnchor.constraint(greaterThanOrEqualToConstant: 54).isActive = true
    return button
  }

  /// A short text with a symbol in front of it.
  func note(_ text: String, symbol: String) -> UIView {
    let image = UIImageView(image: UIImage(systemName: symbol))
    image.preferredSymbolConfiguration = .init(textStyle: .footnote)
    image.tintColor = AutofillColors.onSurfaceVariant
    image.setContentHuggingPriority(.required, for: .horizontal)
    image.setContentCompressionResistancePriority(.required, for: .horizontal)
    let row = UIStackView(
      arrangedSubviews: [
        image, UILabel(text, .footnote, color: AutofillColors.onSurfaceVariant),
      ])
    row.alignment = .firstBaseline
    row.spacing = 10
    return row
  }
}

/// A box with rounded corners around [content].
final class AutofillBox: UIView {
  init(_ content: UIView, color: UIColor) {
    super.init(frame: .zero)
    backgroundColor = color
    layer.cornerRadius = 14
    layer.cornerCurve = .continuous
    content.translatesAutoresizingMaskIntoConstraints = false
    addSubview(content)
    NSLayoutConstraint.activate([
      content.topAnchor.constraint(equalTo: topAnchor, constant: 13),
      content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -13),
      content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
      content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
    ])
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not used")
  }
}
