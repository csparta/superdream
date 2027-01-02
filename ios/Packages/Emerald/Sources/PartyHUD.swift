import UIKit

private let ivory = UIColor(red: 1, green: 0.976, blue: 0.9, alpha: 1)
private let lemon = UIColor(red: 1, green: 0.8, blue: 0.28, alpha: 1)
private let carmine = UIColor(red: 0.86, green: 0.074, blue: 0.2, alpha: 1)
private let ink = UIColor(red: 0.027, green: 0.052, blue: 0.1, alpha: 1)

private func headline(_ size: CGFloat) -> UIFont {
  UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
}

private func label(_ font: UIFont, color: UIColor = ivory) -> UILabel {
  let result = UILabel()
  result.font = font
  result.adjustsFontSizeToFitWidth = true
  result.minimumScaleFactor = 0.5
  result.textColor = color
  return result
}

private func iconImage(_ pixels: [UInt32], size: Int = 32) -> UIImage? {
  let data = pixels.withUnsafeBytes { Data($0) }
  guard let provider = CGDataProvider(data: data as CFData),
    let image = CGImage(
      width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  else { return nil }
  return UIImage(cgImage: image)
}

private func arrive(_ view: UIView, dx: CGFloat, dy: CGFloat) {
  guard !UIAccessibility.isReduceMotionEnabled else { return }
  let move = CASpringAnimation(keyPath: "position")
  move.isAdditive = true
  move.fromValue = CGPoint(x: dx, y: dy)
  move.toValue = CGPoint.zero
  move.stiffness = 410
  move.damping = 31
  move.duration = move.settlingDuration
  view.layer.add(move, forKey: "arrive")
}

private final class PartyCard: UIControl {
  private let face = UIImageView(), bar = UIView(), fill = UIView()
  private let name = label(headline(26))
  private let status = label(.systemFont(ofSize: 13, weight: .heavy), color: lemon)
  private let score = label(.monospacedDigitSystemFont(ofSize: 14, weight: .bold))
  private let wash = CAGradientLayer(), trim = CAShapeLayer()
  private let item = UIImageView(image: UIImage(systemName: "bag.fill"))
  private let carried = label(.systemFont(ofSize: 12, weight: .heavy), color: lemon)
  private var data: PartyMember?
  private let tail = CAGradientLayer()
  private var stamped = false
  // Keep the shell consistent with HatchHUD. The roster's EGG flag alone
  // drives the portrait. It has no access to the future hatchling.
  private static let shell = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100)).image {
    let c = $0.cgContext
    let shape = UIBezierPath()
    shape.move(to: CGPoint(x: 50, y: 5))
    shape.addCurve(
      to: CGPoint(x: 84, y: 59), controlPoint1: CGPoint(x: 68, y: 5),
      controlPoint2: CGPoint(x: 84, y: 39))
    shape.addCurve(
      to: CGPoint(x: 50, y: 92), controlPoint1: CGPoint(x: 84, y: 82),
      controlPoint2: CGPoint(x: 70, y: 92))
    shape.addCurve(
      to: CGPoint(x: 16, y: 59), controlPoint1: CGPoint(x: 30, y: 92),
      controlPoint2: CGPoint(x: 16, y: 82))
    shape.addCurve(
      to: CGPoint(x: 50, y: 5), controlPoint1: CGPoint(x: 16, y: 39),
      controlPoint2: CGPoint(x: 32, y: 5))
    shape.close()
    c.setShadow(offset: CGSize(width: 0, height: 3), blur: 6, color: ink.cgColor)
    ivory.setFill()
    shape.fill()
    c.setShadow(offset: .zero, blur: 0)
    shape.addClip()
    UIColor(red: 0.33, green: 0.63, blue: 0.27, alpha: 1).setFill()
    for spot in [
      CGRect(x: 21, y: 21, width: 19, height: 22), CGRect(x: 47, y: 45, width: 25, height: 23),
      CGRect(x: 12, y: 62, width: 20, height: 22), CGRect(x: 74, y: 29, width: 15, height: 18),
      CGRect(x: 48, y: 81, width: 21, height: 12), CGRect(x: 46, y: -2, width: 12, height: 12),
    ] {
      UIBezierPath(ovalIn: spot).fill()
    }
    let rim = UIColor(red: 0.49, green: 0.2, blue: 0.24, alpha: 0.71)
    if let light = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(),
      colors: [
        UIColor.white.withAlphaComponent(0.6).cgColor, UIColor.clear.cgColor,
        lemon.withAlphaComponent(0.25).cgColor, rim.cgColor,
      ] as CFArray,
      locations: [0, 0.45, 0.69, 1])
    {
      c.drawRadialGradient(
        light, startCenter: CGPoint(x: 37, y: 26), startRadius: 0,
        endCenter: CGPoint(x: 43, y: 34), endRadius: 56, options: .drawsAfterEndLocation)
    }
    UIColor.white.withAlphaComponent(0.64).setFill()
    UIBezierPath(ovalIn: CGRect(x: 29, y: 22, width: 9, height: 13)).fill()
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = true
    layer.addSublayer(wash)
    layer.addSublayer(trim)
    wash.startPoint = CGPoint(x: 0.27, y: 0)
    wash.endPoint = CGPoint(x: 0.76, y: 1)
    tail.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
    tail.locations = [0, 0.77, 1]
    face.layer.mask = tail
    face.contentMode = .scaleAspectFit
    bar.backgroundColor = ink
    bar.layer.cornerRadius = 3
    fill.layer.cornerRadius = 2
    bar.addSubview(fill)
    item.tintColor = lemon
    item.contentMode = .scaleAspectFit
    for v in [face, name, status, score, bar, item, carried] {
      addSubview(v)
      v.isUserInteractionEnabled = false
    }
    score.textAlignment = .right
  }

  required init?(coder: NSCoder) { fatalError() }

  private func portrait(row: Int, icon: UInt32) -> UIImage? {
    if icon == 412 {
      face.layer.magnificationFilter = .linear
      return Self.shell
    }
    for path in ["rescue/face\(icon).png", "dex/\(icon)/face.png"] {
      if let bust = UIImage(contentsOfFile: content.appendingPathComponent(path).path) {
        face.layer.magnificationFilter = .linear
        return bust
      }
    }
    // Species without a baked bust retain their current in-game icon.
    var pixels = [UInt32](repeating: 0, count: 1024)
    guard partyIconRead(Int32(row), &pixels) else { return nil }
    face.layer.magnificationFilter = .nearest
    return iconImage(pixels)
  }

  private func heldArt(_ member: PartyMember) -> UIImage? {
    var pixels = [UInt32](repeating: 0, count: 576)
    var title = [CChar](repeating: 0, count: 48)
    var detail = [CChar](repeating: 0, count: 256)
    if member.itemID > 0 && marketProductRead(member.itemID, &title, &detail, &pixels) {
      item.layer.magnificationFilter = .nearest
      return iconImage(pixels, size: 24)
    }
    return UIImage(
      systemName: member.item?.hasSuffix(" MAIL") == true ? "envelope.fill" : "bag.fill")
  }

  func configure(
    _ member: PartyMember, row: Int, current: Bool, waiting: Bool, offer: String? = nil
  ) {
    // The ROM sprite can arrive after the native roster, even if the
    // party record itself didn't change.
    if data?.icon != member.icon || face.image == nil {
      face.image = portrait(row: row, icon: member.icon)
    }
    if member != data {
      let changed = data?.item != member.item
      data = member
      name.text = member.name
      status.text = member.condition ?? "Lv \(member.level)"
      score.text = "\(member.hp) / \(member.maxHP)"
      item.isHidden = !member.held
      if member.held { item.image = heldArt(member) }
      face.layer.mask = member.egg ? nil : tail
      if changed && member.held && !UIAccessibility.isReduceMotionEnabled {
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = [0.3, 1.24, 0.96, 1]
        pop.duration = 0.38
        item.layer.add(pop, forKey: "receive")
      }
      let value = Float(member.hp) / Float(max(1, member.maxHP))
      fill.backgroundColor =
        value < 0.21
        ? .systemRed
        : value <= 0.5 ? lemon : UIColor(red: 0.39, green: 0.973, blue: 0.724, alpha: 1)
      accessibilityIdentifier = "Party \(row + 1)"
      accessibilityLabel =
        (member.partner ? (member.towerTrainer ?? "Steven") + "’s " : "")
        + "\(member.name), level \(member.level), \(member.hp) of \(member.maxHP) HP"
        + (member.condition.map { ", " + $0 } ?? "")
        + (member.held ? ", holding " + (member.item ?? "item") : "")
      for v in [bar, status, score] { v.isHidden = member.egg }
      if member.egg { accessibilityLabel = member.name }
    }
    carried.text = member.item.map { name in offer.map { name + "   →   " + $0 } ?? name }
    accessibilityValue = offer
    if member.egg && current && !UIAccessibility.isReduceMotionEnabled {
      if face.layer.animation(forKey: "rock") == nil {
        let rock = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        rock.values = [0, -0.09, 0.075, -0.025, 0, 0]
        rock.keyTimes = [0, 0.11, 0.22, 0.31, 0.4, 1]
        rock.duration = 2.6
        rock.repeatCount = .infinity
        face.layer.add(rock, forKey: "rock")
      }
    } else {
      face.layer.removeAnimation(forKey: "rock")
    }
    if stamped != current && current { arrive(face, dx: -7, dy: 2) }
    stamped = current
    accessibilityTraits = current ? [.button, .selected] : .button
    let hot = UIColor(red: 1, green: 0.29, blue: 0.25, alpha: 1)
    let blue = member.partner ? UIColor(red: 0.22, green: 0.29, blue: 0.53, alpha: 1)
      : UIColor(red: 0.09, green: 0.24, blue: 0.29, alpha: 1)
    let deep = UIColor(red: 0.056, green: 0.099, blue: 0.16, alpha: 1)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    wash.colors = current ? [hot.cgColor, carmine.cgColor] : [blue.cgColor, deep.cgColor]
    trim.fillColor = waiting || current ? lemon.cgColor : ivory.withAlphaComponent(0.15).cgColor
    CATransaction.commit()
    setNeedsLayout()
  }

  func pulseHP(receiving: Bool) {
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let beat = CAKeyframeAnimation(keyPath: "transform.scale")
    beat.values = [1, receiving ? 1.12 : 0.91, 1]
    beat.duration = 0.28
    score.layer.add(beat, forKey: "recovery")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let data else { return }
    let w = bounds.width
    let h = bounds.height
    let edge = min(15, w * 0.055)
    wash.frame = bounds
    let mask = CAShapeLayer()
    let path = UIBezierPath()
    path.move(to: CGPoint(x: edge, y: 6))
    path.addQuadCurve(to: CGPoint(x: w - 1, y: 1), controlPoint: CGPoint(x: w * 0.33, y: 2))
    path.addLine(to: CGPoint(x: w - edge, y: h - 6))
    path.addLine(to: CGPoint(x: 1, y: h - 2))
    path.close()
    mask.path = path.cgPath
    wash.mask = mask
    let streak = UIBezierPath()
    streak.move(to: CGPoint(x: 0, y: h))
    streak.addLine(to: CGPoint(x: w * 0.18, y: h - 4))
    streak.addLine(to: CGPoint(x: w * 0.33, y: h - 4))
    streak.addLine(to: CGPoint(x: w * 0.29, y: h - 3))
    streak.addLine(to: CGPoint(x: w * (stamped ? 0.98 : 0.64), y: h - 6))
    streak.close()
    trim.path = streak.cgPath
    let d = min(h * 0.97, w * 0.31)
    face.frame = CGRect(x: edge - 5, y: 0.5 * (h - d), width: d, height: d)
    tail.frame = face.bounds
    let x = face.frame.maxX + 3
    let room = w - x - edge - 5
    carried.isHidden = data.item == nil || h < 63
    let extra: CGFloat = carried.isHidden ? 0 : 14
    let labelHeight = min((h - extra) * 0.37, 37)
    let middle = (h - extra) * 0.48
    let stamp = min(labelHeight, 29, room * 0.23)
    name.frame = CGRect(
      x: x, y: middle - labelHeight, width: room - (item.isHidden ? 0 : stamp + 3),
      height: labelHeight)
    name.font = headline(min(31, labelHeight * 0.91))
    if data.icon == 412 { name.center.y = middle }
    item.frame = CGRect(
      x: name.frame.maxX + 2, y: name.frame.midY - stamp / 2, width: stamp, height: stamp)
    let detail = min((h - extra) * 0.25, 20)
    status.frame = CGRect(x: x, y: middle, width: room * 0.37, height: detail)
    score.frame = CGRect(x: x + room * 0.38, y: middle, width: room * 0.62, height: detail)
    bar.frame = CGRect(x: x, y: status.frame.maxY + 1, width: room, height: min(8, h * 0.11))
    carried.frame = CGRect(x: x, y: bar.frame.maxY + 1, width: room, height: extra)
    fill.frame = CGRect(
      x: 1, y: 1, width: (room - 2) * CGFloat(data.hp) / CGFloat(max(1, data.maxHP)),
      height: bar.bounds.height - 2)
  }
}

