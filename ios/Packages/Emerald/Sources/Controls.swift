import UIKit
import os
#if EMERALD_PACKAGE
import CartridgeUI
#endif

struct Layout {
  enum Mode { case field, book, table, portrait }
  let screen, deck: CGRect
  let mode: Mode
  init(_ bounds: CGRect, division: CGRect?, classic: Bool) {
    if let r = division, r.height > r.width {
      mode = .book
      screen = CGRect(x: 0, y: 0, width: r.minX, height: bounds.height)
      deck = CGRect(x: r.maxX, y: 0, width: bounds.width - r.maxX, height: bounds.height)
    } else if let r = division {
      mode = .table
      screen = CGRect(x: 0, y: 0, width: bounds.width, height: r.minY)
      deck = CGRect(x: 0, y: r.maxY, width: bounds.width, height: bounds.height - r.maxY)
    } else if bounds.height > bounds.width * 1.34 {
      mode = .portrait
      let cut = classic ? bounds.height * 0.59 : bounds.height - min(242, bounds.height * 0.29)
      screen = CGRect(x: 0, y: 0, width: bounds.width, height: cut)
      deck = CGRect(x: 0, y: cut, width: bounds.width, height: bounds.height - cut)
    } else {
      mode = .field
      screen = bounds
      deck = bounds
    }
  }
}
private let cream = UIColor(red: 1, green: 0.973, blue: 0.866, alpha: 1)
private let mint = UIColor(red: 0.58, green: 0.95, blue: 0.77, alpha: 1)
private let graphite = UIColor(red: 0.23, green: 0.235, blue: 0.245, alpha: 1)

/// Hardware controls for the original display and the optional photographed deck.
final class Controls: UIView {
  enum Part: String, CaseIterable {
    case stick = "Move", a = "A", b = "B", select = "Select", start = "Start", l = "L", r = "R"
    case gba = "GBA", library = "Library"
  }
  /// Which controls this screen offers. A layout still leaves out what a game cannot use.
  var parts = Set(Part.allCases) { didSet { reveal() } }
  /// Where the stick sits, if not in its usual corner.
  var stickCenter: CGPoint? {
    didSet { if let stickCenter { stick.center = stickCenter } else { stick.center = corner } }
  }
  private var corner = CGPoint.zero
  private var useless = Set<Part>()

  let stick = Stick(), heading = UILabel(),
    emblem = UIImageView(image: UIImage(systemName: "leaf.fill"))

  /// The moulded lower half that stands in for the drawn keys while the original picture is upright.
  let shell = DeckShell(), cross = DeckCross()
  private(set) var plan: DeckPlan?
  private var moulded: Bool { plan != nil }
  private var keys = [String: ControlKey]()
  private let order = ["A", "B", "Select", "Start", "R", "L", "GBA", "Library"]
  private var held = [UITouch: Hold]()
  private(set) var deckAvailable = true
  private struct Hold {
    let group: [ControlKey]
    var key: ControlKey?
  }
  private var link: CADisplayLink?
  private let crisp = UIImpactFeedbackGenerator(style: .rigid)
  private let light = UIImpactFeedbackGenerator(style: .light)
  private let soft = UIImpactFeedbackGenerator(style: .soft)
  private var drawings = [ControlDesign: (images: [CGImage], final: Bool)]()
  private var wanted = [String: ControlDesign]()
  private var drawing = Set<ControlDesign>()
  private let interest = OSAllocatedUnfairLock(initialState: Set<ControlDesign>())