// The Party Give picker accepts an item immediately. Keep it distinct
// from the field Bag, whose rows open a second, two-column action menu.
private final class PartyPocket: UIView {
  private let title = label(headline(23))
  private let close = UIButton(type: .system)
  private let detail = label(.systemFont(ofSize: 15, weight: .semibold))
  private let icon = UIImageView()
  private let tabs = (0..<5).map { _ in UIButton(type: .system) }
  private let symbols = [
    "backpack.fill", "circle.lefthalf.filled", "opticaldisc", "leaf.fill", "key.fill",
  ]
  private let names = ["ITEMS", "POKé BALLS", "TMs & HMs", "BERRIES", "KEY ITEMS"]
  private let list = UIScrollView()
  private let rows = (0..<8).map { _ in StartRow() }
  private let up = UIButton(type: .system), down = UIButton(type: .system)
  private var pocket: PartyPage.Pocket?
  private var cursor = 0
  private weak var model: PartyMenu?

  override init(frame: CGRect) {
    super.init(frame: frame)
    detail.numberOfLines = 3
    icon.contentMode = .scaleAspectFit
    icon.layer.magnificationFilter = .nearest
    title.textColor = lemon
    list.indicatorStyle = .white
    for view in [title, close, list, icon, detail] { addSubview(view) }
    close.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
    close.tintColor = ivory
    close.accessibilityLabel = "Close bag"
    close.addAction(UIAction { [weak self] _ in self?.model?.select(-1) }, for: .touchUpInside)
    for (i, tab) in tabs.enumerated() {
      addSubview(tab)
      tab.accessibilityLabel = names[i]
      tab.setImage(UIImage(systemName: symbols[i]), for: .normal)
      tab.layer.cornerRadius = 14
      tab.addAction(UIAction { [weak self] _ in self?.model?.pocket(i) }, for: .touchUpInside)
    }
    for (i, row) in rows.enumerated() {
      list.addSubview(row)
      row.addAction(
        UIAction { [weak self] _ in
          guard let self, let pocket else { return }
          model?.select(pocket.first + i)
        }, for: .touchUpInside)
    }
    for button in [up, down] {
      let previous = button === up
      list.addSubview(button)
      button.setImage(UIImage(systemName: previous ? "chevron.up" : "chevron.down"), for: .normal)
      button.tintColor = lemon
      button.accessibilityLabel = previous ? "Previous items" : "More items"
      button.addAction(
        UIAction { [weak self] _ in
          guard let self, let pocket else { return }
          let goal = previous ? pocket.first - 1 : pocket.first + pocket.names.count
          model?.scroll(goal - cursor)
        }, for: .touchUpInside)
    }
  }

  required init?(coder: NSCoder) { fatalError() }

  func update(_ value: PartyPage.Pocket, page: PartyPage, model: PartyMenu?) {
    self.model = model
    let changed = pocket?.index != value.index
    let reveal = changed || cursor != page.cursor || pocket?.first != value.first
    pocket = value
    cursor = page.cursor
    title.text = names[value.index]
    for (i, tab) in tabs.enumerated() {
      tab.tintColor = i == value.index ? ink : ivory
      tab.backgroundColor = i == value.index ? lemon : .clear
      tab.accessibilityTraits = i == value.index ? [.selected, .button] : .button
    }
    for (i, row) in rows.enumerated() {
      row.isHidden = i >= value.names.count
      guard !row.isHidden else { continue }
      let stock = value.stock[i]
      let name = value.names[i]
      let symbol =
        value.first + i == value.count - 1 ? "arrow.uturn.backward" : symbols[value.index]
      row.configure(
        title: name + (stock > 0 ? "   × \(stock)" : ""), symbol: symbol,
        selected: cursor == value.first + i)
      row.accessibilityIdentifier = name
    }
    if page.mode == .browse {
      detail.text = page.prompt
      var pixels = [UInt32](repeating: 0, count: 1024)
      icon.image =
        cursor != value.count - 1 && partyGiftIcon(&pixels) != 0 ? iconImage(pixels) : nil
    }
    up.isHidden = value.first == 0
    down.isHidden = value.first + value.names.count == value.count
    setNeedsLayout()
    layoutIfNeeded()
    if reveal {
      let row = rows[cursor - value.first]
      list.scrollRectToVisible(row.frame, animated: false)
      arrive(icon, dx: -8, dy: -13)
      if changed { arrive(list, dx: 26, dy: 0) } else { row.paint(after: 0) }
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let pocket, bounds.width > 0 else { return }
    let w = bounds.width
    let h = bounds.height
    let wide = w >= 408
    let step = min(54, (w - (wide ? 178 : 0)) / 5)
    let x = wide ? w - 44 - step * 5 : (w - step * 5) / 2
    title.frame = CGRect(x: 8, y: 0, width: (wide ? x : w - 44) - 12, height: 44)
    close.frame = CGRect(x: w - 44, y: 0, width: 44, height: 44)
    for i in tabs.indices {
      tabs[i].frame = CGRect(x: x + CGFloat(i) * step, y: wide ? 0 : 44, width: step, height: 44)
    }
    let foot = min(70, max(52, h * 0.17))
    let top = tabs[0].frame.maxY + 4
    list.frame = CGRect(x: 0, y: top, width: w, height: h - top - foot)
    let count = pocket.names.count
    let extras = (up.isHidden ? 0 : 1) + (down.isHidden ? 0 : 1)
    let line = max(44, min(58, list.bounds.height / CGFloat(count + extras)))
    let height = line * CGFloat(count + extras)
    var y = max(0, (list.bounds.height - height) * 0.34)
    func place(_ view: UIView) {
      view.frame = CGRect(x: 0, y: y, width: w, height: line)
      y += line
    }
    if !up.isHidden { place(up) }
    for i in 0..<count { place(rows[i]) }
    if !down.isHidden { place(down) }
    list.contentSize = CGSize(width: w, height: y)
    icon.frame = CGRect(x: 4, y: h - foot, width: foot, height: foot)
    let dx = icon.image == nil ? 8 : foot + 8
    detail.frame = CGRect(x: dx, y: h - foot, width: w - dx - 8, height: foot)
  }
}

// Keep complete hit targets on the short controller and hinge layouts.
// Only the sheet scrolls if a tall letter or eight commands cannot fit.
private struct PartySheet {
  let frame, subject, speech: CGRect
  let rows: [CGRect]
  let height: CGFloat