  var press: ((Int32, Bool) -> Void)?
  var library: (() -> Void)?
  var toggle: (() -> Void)?
  var mode = Layout.Mode.field
  override init(frame: CGRect) {
    super.init(frame: frame)
    isMultipleTouchEnabled = true
    shell.isHidden = true
    cross.isHidden = true
    addSubview(shell)
    addSubview(stick)
    shell.ready = { [weak self] in
      guard let self, let plan, plan.name == shell.name else { return }
      seat(plan)
    }
    shell.failed = { [weak self] in
      self?.deckAvailable = false
      self?.superview?.setNeedsLayout()
    }
    cross.changed = { [weak self] in self?.stick.changed?($0) }
    heading.font = controlFont(19)
    heading.textColor = cream
    heading.layer.shadowColor = UIColor.black.cgColor
    heading.layer.shadowOpacity = 0.7
    heading.layer.shadowRadius = 4
    heading.layer.shadowOffset = CGSize(width: 0, height: 2)
    emblem.tintColor = mint
    emblem.contentMode = .scaleAspectFit
    addSubview(heading)
    addSubview(emblem)
    let codes: [String: Int32] = [
      "A": 1, "B": 2, "Select": 4, "Start": 8, "R": 256, "L": 512, "GBA": 0, "Library": 0,
    ]
    for name in order {
      let key = ControlKey(name, codes[name]!)
      key.deck = self
      key.activate = { [weak self, weak key] in
        guard let self, let key else { return }
        down(key)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self.up(key, chosen: true) }
      }
      keys[name] = key
      addSubview(key)
    }
    addSubview(cross)
    keys["Library"]?.accessibilityLabel = "Game library"
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(redraw), name: UIApplication.didBecomeActiveNotification, object: nil)
    center.addObserver(
      self, selector: #selector(recolor),
      name: UIAccessibility.darkerSystemColorsStatusDidChangeNotification, object: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  // MARK: Touches

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard !isHidden, isUserInteractionEnabled, alpha > 0.01, self.point(inside: point, with: event)
    else { return nil }
    let live = order.compactMap { keys[$0] }.filter { !$0.isHidden }
    if let key = live.filter({ $0.frame.contains(point) })
      .min(by: { $0.distance(point) < $1.distance(point) }) { return key }
    if !cross.isHidden, cross.holds(point) { return cross }
    if !stick.isHidden, stick.point(inside: convert(point, to: stick), with: event) { return stick }
    // A and B forgive a thumb that lands just outside them.
    return live.filter { ($0.code == 1 || $0.code == 2) && $0.distance(point) < 9 }
      .min { $0.distance(point) < $1.distance(point) } ?? self
  }
  func began(_ touch: UITouch, _ key: ControlKey) {
    let pair = [keys["A"]!, keys["B"]!]
    held[touch] = Hold(group: pair.contains(key) ? pair : [key], key: key)
    if held.values.filter({ $0.key === key }).count == 1 { down(key) }
  }
  func moved(_ touch: UITouch) {
    guard let hold = held[touch] else { return }
    let p = touch.location(in: self)
    guard let near = hold.group.filter({ !$0.isHidden }).min(by: { $0.distance(p) < $1.distance(p) })
    else { return }
    var next = hold.key
    if near !== hold.key, near.distance(p) < 0 {
      next = near
    } else if let key = hold.key, key.distance(p) > 26 {
      next = nil
    }
    guard next !== hold.key else { return }
    held[touch]?.key = next
    if let old = hold.key { lift(old, chosen: false) }
    // A system action answers one deliberate touch, never a finger wandering back.
    if let next, next.code != 0 {
      if held.values.filter({ $0.key === next }).count == 1 { down(next) }
    } else if next != nil {
      held[touch]?.key = nil
    }
  }
  func ended(_ touch: UITouch, cancelled: Bool) {
    guard let hold = held.removeValue(forKey: touch), let key = hold.key else { return }
    lift(key, chosen: !cancelled)
  }
  private func lift(_ key: ControlKey, chosen: Bool) {
    if !held.values.contains(where: { $0.key === key }) { up(key, chosen: chosen) }
  }
  /// The game hears first, then the picture changes, then the haptic plays.
  private func down(_ key: ControlKey) {
    let isShelf = key === keys["Library"]
    if key.code != 0 { press?(key.code, true) }
    key.set(true)
    if key.code == 1 || key.code == 2 {
      crisp.impactOccurred(intensity: 0.82)
    } else {
      light.impactOccurred(intensity: 0.8)
    }
    soft.prepare()
    animate()
    if key.code == 0 && !isShelf { toggle?() }
  }
  private func up(_ key: ControlKey, chosen: Bool) {
    if key.code != 0 { press?(key.code, false) }
    key.set(false)
    soft.impactOccurred(intensity: key.code == 1 || key.code == 2 ? 0.42 : 0.3)
    crisp.prepare()
    light.prepare()
    animate()
    if chosen && key === keys["Library"] { library?() }
  }
  #if targetEnvironment(macCatalyst)
    private weak var rehearsed: ControlKey?
    /// One scripted finger in the coordinates of the screen, for pictures without a hand.
    func rehearse(_ point: CGPoint?) {
      guard let point else {
        cross.rehearse(nil)
        if let key = rehearsed { up(key, chosen: true) }
        rehearsed = nil
        return
      }
      let p = superview?.convert(point, to: self) ?? point
      let view = hitTest(p, with: nil)
      if view === cross { return cross.rehearse(convert(p, to: cross)) }
      guard let key = view as? ControlKey, key !== rehearsed else { return }
      if let old = rehearsed { up(old, chosen: false) }
      rehearsed = key
      down(key)
    }
  #endif
  private func animate() {
    guard link == nil, keys.values.contains(where: \.moving) else { return }
    let l = CADisplayLink(target: self, selector: #selector(step))
    l.add(to: .main, forMode: .common)
    link = l
  }
  @objc private func step(_ sender: CADisplayLink) {
    for key in keys.values where key.moving { key.step(sender.targetTimestamp) }
    if !keys.values.contains(where: \.moving) {
      link?.invalidate()
      link = nil
    }
  }

  // MARK: Drawing

  private func want(_ name: String, _ design: ControlDesign) {
    wanted[name] = design
    let have = drawings[design]
    if let have, keys[name]?.design != design { keys[name]?.adopt(design, have.images) }
    guard have?.final != true, let studio = ControlStudio.shared, drawing.insert(design).inserted
    else { return }
    interest.withLock { _ = $0.insert(design) }
    studio.draw(design, wanted: { [interest] in interest.withLock { $0.contains(design) } }) {
      [weak self] pictures, final in
      guard let self else { return }
      if final { drawing.remove(design) }
      if final && pictures == nil && UIApplication.shared.applicationState == .active {
        // Called off by a quick turn there and back.
        perform(#selector(redraw), with: nil, afterDelay: 0.3)
      }
      guard let images = pictures?.compactMap({ studio.image($0, design) }), !images.isEmpty else { return }
      drawings[design] = (images, final)
      for (name, wants) in wanted where wants == design { keys[name]?.adopt(design, images) }
    }
  }
  @objc private func redraw() {
    // Drawing cannot finish in the background. Ask again for anything still missing.
    for (name, design) in wanted where drawings[design]?.final != true { want(name, design) }
  }
  @objc private func recolor() {
    for (name, var design) in wanted {
      design.contrast = UIAccessibility.isDarkerSystemColorsEnabled
      want(name, design)
    }
  }
  private func dress(_ original: Bool) {
    let scale = traitCollection.displayScale, contrast = UIAccessibility.isDarkerSystemColorsEnabled
    func make(
      _ name: String, _ kind: ControlDesign.Kind, _ size: CGSize, _ finish: ControlDesign.Finish,
      _ legend: ControlDesign.Legend
    ) {
      let design = ControlDesign(
        kind: kind, solid: size, finish: finish, legend: legend, scale: scale, contrast: contrast)
      keys[name]!.place(design.size)
      want(name, design)
    }
    make("A", .hero, keys["A"]!.bounds.size, .jade, .text("A"))
    make("B", .hero, keys["B"]!.bounds.size, .coral, .text("B"))
    let high = 31.2
    for name in ["Select", "Start", "L", "R"] {
      let wide = keys[name]!.bounds.width - (name.count > 1 ? 2 : 4)
      make(name, .pill, CGSize(width: wide, height: high), .silver, .text(name.uppercased()))
    }
    let wide = keys["GBA"]!.bounds.width - 8
    make("GBA", .plate, CGSize(width: wide, height: high), .blasted, .text(original ? "3D" : "GBA"))
    if !keys["GBA"]!.isHidden, var other = wanted["GBA"] {
      // Have the face it turns to ready as well.
      other.legend = .text(original ? "GBA" : "3D")
      want("Other", other)
    } else {
      wanted["Other"] = nil
    }
    make("Library", .plate, CGSize(width: 38, height: 38), .blasted, .cartridge)
    // Keep only this layout.
    let current = Set(wanted.values)
    drawings = drawings.filter { current.contains($0.key) }
    interest.withLock { $0 = current }
  }
  private func reveal() {
    for part in Part.allCases {
      let hidden = !parts.contains(part) || useless.contains(part)
      if part == .stick {
        if (hidden || moulded) && !stick.isHidden { stick.release() }
        if (hidden || !moulded) && !cross.isHidden { cross.release() }
        stick.isHidden = hidden || moulded
        cross.isHidden = hidden || !moulded
        continue
      }
      let key = keys[part.rawValue]!
      if hidden && !key.isHidden {
        // A key that goes away under a finger lets go first.
        let touches = held.filter { $0.value.key === key }.map(\.key)
        for touch in touches { held[touch]?.key = nil }
        if !touches.isEmpty { up(key, chosen: false) }
      }
      key.isHidden = hidden
    }
  }
  func arrange(
    _ layout: Layout, _ safe: UIEdgeInsets, _ original: Bool, _ game3D: Bool, _ enhanced: Bool,
    _ title: String, plan next: DeckPlan? = nil
  ) {
    plan = next
    shell.isHidden = next == nil
    if let next { return mould(next, enhanced) }
    for key in keys.values { key.sink(nil, .zero) }
    mode = layout.mode
    frame = layout.deck
    let top = (mode == .field || mode == .book ? safe.top : 0) + 10
    let l = mode == .book ? 12 : max(14, safe.left + 6)
    let r = bounds.width - max(14, safe.right + 6)
    let w = r - l
    let bottom = bounds.height - max(14, safe.bottom + 4)
    let compact = w < 500
    let detached = mode != .field
    let size = max(78, min(compact ? 114.0 : 138.0, bottom - top - 54, w * 0.36))
    let y = bottom - size * 0.5 - 5
    let x = l + size * 0.55
    corner = CGPoint(x: x, y: y)
    stick.bounds = CGRect(x: 0, y: 0, width: size, height: size)
    stick.center = stickCenter ?? corner
    func button(_ name: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ h: CGFloat) {
      let b = keys[name]!
      b.bounds = CGRect(x: 0, y: 0, width: width, height: h)
      b.center = CGPoint(x: x, y: y)
    }
    let d = min(compact ? 62.0 : 72.0, w * 0.19, size * 0.6)
    button("B", r - d * 0.56, y - 0.25 * d, d, d)
    button("A", r - d * 1.57, y + 0.28 * d, d * 0.88, d * 0.88)
    let row = top + 22
    if w < 308 {
      button("L", l + 22, row + 51, 44, 44)
      button("R", r - 22, row + 51, 44, 44)
      button("GBA", l + w / 2, row, 58, 44)
      button("Select", l + 32, row, 64, 44)
      button("Start", r - 32, row, 64, 44)
    } else if compact {
      button("L", l + 22, row, 44, 44)
      button("R", r - 22, row, 44, 44)
      button("GBA", l + w * 0.5, row, 60, 44)
      button("Start", l + w * 0.5 + 64, row, 62, 44)
      button("Select", l + w * 0.5 - 64, row, 62, 44)
    } else {
      button("GBA", r - 33, row, 66, 44)
      button("Start", r - 111, row, 72, 44)
      button("Select", r - 193, row, 74, 44)
      button("L", x, y - size / 2 - 35, 64, 44)
      button("R", r - d, y - size / 2 - 35, 64, 44)
    }
    keys["GBA"]?.accessibilityLabel = original ? "3D" : "GBA"
    useless = enhanced ? [] : [.gba]
    if gameWidth() != 240 { useless.formUnion([.l, .r]) }
    reveal()
    let shelf = keys["Library"]!
    shelf.bounds = CGRect(x: 0, y: 0, width: 44, height: 44)
    if !enhanced {
      shelf.center = keys["GBA"]!.center
    } else if compact {
      shelf.center = CGPoint(x: l + w * 0.5, y: bottom - 23)
    } else {
      shelf.center = CGPoint(x: l + 22, y: row)
    }
    dress(original)
    let showTitle = (!compact || mode == .book) && !game3D && detached
    heading.isHidden = !showTitle
    emblem.isHidden = !showTitle
    let titleY = compact ? row + (w < 308 ? 106 : 66) : row
    emblem.frame = CGRect(x: l + 6, y: titleY - 11, width: 22, height: 22)
    heading.frame = CGRect(x: l + 36, y: titleY - 19, width: 205, height: 38)
    heading.text = title
    if !compact && enhanced {
      heading.frame.origin.x = l + 54
      emblem.isHidden = true
    }
  }
  /// The keys keep their touch and their haptics. What is seen of them is part of the hardware's photograph.
  private func mould(_ plan: DeckPlan, _ enhanced: Bool) {
    mode = .portrait
    frame = plan.deck
    heading.isHidden = true
    emblem.isHidden = true
    useless = enhanced ? [] : [.gba]
    if gameWidth() != 240 { useless.formUnion([.l, .r]) }
    wanted = [:]
    interest.withLock { $0 = [] }
    keys["GBA"]?.accessibilityLabel = "3D"
    shell.frame = bounds
    shell.arrange(plan)
    shell.load(plan)
    seat(plan)
    reveal()
  }
  private func seat(_ plan: DeckPlan) {
    let held = shell.name == plan.name
    if held { shell.close(plan, flip: !useless.contains(.gba)) }
    for name in plan.form.keys.keys {
      guard let hit = plan.target(name) else { continue }
      let middle = CGPoint(x: hit.midX, y: hit.midY)
      let size = hit.size
      if name == "pad" {
        (cross.bounds, cross.center) = (CGRect(origin: .zero, size: size), middle)
        if held { cross.dress(shell, plan) }
        continue
      }
      guard let view = keys[Self.moulds[name] ?? ""] else { continue }
      (view.bounds, view.center) = (CGRect(origin: .zero, size: size), middle)
      let plate = held ? shell.plate(name, plan) : nil
      let frame = plate?.frame.offsetBy(dx: -view.frame.minX, dy: -view.frame.minY) ?? .zero
      view.sink(plate?.image, frame, moulded: true)
    }
  }
  private static let moulds = [
    "a": "A", "b": "B", "l": "L", "r": "R", "select": "Select", "start": "Start", "flip": "GBA", "library": "Library",
  ]
}