  init(_ space: CGRect, commands: Int, question: Bool, lines: Int, hasSubject: Bool) {
    let width = min(480, space.width)
    let columns = PartyControllerGrid.actionColumns(commands, width: Double(width), question: question)
    let count = (commands + columns - 1) / columns
    let head: CGFloat = hasSubject ? (space.height < 330 ? 72 : 90) : lines > 0 ? 40 : 0
    let copy: CGFloat = lines > 0 ? CGFloat(lines) * 24 + 28 : commands > 0 && !question ? 48 : 88
    let row = min(57, max(44, (space.height - head - copy - 8) / CGFloat(max(1, count))))
    let start = head + copy + 8
    let total = start + CGFloat(count) * row
    height = total
    let h = min(space.height, total)
    frame = CGRect(x: space.midX - width / 2, y: space.midY - h / 2, width: width, height: h)
    subject = CGRect(x: 0, y: 0, width: width, height: head)
    speech = CGRect(x: 4, y: head + 4, width: width - 8, height: copy)
    let cell = width / CGFloat(columns)
    rows = (0..<commands).map { i in
      CGRect(
        x: CGFloat(i % columns) * cell, y: start + CGFloat(i / columns) * row, width: cell,
        height: row)
    }
  }
}

final class PartyHUD: UIView {
  private let cards = (0..<6).map { _ in PartyCard() }
  private let commands = (0..<8).map { _ in StartRow() }
  private let pocket = PartyPocket()
  private let sheet = UIScrollView()
  private let subject = PartyCard()
  private let speech = UIControl()
  private let words = label(.systemFont(ofSize: 18, weight: .bold), color: ink)
  private let cue = UIImageView(image: UIImage(systemName: "chevron.down"))
  private let sender = label(headline(22), color: lemon)
  private let close = StartRow()
  private let heading = label(headline(27)), count = label(headline(21), color: lemon)
  private let prompt = label(.systemFont(ofSize: 16, weight: .bold))
  private let shade = CAGradientLayer(), veil = UIControl()
  private let curtain = UIView()
  private let seal = CAShapeLayer()
  private let engraving = Markings.current?.seal
  private let headingStroke = CAShapeLayer()
  private let feedback = UIImpactFeedbackGenerator(style: .light)
  private var page: PartyPage?
  private var space = CGRect.zero
  private weak var menu: PartyMenu?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    clipsToBounds = true
    backgroundColor = ink
    shade.colors = [UIColor(red: 0.065, green: 0.288, blue: 0.306, alpha: 1).cgColor, ink.cgColor]
    shade.startPoint = .zero
    shade.endPoint = CGPoint(x: 0.75, y: 0.9)
    layer.addSublayer(shade)
    seal.fillColor = nil
    seal.strokeColor = ivory.withAlphaComponent(0.074).cgColor
    layer.addSublayer(seal)
    headingStroke.fillColor = lemon.cgColor
    layer.addSublayer(headingStroke)
    heading.text = "POKÉMON"
    count.textAlignment = .right
    addSubview(heading)
    addSubview(count)
    addSubview(prompt)
    prompt.numberOfLines = 2
    addSubview(close)
    for (i, card) in cards.enumerated() {
      addSubview(card)
      card.addAction(UIAction { [weak self] _ in self?.select(i) }, for: .touchUpInside)
    }
    addSubview(pocket)
    veil.backgroundColor = ink.withAlphaComponent(0.86)
    veil.accessibilityElementsHidden = true
    addSubview(veil)
    close.addAction(UIAction { [weak self] _ in self?.select(-1) }, for: .touchUpInside)
    veil.addAction(
      UIAction { [weak self] _ in
        guard let self, let page else { return }
        if page.mode == .browse { select(-1) } else if page.mode != .question { select(0) }
      }, for: .touchUpInside)
    addSubview(sheet)
    sheet.indicatorStyle = .white
    subject.isUserInteractionEnabled = false
    sheet.addSubview(subject)
    sheet.addSubview(sender)
    sheet.addSubview(speech)
    speech.layer.cornerRadius = 17
    speech.layer.cornerCurve = .continuous
    speech.backgroundColor = ivory
    speech.isAccessibilityElement = true
    speech.addAction(UIAction { [weak self] _ in self?.select(0) }, for: .touchUpInside)
    words.numberOfLines = 0
    words.isUserInteractionEnabled = false
    speech.addSubview(words)
    cue.tintColor = carmine
    cue.contentMode = .scaleAspectFit
    speech.addSubview(cue)
    for (i, command) in commands.enumerated() {
      sheet.addSubview(command)
      command.addAction(UIAction { [weak self] _ in self?.select(i) }, for: .touchUpInside)
    }
    curtain.backgroundColor = ink
    curtain.alpha = 0
    addSubview(curtain)
  }

  required init?(coder: NSCoder) { fatalError() }

  private func select(_ i: Int) {
    feedback.impactOccurred(intensity: 0.51)
    menu?.select(i)
  }

  func controllerGrid(_ menu: PartyMenu) -> PartyControllerGrid? {
    guard space.width > 0, let page = menu.page, !page.departing,
      !page.swapping, !page.preview, !page.transferring, page.pocket == nil
    else { return nil }
    let slots: [Int], columns: Int, context: [Int]
    if page.interactiveRoster {
      let n = page.members.count
      guard n > 0 else { return nil }
      columns = PartyControllerGrid.rosterColumns(n, width: Double(space.width))
      slots = PartyControllerGrid.rosterSlots(page.members.indices.map { page.cardSlot($0) }, columns: columns)
      context = [0, Int(page.mode.rawValue), page.switching ? 1 : 0, page.switching ? page.selected : -1]
    } else if page.mode == .browse && !page.actions.isEmpty || page.mode == .choosingMove || page.mode == .question {
      let question = page.mode == .question
      let n = question ? 2 : page.actions.count
      guard n > 0 else { return nil }
      columns = PartyControllerGrid.actionColumns(n, width: Double(space.width), question: question)
      slots = Array(0..<n)
      context = [1, Int(page.mode.rawValue), page.selected] + page.actions.map { Int($0) }
    } else { return nil }
    guard slots.contains(page.cursor), page.cursor >= 0 else { return nil }
    return PartyControllerGrid(identity: .init(slots: slots, columns: columns, context: context),
                               cursor: page.cursor, ready: menu.controllerReady)
  }

  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.mode == .field ? available : layout.screen
    space = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 11, dy: 5)
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let page, space.width > 0, space.height > 0 else { return }
    shade.frame = bounds
    veil.frame = bounds
    curtain.frame = bounds
    let width = min(540, space.width)
    pocket.frame = CGRect(
      x: space.midX - width / 2, y: space.minY, width: width, height: space.height)
    if page.modal { layoutSheet(page) }
    let n = page.members.count
    if n == 0 { return }
    let columns = PartyControllerGrid.rosterColumns(n, width: Double(space.width))
    let rows = (n + columns - 1) / columns
    let top: CGFloat = space.height < 300 ? 31 : 45
    let w = min(440, space.width / CGFloat(columns))
    let h = min(n == 1 ? 154 : 109, (space.height - top - 46) / CGFloat(rows))
    let x = space.midX - CGFloat(columns) * w / 2
    let y = space.minY + top + max(0, (space.height - top - 46 - CGFloat(rows) * h) * 0.32)
    heading.frame = CGRect(
      x: x + 6, y: space.minY, width: min(250, space.maxX - x - 98), height: top)
    // Keep the print vector-sharp at every display scale.
    let center = CGPoint(x: space.midX, y: space.midY)
    let radius = min(space.width * 0.48, space.height * 0.43)
    let motif = UIBezierPath()
    func at(_ r: CGFloat, _ angle: CGFloat) -> CGPoint {
      CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
    }
    if let engraving {
      for stroke in engraving.strokes {
        if let line = stroke.line {
          motif.move(to: at(radius * line.x, line.z))
          motif.addLine(to: at(radius * line.y, line.z))
        } else if let arc = stroke.arc {
          motif.move(to: at(radius * arc.x, arc.y))
          motif.addArc(
            withCenter: center, radius: radius * arc.x, startAngle: arc.y,
            endAngle: arc.z, clockwise: true)
        }
      }
      seal.lineWidth = radius * engraving.width
    } else {
      // Six tapered leaves, one per party position.
      for i in 0..<6 {
        let a = CGFloat(i) * .pi / 3 - .pi / 2
        motif.move(to: at(radius * 0.26, a))
        motif.addQuadCurve(to: at(radius, a), controlPoint: at(radius * 0.68, a - 0.46))
        motif.addQuadCurve(to: at(radius * 0.26, a), controlPoint: at(radius * 0.68, a + 0.46))
      }
      seal.lineWidth = radius * 0.056
    }
    seal.path = motif.cgPath
    let line = UIBezierPath()
    let base = heading.frame.maxY
    line.move(to: CGPoint(x: x, y: base + 2))
    line.addQuadCurve(
      to: CGPoint(x: x + 155, y: base - 4),
      controlPoint: CGPoint(x: x + 15, y: base - 2))
    line.addLine(to: CGPoint(x: x + 19, y: base + 2))
    line.close()
    headingStroke.path = line.cgPath
    count.frame = CGRect(x: space.maxX - 88, y: space.minY, width: 80, height: top)
    let slide =
      UIAccessibility.isReduceMotionEnabled
      ? 0 : (bounds.maxX - space.midX) * CGFloat(page.partnerOffset) / 256
    if page.mixed {
      heading.frame.size.width = w - 12
      count.frame = CGRect(x: x + w + 6 + slide, y: space.minY, width: w - 12, height: top)
    }
    for i in page.members.indices {
      // Render one column per trainer. Each tap retains its original
      // cartridge row, even where the two reserves trade visual places.
      let slot = page.cardSlot(i)
      let dx = page.members[i].partner ? slide : 0
      cards[i].frame = CGRect(
        x: x + CGFloat(slot % columns) * w + dx, y: y + CGFloat(slot / columns) * h,
        width: w, height: h)
    }
    close.frame = CGRect(x: space.maxX - 132, y: space.maxY - 46, width: 132, height: 46)
    prompt.frame = CGRect(
      x: space.minX + 6, y: space.maxY - 46, width: space.width - 142, height: 46)
  }

  private func layoutSheet(_ page: PartyPage) {
    let question = page.mode == .question
    let lines = page.mode == .letter ? page.prompt.split(separator: "\n").count : 0
    let geometry = PartySheet(
      space, commands: question ? 2 : page.actions.count,
      question: question, lines: lines, hasSubject: !subject.isHidden)
    sheet.frame = geometry.frame
    sheet.contentSize = CGSize(width: sheet.bounds.width, height: geometry.height)
    subject.frame = geometry.subject
    sender.frame = geometry.subject.insetBy(dx: 9, dy: 0)
    speech.frame = geometry.speech
    words.frame = speech.bounds.insetBy(dx: 15, dy: 5)
    if !cue.isHidden { words.frame.size.width -= 18 }
    cue.frame = CGRect(
      x: speech.bounds.maxX - 29, y: speech.bounds.maxY - 32, width: 18, height: 22)
    for (i, rect) in geometry.rows.enumerated() { commands[i].frame = rect }
  }

  private func symbol(_ id: UInt8) -> String {
    switch id {
    case 0: return "list.bullet.rectangle.fill"
    case 1: return "arrow.up.arrow.down"
    case 3: return "bag.fill"
    case 4: return "arrow.up.forward"
    case 5, 7: return "arrow.down.backward"
    case 6: return "envelope.fill"
    case 8: return "envelope.open.fill"
    case 10, 11: return "arrow.turn.up.right"
    case 14: return "house.fill"
    case 19: return "scissors"
    case 20: return "sun.max.fill"
    case 21: return "hammer.fill"
    case 22: return "dumbbell.fill"
    case 23, 25, 26: return "water.waves"
    case 24: return "wind"
    case 27: return "sparkles"
    case 28: return "arrow.down.to.line"
    case 29: return "bolt.fill"
    case 30, 31: return "heart.fill"
    case 32: return "leaf.fill"
    default: return "arrow.uturn.backward"
    }
  }

  private func present(_ next: PartyPage, after previous: PartyPage?) {
    let question = next.mode == .question
    let letter = next.mode == .letter
    let canAdvance = next.mode == .waiting || next.mode == .printing || letter
    subject.isHidden = !next.members.indices.contains(next.selected)
    if !subject.isHidden {
      subject.configure(
        next.members[next.selected], row: next.selected, current: true, waiting: false,
        offer: question && !next.item.isEmpty ? next.item : nil)
      subject.accessibilityTraits = .staticText
    }
    sender.isHidden = !letter
    sender.text = letter ? "From   " + next.item : nil
    speech.isEnabled = canAdvance
    speech.accessibilityTraits = canAdvance ? .button : .staticText
    speech.accessibilityLabel = next.prompt
    speech.accessibilityHint = canAdvance ? "Advance" : nil
    words.text = next.prompt
    words.textAlignment = letter ? .center : .natural
    words.font = letter ? headline(19) : .systemFont(ofSize: 17, weight: .bold)
    cue.isHidden = next.mode != .waiting && !letter
    let titles = question ? ["Yes", "No"] : next.labels
    for (i, button) in commands.enumerated() {
      button.isHidden = i >= titles.count
      guard !button.isHidden else { continue }
      let move = next.mode == .choosingMove
      let icon = question ? (i == 0 ? "checkmark" : "xmark") : symbol(next.actions[i])
      let locked = next.locked(i)
      button.configure(
        title: move ? titles[i] : titles[i].capitalized,
        symbol: move ? "bolt.fill" : locked ? "lock.fill" : icon, selected: i == next.cursor)
      button.isEnabled = !locked
      button.alpha = locked ? 0.55 : 1
      let hint =
        next.members.count == 4
        ? "\(next.partnerName) chooses their own Pokémon." : "Steven chooses his own Pokémon."
      button.accessibilityHint = locked ? hint : nil
    }
    let opening =
      previous?.modal != true || previous?.actions != next.actions
      || previous?.mode == .question && !question
    if opening { sheet.contentOffset = .zero }
    setNeedsLayout()
    layoutIfNeeded()
    if titles.indices.contains(next.cursor) {
      sheet.scrollRectToVisible(commands[next.cursor].frame, animated: false)
    }
    if opening { arrive(sheet, dx: 0, dy: 24) }
    if opening || (question && previous?.mode != .question) {
      for i in titles.indices { commands[i].paint(after: Double(i) * 0.022) }
    }
    if !cue.isHidden && previous?.mode != next.mode && !UIAccessibility.isReduceMotionEnabled {
      let bounce = CABasicAnimation(keyPath: "transform.translation.y")
      bounce.fromValue = -3
      bounce.toValue = 2
      bounce.duration = 0.44
      bounce.autoreverses = true
      bounce.repeatCount = .infinity
      cue.layer.add(bounce, forKey: "continue")
    } else if cue.isHidden {
      cue.layer.removeAnimation(forKey: "continue")
    }
  }

  func update(_ model: PartyMenu?) {
    menu = model
    let previous = page
    guard let next = model?.page else {
      page = nil
      curtain.layer.removeAllAnimations()
      curtain.alpha = 0
      isHidden = true
      return
    }
    guard previous != next else { return }
    page = next
    isHidden = false
    if next.departing != (previous?.departing == true) {
      UIView.animate(
        withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.23,
        delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]
      ) {
        self.curtain.alpha = next.departing ? 0.78 : 0
      }
    }
    let roster = !next.members.isEmpty
    for view in [heading, count, prompt, close] as [UIView] {
      view.isHidden = !roster
      view.accessibilityElementsHidden = !next.list
    }
    headingStroke.isHidden = !roster
    heading.text = dayCareChoosing() ? "DAY CARE" : next.item.isEmpty ? "POKÉMON" : next.item
    count.text = "\(next.members.count) / 6"
    if next.mixed {
      heading.text = "YOUR TEAM"
      count.text = next.partnerName
    }
    prompt.text = next.rosterPrompt
    close.configure(title: "Cancel", symbol: "arrow.uturn.backward", selected: next.cursor == 7)
    if next.preview { close.isHidden = true }
    let interactive = next.interactiveRoster
    close.isEnabled = interactive
    let focused = next.list ? next.cursor : next.selected
    for (i, card) in cards.enumerated() {
      card.isHidden = i >= next.members.count
      guard !card.isHidden else { continue }
      card.accessibilityElementsHidden = !next.list
      card.isEnabled = interactive
      card.configure(
        next.members[i], row: i, current: i == focused,
        waiting: (next.switching || next.recovery) && next.selected == i)
      if next.transferring && previous?.mode != next.mode {
        let receiving = next.mode == .receivingHP
        if i == (receiving ? next.cursor : next.selected) { card.pulseHP(receiving: receiving) }
      }
      if next.preview { card.accessibilityTraits = .staticText }
    }
    pocket.isHidden = next.pocket == nil
    pocket.accessibilityElementsHidden = next.modal
    veil.isHidden = !next.modal
    sheet.isHidden = !next.modal
    sheet.accessibilityViewIsModal = next.modal
    setNeedsLayout()
    if next.modal { present(next, after: previous) }
    layoutIfNeeded()
    if let value = next.pocket { pocket.update(value, page: next, model: model) }
    if previous?.modal == true && next.list && next.members.indices.contains(focused) {
      arrive(cards[focused], dx: 0, dy: -9)
    }
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    if previous == nil {
      let trace = CABasicAnimation(keyPath: "strokeEnd")
      trace.fromValue = 0
      trace.toValue = 1
      trace.duration = 0.53
      trace.timingFunction = CAMediaTimingFunction(name: .easeOut)
      seal.add(trace, forKey: "draw")
      for i in next.members.indices {
        let enter = CABasicAnimation(keyPath: "opacity")
        enter.fromValue = 0
        enter.toValue = 1
        enter.duration = 0.22
        enter.fillMode = .backwards
        enter.beginTime = CACurrentMediaTime() + 0.028 * Double(i)
        cards[i].layer.add(enter, forKey: "deal")
      }
    }
    if next.swapping, previous?.swapping != true,
      next.members.indices.contains(next.selected), next.members.indices.contains(next.cursor)
    {
      let first = cards[next.selected]
      let second = cards[next.cursor]
      for (from, to) in [(first, second), (second, first)] {
        let arc = UIBezierPath()
        arc.move(to: from.center)
        let dir: CGFloat = from === first ? 1 : -1
        arc.addQuadCurve(
          to: to.center,
          controlPoint: CGPoint(
            x: (from.center.x + to.center.x) / 2 + 30 * dir,
            y: (from.center.y + to.center.y) / 2 - 36 * dir))
        let swap = CAKeyframeAnimation(keyPath: "position")
        swap.path = arc.cgPath
        swap.duration = 0.64
        swap.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        swap.fillMode = .forwards
        swap.isRemovedOnCompletion = false
        from.layer.add(swap, forKey: "exchange")
      }
    } else if !next.swapping {
      for card in cards { card.layer.removeAnimation(forKey: "exchange") }
    }
  }
}
