import UIKit

private func ink(_ value: Int, _ opacity: CGFloat = 1) -> UIColor {
  UIColor(
    red: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
    blue: CGFloat(value & 255) / 255, alpha: opacity)
}
private func caption(_ size: CGFloat, _ weight: UIFont.Weight = .bold) -> UILabel {
  let l = UILabel()
  let f = UIFont.systemFont(ofSize: size, weight: weight)
  l.font = f
  l.adjustsFontSizeToFitWidth = true
  l.textColor = ink(0xfffcf2)
  return l
}
// The moving edge changes only the alpha of existing artwork. A second,
// narrow path catches the light inside the painted silhouette.
private enum InkPass {
  static func sweep(_ layer: CALayer, paint: Brush? = nil, leaving copy: UIView? = nil, delay: Double = 0)
  {
    guard !UIAccessibility.isReduceMotionEnabled, !layer.bounds.isEmpty else { return }
    let leaving = copy != nil
    let box = layer.bounds.insetBy(dx: -9, dy: -6)
    let wet = paint?.wetLayer()
    let mask = CAShapeLayer()
    mask.contentsScale = layer.contentsScale
    var shapes = [CGPath]()
    var highlights = [CGPath]()
    // The margin clears the shadow. Only the actual brush footprint sets
    // the bristle length, especially on the three compact partner buttons.
    let size = paint?.bounds.size ?? layer.bounds.size
    let reach = min(48, size.width * 0.20, size.height * 0.55)
    let lobes: [CGFloat] = [
      -0.6, -0.2, 0.12, -0.28, 0.51, 0.25, 0.62, 0.77, 0.54, 0.85, 0.44, 0.53, 0.12, 0.31, -0.15,
      -0.46, -0.41,
    ]
    for frame in 0...20 {
      let u = CGFloat(frame) / 20
      // Load and lift over the stroke itself. The outer bristles flex with
      // the changing load, then catch up without pulling pigment backwards.
      let pressure = 4 * u * (1 - u)
      let x = box.minX + box.width * u
      let path = CGMutablePath()
      let shine = wet.map { _ in CGMutablePath() }
      let edge = leaving ? box.maxX : box.minX
      path.move(to: CGPoint(x: edge, y: box.minY))
      var previous = CGPoint.zero
      var trail = [CGPoint]()
      for (i, lobe) in lobes.enumerated() {
        let t = CGFloat(i) / CGFloat(lobes.count - 1)
        let flex = 0.16 * (1 - 2 * u) * sin(13 * t) + 0.08 * pressure * cos(8 * t)
        let bow = 0.32 - 0.64 * t + lobe + flex
        let p = CGPoint(x: x + reach * pressure * bow, y: box.minY + box.height * t)
        if i == 0 {
          path.addLine(to: p)
          shine?.move(to: p)
        } else {
          let middle = CGPoint(x: (p.x + previous.x) * 0.5, y: (p.y + previous.y) * 0.5)
          path.addQuadCurve(to: middle, control: previous)
          shine?.addQuadCurve(to: middle, control: previous)
        }
        if wet != nil {
          let width = reach * pressure * (0.23 + 0.10 * sin(17 * t + 2 * u))
          trail.append(CGPoint(x: p.x - width, y: p.y))
        }
        previous = p
      }
      path.addLine(to: previous)
      path.addLine(to: CGPoint(x: edge, y: box.maxY))
      path.closeSubpath()
      shapes.append(path)
      if let paint, let shine, let last = trail.last {
        shine.addLine(to: previous)
        // Match the front's quadratic segments in reverse. A straight
        // polyline here can cross the rounded front at a tight bend.
        shine.addLine(to: last)
        previous = last
        for p in trail.dropLast().reversed() {
          let middle = CGPoint(x: (p.x + previous.x) * 0.5, y: (p.y + previous.y) * 0.5)
          shine.addQuadCurve(to: middle, control: previous)
          previous = p
        }
        shine.addLine(to: previous)
        shine.closeSubpath()
        var offset = CGAffineTransform(translationX: -paint.frame.minX, y: -paint.frame.minY)
        if paint.layer === layer { offset = .identity }
        highlights.append(shine.copy(using: &offset)!)
      }
    }
    let stroke = CAKeyframeAnimation(keyPath: "path")
    stroke.values = shapes
    stroke.duration = leaving ? 0.19 : size.height < 80 ? 0.46 : 0.52
    stroke.timingFunction = CAMediaTimingFunction(controlPoints: 0.26, 0.23, 0.55, 1)
    stroke.beginTime = CACurrentMediaTime() + delay
    stroke.fillMode = .backwards
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    CATransaction.setCompletionBlock { [weak layer, weak copy] in
      if layer?.mask === mask { layer?.mask = nil }
      wet?.removeFromSuperlayer()
      copy?.removeFromSuperview()
    }
    mask.path = shapes.last
    layer.mask = mask
    mask.add(stroke, forKey: "flow")
    if let wet {
      stroke.values = highlights
      wet.add(stroke, forKey: "wet")
    }
    CATransaction.commit()
  }

  static func fade(_ layer: CALayer, leaving copy: UIView? = nil) {
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let leaving = copy != nil
    let reveal = CABasicAnimation(keyPath: "opacity")
    reveal.fromValue = leaving ? 1 : 0
    reveal.toValue = leaving ? 0 : 1
    reveal.beginTime = CACurrentMediaTime() + (leaving ? 0 : 0.16)
    reveal.fillMode = .backwards
    reveal.duration = leaving ? 0.12 : 0.28
    CATransaction.begin()
    if leaving {
      CATransaction.setDisableActions(true)
      CATransaction.setCompletionBlock { [weak copy] in copy?.removeFromSuperview() }
      layer.opacity = 0
    }
    layer.add(reveal, forKey: "fade")
    CATransaction.commit()
  }

  // Capture each control in place, before the cartridge reuses it. A
  // partially revealed button must never stamp its finished artwork.
  static func finish(_ view: UIView, paint: Brush? = nil, into parent: UIView?) {
    let layer = view.layer
    defer {
      layer.removeAnimation(forKey: "fade")
      if let paint {
        layer.mask?.removeAnimation(forKey: "flow")
        layer.mask = nil
        paint.wet?.removeAnimation(forKey: "wet")
        paint.wet?.removeFromSuperlayer()
      }
    }
    guard let parent, !view.isHidden, !view.bounds.isEmpty else { return }
    let live = layer.presentation()
    var box = view.bounds
    var clip: CGPath?
    if paint != nil, layer.mask != nil {
      guard let edge = (live?.mask as? CAShapeLayer)?.path else { return }
      box = box.intersection(edge.boundingBoxOfPath)
      guard !box.isEmpty, box.width * layer.contentsScale >= 1 else { return }
      clip = edge
    } else if layer.animation(forKey: "fade") != nil, (live?.opacity ?? 0) == 0 {
      return
    }
    // Reuse the composited pixels of a shadowed button. Drawing its shadow
    // into a CPU bitmap can take longer than a frame. Freeze the visible
    // brush edge inside the copy so the outgoing sweep can use its own mask.
    let ghost: UIView
    if let live, !live.isHidden, live.opacity == 1, live.shadowOpacity > 0,
      let snapshot = view.snapshotView(afterScreenUpdates: false)
    {
      if let clip {
        let mask = CAShapeLayer()
        mask.frame = snapshot.bounds
        mask.contentsScale = layer.contentsScale
        mask.path = clip
        snapshot.layer.mask = mask
      }
      ghost = UIView(frame: CGRect(origin: .zero, size: box.size))
      ghost.clipsToBounds = true
      snapshot.frame = view.bounds.offsetBy(dx: -box.minX, dy: -box.minY)
      ghost.addSubview(snapshot)
    } else {
      let bitmap = UIGraphicsImageRenderer(bounds: box).image { context in
        if let clip {
          context.cgContext.addPath(clip)
          context.cgContext.clip()
        }
        (live ?? layer).render(in: context.cgContext)
      }
      ghost = UIImageView(image: bitmap)
      ghost.bounds = CGRect(origin: .zero, size: box.size)
    }
    // A press can still be springing back when the next page arrives.
    let destination: CGRect
    if let live, let container = parent.layer.presentation() {
      destination = live.convert(box, to: container)
    } else {
      destination = layer.convert(box, to: parent.layer)
    }
    ghost.center = CGPoint(x: destination.midX, y: destination.midY)
    ghost.transform = CGAffineTransform(
      scaleX: destination.width / box.width, y: destination.height / box.height)
    parent.addSubview(ghost)
    if let paint, !paint.isHidden {
      sweep(ghost.layer, leaving: ghost)
    } else {
      fade(ghost.layer, leaving: ghost)
    }
  }
}
// A dry ink swash. The hit area stays rectangular and independent of the paint.
private final class Brush: UIView {
  private(set) weak var wet: CAShapeLayer?
  var pigment = ink(0x10151b) { didSet { setNeedsDisplay() } }
  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    isUserInteractionEnabled = false
    contentMode = .redraw
  }
  required init?(coder: NSCoder) { fatalError() }
  private var swash: CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 0.035, y: 0.23))
    p.addCurve(
      to: CGPoint(x: 0.955, y: 0.058), control1: CGPoint(x: 0.25, y: 0.12),
      control2: CGPoint(x: 0.68, y: 0.057))
    p.addQuadCurve(to: CGPoint(x: 0.915, y: 0.22), control: CGPoint(x: 0.963, y: 0.084))
    p.addLine(to: CGPoint(x: 0.94, y: 0.19))
    p.addCurve(
      to: CGPoint(x: 0.86, y: 0.80), control1: CGPoint(x: 0.91, y: 0.36),
      control2: CGPoint(x: 0.91, y: 0.72))
    p.addQuadCurve(to: CGPoint(x: 0.04, y: 0.94), control: CGPoint(x: 0.50, y: 0.84))
    p.addLine(to: CGPoint(x: 0.08, y: 0.78))
    p.addLine(to: CGPoint(x: 0.047, y: 0.82))
    p.addLine(to: CGPoint(x: 0.10, y: 0.26))
    p.closeSubpath()
    // A few long, curved dry filaments left by the outside bristles.
    for i in 0..<12 {
      let x = CGFloat(i % 6) * 0.14
      let y: CGFloat = (i < 6 ? 0.18 : 0.974) - 0.16 * x
      let len = 0.17 + 0.09 * abs(sin(CGFloat(i) * 5.2))
      p.move(to: CGPoint(x: x, y: y))
      p.addQuadCurve(
        to: CGPoint(x: min(0.99, x + len), y: y - 0.047),
        control: CGPoint(x: x + 0.13, y: y - 0.036))
      p.addLine(to: CGPoint(x: x + 0.055, y: y + 0.009))
      p.closeSubpath()
    }
    var scale = CGAffineTransform(scaleX: bounds.width, y: bounds.height)
    return p.copy(using: &scale)!
  }
  func wetLayer() -> CAShapeLayer {
    let clip = CAShapeLayer()
    clip.frame = bounds
    clip.contentsScale = layer.contentsScale
    clip.path = swash
    let highlight = CAShapeLayer()
    highlight.frame = bounds
    highlight.contentsScale = layer.contentsScale
    highlight.fillColor = ink(0xffedbb, 0.34).cgColor
    highlight.mask = clip
    layer.insertSublayer(highlight, at: 0)
    wet = highlight
    return highlight
  }
  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    c.setFillColor(pigment.cgColor)
    c.addPath(swash)
    c.fillPath()
  }
}
private func actionFont(_ size: CGFloat) -> UIFont {
  UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
}
private final class Command: UIButton {
  let reorder = UILongPressGestureRecognizer()
  private let cap = Brush(), name = caption(22), detail = caption(13), line = UIView()
  private var main = false, secondary = false
  override init(frame: CGRect) {
    super.init(frame: frame)
    isAccessibilityElement = true
    layer.shadowOffset = CGSize(width: 0, height: 3)
    layer.shadowOpacity = 0.55
    layer.shadowRadius = 3
    for v in [cap, line, name, detail] {
      v.isUserInteractionEnabled = false
      addSubview(v)
    }
    name.textAlignment = .center
    detail.textColor = ink(0xffdf65)
    detail.textAlignment = .center
    line.backgroundColor = ink(0xffffff, 0.38)
  }
  required init?(coder: NSCoder) { fatalError() }
  func set(_ text: String, _ pp: String? = nil, safariIndex: Int? = nil) {
    main = safariIndex == 0 || text == "Fight"
    secondary = safariIndex.map { $0 > 0 } ?? ["Bag", "Pokémon", "Run"].contains(text)
    let hot = main || ["Yes", "Pound", "Scratch", "Tackle"].contains(text)
    cap.pigment = hot ? ink(0xe92d36) : ink(0x0d1622, 0.91)
    cap.isHidden = secondary || text == "Continue"
    line.isHidden = !secondary
    name.textAlignment = secondary ? .left : .center
    name.font = actionFont(main ? 55 : secondary ? 24 : 26)
    name.textColor = ink(0xfffcf2)
    detail.textColor = ink(0xffdf91)
    name.text = (text == "Continue" ? "Continue  ›" : text).uppercased()
    detail.text = pp
    accessibilityIdentifier = text
    accessibilityLabel = text
    accessibilityValue = pp
    setNeedsLayout()
  }
  func demonstrate(_ selected: Bool) {
    cap.isHidden = false
    cap.pigment = selected ? ink(0xffbb45) : ink(0x0d1622, 0.85)
    name.textColor = selected ? ink(0x141d30) : ink(0xfffcf2)
    detail.textColor = name.textColor
    if selected { name.text = "› " + (name.text ?? "") }
  }
  func paintIn() {
    if cap.isHidden { InkPass.fade(layer) } else { InkPass.sweep(layer, paint: cap, delay: 0.08) }
  }
  func finish(into parent: UIView?) {
    InkPass.finish(self, paint: cap, into: parent)
    layer.removeAnimation(forKey: "press")
    transform = .identity
  }
  override var isHighlighted: Bool {
    didSet {
      name.textColor = isHighlighted ? ink(0xffdd51) : ink(0xfffcf2)
      guard !UIAccessibility.isReduceMotionEnabled else { return }
      // A single replaceable press, even if down/up arrive in the same frame.
      let scale: CGFloat = isHighlighted ? 0.93 : 1
      let press = CABasicAnimation(keyPath: "transform.scale")
      press.fromValue = (layer.presentation() ?? layer).affineTransform().a
      press.toValue = scale
      press.duration = 0.09
      press.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      transform = CGAffineTransform(scaleX: scale, y: scale)
      layer.add(press, forKey: "press")
    }
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let h = bounds.height
    cap.frame = main ? bounds.insetBy(dx: 0, dy: 9) : bounds
    name.bounds = CGRect(
      x: 0, y: 0, width: w * 0.79, height: h * (detail.text == nil ? 0.88 : 0.56))
    name.center = CGPoint(x: w * 0.5, y: h * (detail.text == nil ? 0.48 : 0.36))
    name.transform = CGAffineTransform(rotationAngle: main ? -0.083 : secondary ? 0 : -0.038)
    detail.frame = CGRect(x: 0, y: h * 0.55, width: w, height: h * 0.28)
    line.frame = CGRect(x: 0, y: h - 1, width: w, height: 1)
  }
}
// Keep the live field visible while the game waits for each stat confirmation.
private final class GrowthSheet: UIView {
  let backing = Brush()
  let numerals = (0..<6).map { _ in caption(20) }
  let labels = ["Max. HP", "Attack", "Defense", "Sp. Atk", "Sp. Def", "Speed"].map {
    let label = caption(14, .semibold)
    label.text = $0
    label.textColor = ink(0xb5cad8)
    return label
  }
  private var last: Duel.Growth?
  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isHidden = true
    backing.pigment = ink(0x08141e, 0.94)
    addSubview(backing)
    for label in labels + numerals { addSubview(label) }
    for number in numerals {
      number.font = actionFont(21)
      number.textAlignment = .right
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  func display(_ progress: Duel.Growth?) {
    guard progress != last else { return }
    last = progress
    isHidden = progress == nil
    guard let progress else { return }
    isAccessibilityElement = true
    accessibilityTraits = .staticText
    accessibilityIdentifier = progress.totals ? "Level totals" : "Level gains"
    accessibilityLabel = progress.totals ? "Stats at level \(progress.level)" : "Stat increases"
    accessibilityValue = zip(labels, progress.values).map { label, value in
      "\(label.text ?? "") \(value)"
    }.joined(separator: ", ")
    for (i, number) in numerals.enumerated() {
      let n = progress.values[i]
      number.text = (progress.totals || n < 0 ? "" : "+") + String(n)
      number.textColor = progress.totals ? ink(0xffdd86) : ink(0x83ffd3)
    }
    if !bounds.isEmpty {
      if !progress.totals { InkPass.sweep(layer, paint: backing) }
      for number in numerals { InkPass.fade(number.layer) }
    }
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    backing.frame = bounds.insetBy(dx: -5, dy: -7)
    let columns = bounds.width > 460 ? 3 : 2
    let w = bounds.width * 0.82 / CGFloat(columns)
    let h = bounds.height * 0.78 / CGFloat(6 / columns)
    for i in labels.indices {
      let x = bounds.width * 0.09 + CGFloat(i % columns) * w
      let y = bounds.height * 0.11 + CGFloat(i / columns) * h
      labels[i].frame = CGRect(x: x+5, y: y, width: w * 0.6, height: h)
      numerals[i].frame = CGRect(x: x + w * 0.62, y: y, width: w * 0.3, height: h)
    }
  }
}

final class EncounterHUD: UIView {
  private let stopRecord = RecordStopButton(frame: .zero)
  private let growth = GrowthSheet()
  private let score = ArenaScoreView(), scorePaper = Brush()
  private let title = caption(20), enemy = StagePlate(), status = StagePlate(), panel = CAGradientLayer()
  private let original = UIButton(type: .system), back = UIButton(type: .system)
  private let banner = Brush(), move = caption(24, .heavy), actor = caption(11, .heavy)
  private let commands = UIView()
  private let outgoing = UIView()
  private var resultText = false
  private var keys = [Command]()
  private weak var event: Encounter?
  private var signature = "", page = ""
  var controllerNavigation = false
  private let board = StageBoard()
  private let headline = TakeTitle()
  private var menuTop: CGFloat = 0
  private var pressedMode: Int32?
  var revert: (() -> Void)?
  var layout: Layout?
  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    layer.addSublayer(panel)
    panel.colors = [
      ink(0x0a162b, 0).cgColor, ink(0x0a162b, 0.56).cgColor, ink(0x091327, 0.93).cgColor,
    ]
    for v in [status, enemy, commands, banner, headline] { addSubview(v) }
    outgoing.isUserInteractionEnabled = false
    outgoing.accessibilityElementsHidden = true
    insertSubview(outgoing, belowSubview: commands)
    commands.addSubview(growth)
    scorePaper.pigment = ink(0x08141e, 0.94)
    scorePaper.isHidden = true
    score.isOpaque = false
    score.contentMode = .redraw
    score.isAccessibilityElement = true
    score.isUserInteractionEnabled = false
    scorePaper.addSubview(score)
    commands.addSubview(scorePaper)
    commands.addSubview(title)
    commands.isHidden = true
    banner.isHidden = true
    title.numberOfLines = 2
    title.textAlignment = .center
    title.layer.shadowOpacity = 0.65
    title.layer.shadowRadius = 4
    title.layer.shadowOffset = CGSize(width: 0, height: 2)
    title.font = UIFont(name: "AvenirNext-DemiBold", size: 19)
    banner.pigment = ink(0x08141e, 0.94)
    move.font = actionFont(28)
    banner.addSubview(move)
    banner.addSubview(actor)
    actor.textAlignment = .center
    move.textAlignment = .center
    for i in 0..<4 {
      let k = Command()
      k.tag = i
      k.reorder.addTarget(self, action: #selector(reorder(_:)))
      k.addGestureRecognizer(k.reorder)
      keys.append(k)
      commands.addSubview(k)
      k.addAction(
        UIAction { [weak self] _ in self?.pressedMode = self?.event?.mode }, for: .touchDown)
      k.addAction(UIAction { [weak self] _ in self?.tap(i) }, for: .touchUpInside)
    }
    for b in [original, back] {
      b.tintColor = .white
      b.backgroundColor = .clear
      b.layer.cornerRadius = 19
      b.layer.borderColor = ink(0xffffff, 0.3).cgColor
      b.layer.shadowOpacity = 0.7
      b.layer.shadowRadius = 2
      b.layer.shadowOffset = CGSize(width: 0, height: 1)
      b.setImage(
        UIImage(systemName: b === back ? "arrow.uturn.backward" : "gamecontroller.fill"),
        for: .normal)
      b.accessibilityIdentifier = b === back ? "Back" : "GBA"
      b.accessibilityLabel = b.accessibilityIdentifier
      commands.addSubview(b)
    }
    addSubview(stopRecord)
    stopRecord.addAction(
      UIAction { [weak self] _ in
        guard let e = self?.event, e.duel.active, e.duel.canStopRecord else { return }
        e.select(-2)
      }, for: .touchUpInside)
    original.addAction(UIAction { [weak self] _ in self?.revert?() }, for: .touchUpInside)
    back.addAction(UIAction { [weak self] _ in self?.event?.select(-2) }, for: .touchUpInside)
    NotificationCenter.default.addObserver(
      self, selector: #selector(motionChanged),
      name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
  }
  required init?(coder: NSCoder) { fatalError() }
  var plated = false  // The touch controls show the way to the original picture
  @objc private func motionChanged() {
    if UIAccessibility.isReduceMotionEnabled { finishPass() }
  }
  private func finishPass(erase: Bool = false) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for ghost in outgoing.subviews { ghost.removeFromSuperview() }
    let target = erase && !UIAccessibility.isReduceMotionEnabled ? outgoing : nil
    let row = commands.isHidden ? nil : target
    for v in [title, original, back] { InkPass.finish(v, into: row) }
    for k in keys { k.finish(into: row) }
    InkPass.finish(banner, paint: banner, into: banner.alpha > 0.5 ? target : nil)
    panel.removeAnimation(forKey: "shade")
    if !erase {
      enemy.settle()
      status.settle()
    }
    CATransaction.commit()
  }
  @objc private func reorder(_ press: UILongPressGestureRecognizer) {
    guard press.state == .began, pressedMode == 5, let event, event.mode == 5,
      let button = press.view as? Command
    else { return }
    pressedMode = nil
    event.select(button.tag, reorder: true)
    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
  }
  private func tap(_ i: Int) {
    defer { pressedMode = nil }
    guard let event, pressedMode == nil || pressedMode == event.mode else { return }
    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    event.select(event.mode == 3 && !(event.duel.active && event.duel.choices) ? -1 : i)
  }
  func update(_ e: Encounter?) {
    guard let e, e.mode > 0 else {
      if !isHidden { finishPass() }
      isHidden = true
      signature = ""
      page = ""
      event = nil
      board.reset()
      return
    }
    event = e
    isHidden = false
    defer { hang(e) }
    let a = e.ally
    let b = e.foe
    let shot = e.inBattle ? e.shot : nil
    let capture = e.duel.active ? e.duel.capture : nil
    let recorded = e.duel.active && e.duel.recorded
    stopRecord.isHidden = !recorded || !e.duel.canStopRecord
    let palace = e.duel.active && e.duel.palace
    let safari = e.duel.active ? e.duel.safari : nil
    let release = capture?.banner(e.caption)
    let lesson = e.duel.active ? e.duel.lesson : nil
    let bag = lesson.flatMap { $0.phase == TutorialBag ? $0.bag : nil }
    let showBag = bag != nil
    let bagKey = bag.map { "\($0.item)/\($0.actionCount)/\($0.pointer)/\($0.actionCursor)" } ?? ""
    let demonstrate = lesson != nil && (e.mode >= 4 || showBag)
    let transient =
      e.mode == 3 && !e.opponentOnly
      && (e.caption == e.name.uppercased() || e.caption.hasPrefix("Go!")
        || e.caption.hasPrefix("TYPE")
        || e.caption.hasPrefix("What will"))
    let intro = e.opponentOnly && !e.caption.contains("appeared")
    let result = e.resolving && e.caption.hasSuffix(" fell!")
    let gain = e.duel.active ? e.duel.growth : nil
    growth.display(gain)
    let card =
      e.duel.active
      ? e.duel.arena.flatMap {
        ArenaScore($0.judgment, outcome: $0.outcome, ally: e.name, foe: e.opponentName)
      } : nil
    if scorePaper.isHidden, card != nil { InkPass.sweep(scorePaper.layer, paint: scorePaper) }
    scorePaper.isHidden = card == nil
    score.display(card)
    let awaitingInput = e.duel.active && (gain != nil || e.duel.waiting || e.duel.choices || e.mode >= 4)
    let hidden =
      card == nil && !showBag && !awaitingInput
      && (capture?.throwing == true || intro || shot != nil || e.striking || transient
        || e.resolving || e.sending || (e.duel.active && e.mode == 3 && e.caption.isEmpty))
    if let beat = shot {
      banner.alpha = CGFloat(1 - smooth(beat.age, 85, 112))
    }
    if let release { banner.alpha = CGFloat(release.opacity) }
    let ending = e.finish.map { $0.won ? "won" : "lost" } ?? ""
    let next =
      "\(card?.result ?? "")/\(ending)/\(bagKey)/\(demonstrate)/\(capture != nil)/\(release != nil)/\(gain?.totals.description ?? "-")/\(e.duel.active && e.duel.choices)/\(e.sending)/\(result)/\(e.mode)/\(hidden)/\(shot?.move.rawValue ?? "")/\(shot?.side ?? 0)"
    let key =
      "\(controllerNavigation)/\(e.duel.reorderFrom ?? -1)/\(recorded)/\(palace)/\(safari?.balls ?? -1)/\(e.cursor)/\(e.duel.allyStatus)/\(e.duel.foeStatus)/\(a.level)/\(b.level)/\(e.opponentName)/\(e.name)/\(e.duel.moves)/\(next)/\(e.opponentOnly)/\(e.starter)/\(e.caption)/\(a.hp)/\(b.hp)/\(a.pp1)/\(a.pp2)"
    if key == signature { return }
    signature = key
    let entering = next != page
    if entering {
      let old = panel.presentation()?.opacity ?? panel.opacity
      if !page.isEmpty { finishPass(erase: window != nil) }
      page = next
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      panel.opacity = hidden ? 0 : 1
      CATransaction.commit()
      if !UIAccessibility.isReduceMotionEnabled {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = old
        fade.toValue = panel.opacity
        fade.duration = 0.17
        panel.add(fade, forKey: "shade")
      }
    }
    commands.isHidden = hidden
    title.isHidden = hidden
    original.isHidden = hidden || plated
    back.isHidden = hidden || demonstrate || e.mode != 5
    banner.isHidden = release == nil && shot == nil && !result && !e.sending
    resultText = result && shot == nil
    actor.isHidden = resultText
    move.font = resultText ? UIFont(name: "AvenirNext-DemiBold", size: 19) : actionFont(28)
    if let release {
      actor.text = release.who.uppercased()
      actor.textColor = ink(0xffdc67)
      move.text = release.item.uppercased()
    } else if let beat = shot {
      actor.text = beat.side > 0 ? e.name.uppercased() : e.opponentName.uppercased()
      actor.textColor = ink(beat.side > 0 ? 0x83ffd3 : 0xffc08d)
      move.text = beat.move.rawValue.uppercased()
    } else if e.sending {
      banner.alpha = 1
      actor.text = "GO!"
      actor.textColor = ink(0xffdc67)
      move.text = e.name.uppercased()
    } else if result {
      banner.alpha = 1
      move.text = e.caption
    }
    var options = [String]()
    if let bag {
      let action = bag.actionCount > 0
      let item = Duel.text(bag.label).capitalized
      title.text = action ? Duel.text(bag.detail).replacingOccurrences(of: "\n", with: " ") :
        (bag.pocket == 1 ? "Poké Balls" : "Items")
      options = action ? ["Use", "Cancel"] : [item, Duel.text(bag.close).capitalized]
    } else if !hidden {
      switch e.mode {
      case 1:
        title.text = "Choose a partner"
        options = e.partners
      case 2:
        title.text = "Choose \(e.name)?"
        options = ["Yes", "No"]
      case 4:
        title.text =
          lesson == nil && safari == nil
          ? cartridgeText(0x085c_c9f3, until: 0xfd) + e.name + cartridgeText(0x085c_c9ff)
          : e.duel.page
        options = safari?.actions ?? ["Fight", "Bag", "Pokémon", "Run"]
      case 5:
        title.text = "Choose a move"
        if e.duel.active {
          options = e.duel.moves.map { $0.name }
        } else {
          options = [a.first, a.second].enumerated().map { index, id in
            Duel.calledMove(id)?.capitalized ?? "Move \(index + 1)"
          }
        }
        if e.duel.active, let held = e.duel.reorderFrom, options.indices.contains(held) {
          title.text = "Swap \(options[held]) with…"
        }
      default:
        title.text =
          !e.duel.active && (e.caption.count < 4 || e.caption == "ZIGZAGOON") ? "A wild Zigzagoon" : e.caption
        if e.duel.active, HitResult.speaks(e.caption) { title.text = "" }
        if let gain { title.text = "\(gain.name)   Lv. \(gain.level)" }
        options = e.duel.active && e.duel.choices ? ["Yes","No"] : ["Continue"]
        if recorded || (lesson != nil && !e.duel.waiting) { options = [] }
      }
    }
    for (i, k) in keys.enumerated() {
      k.isHidden = i >= options.count
      if !k.isHidden {
        let pp = e.mode == 5 && e.duel.active ? e.duel.moves[i].pp : (i == 0 ? a.pp1 : a.pp2)
        let quantity = bag.map { i == 0 && $0.actionCount == 0 ? "× \($0.quantity)" : "" }
        if palace, e.mode == 4, i == 0 {
          k.set(options[i], "Auto move")
        } else if let safari, e.mode == 4 {
          k.set(options[i], i == 0 ? "× \(safari.balls)" : nil, safariIndex: i)
        } else {
          k.set(options[i], e.mode == 5 ? "\(pp) PP" : (quantity == "" ? nil : quantity))
        }
        let movable =
          e.mode == 5 && e.duel.active && !demonstrate
          && e.duel.reorderFrom == nil && options.count > 1
        k.reorder.isEnabled = movable
        k.accessibilityHint = movable ? "Touch and hold to reorder" : nil
        let navigating = controllerNavigation && options.count > 1
        let cursor = bag.map { $0.actionCount == 0 ? $0.cursor : $0.actionCursor } ?? e.cursor
        if demonstrate || (e.mode == 5 && e.duel.reorderFrom != nil) || navigating {
          k.demonstrate(i == Int(cursor))
        }
        k.isUserInteractionEnabled = !demonstrate
        k.accessibilityTraits = demonstrate ? [.staticText] : navigating && i == Int(cursor) ? [.button, .selected] : [.button]
      }
    }
    setNeedsLayout()
    if entering {
      layoutIfNeeded()
      if !commands.isHidden {
        for v in [title, original, back] where !v.isHidden { InkPass.fade(v.layer) }
        for k in keys where !k.isHidden { k.paintIn() }
      }
      if !banner.isHidden { InkPass.sweep(banner.layer, paint: banner, delay: 0.06) }
    }
  }
  // Every tick, after the camera has settled for the previous frame.
  private func hang(_ e: Encounter) {
    var labels: CGFloat = 1
    if e.inBattle, let run = e.take, let layout {
      let screen = run.take.screen(run.cue, e.takeCourt)
      labels = CGFloat(screen.labels)
      banner.isHidden = true
      headline.frame = bounds
      headline.show(screen, move: run.move.rawValue, who: run.side > 0 ? e.name : e.opponentName,
                    in: bounds.intersection(layout.screen))
    } else {
      headline.isHidden = true
    }
    board.veil = labels
    guard e.inBattle, let layout else {
      board.reset()
      enemy.isHidden = true
      status.isHidden = true
      return
    }
    let live = e.duel.active
    let cards = live ? e.duel.cards : nil
    func card(_ mon: Combatant, _ name: String, _ ally: Bool) -> StageCard {
      let mon = (hp: Int32(mon.hp), maxHP: Int32(mon.maxHP), level: Int32(mon.level))
      var result = StageCard(name: name, ally: ally)
      if let cards { result = ally ? cards.0 : cards.1 }
      // The presentation holds a hit until its blow lands.
      result.hp = mon.hp
      result.maxHP = mon.maxHP
      result.level = mon.level
      return result
    }
    enemy.show(card(e.foe, e.opponentName, false), identity: "\(e.foe.species)/\(e.opponentName)/\(e.foe.maxHP)")
    status.show(card(e.ally, e.name, true), identity: "\(e.ally.species)/\(e.name)")
    enemy.accessibilityIdentifier = e.foe.hp > 0 ? "Opponent" : live ? "Fainted" : "Victory"
    status.accessibilityIdentifier = "Ally"

    let lesson = live ? e.duel.lesson : nil
    let bare = e.finish != nil || (live && e.duel.capture != nil) || e.opponentOnly || e.sending
      || (lesson.map { $0.phase == TutorialBag } ?? false)
    let beat = e.shot
    // A plate steps out only while its owner is off the mark on a strike,
    // and never while its own health is changing.
    func standing(_ ally: Bool) -> Bool {
      if live, let safari = e.duel.safari, ally || safari.offstage { return false }
      if bare || (ally && lesson?.coaching == true) { return false }
      // A take brings back only the label whose health changes.
      if let run = e.take, ally == (run.side > 0) || labels == 0 { return false }
      if beat != nil, e.stage.away(ally: ally), !(ally ? status : enemy).stirring { return false }
      if (ally ? e.ally.hp : e.foe.hp) == 0 { return !live || beat != nil }
      if !ally, let age = e.foeThrow { return age > 60 }
      return true
    }
    func item(_ plate: StagePlate, _ ally: Bool) -> StageBoard.Item {
      let perch = e.stage.perch(ally: ally, e)
      func screen(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * bounds.width, y: p.y * bounds.height) }
      func screen(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX * bounds.width, y: r.minY * bounds.height,
               width: r.width * bounds.width, height: r.height * bounds.height)
      }
      return StageBoard.Item(plate: plate, crown: perch.map { screen($0.crown) },
                             face: perch.map { screen($0.face) }, body: perch.map { screen($0.body) },
                             visible: standing(ally))
    }
    var area = bounds.inset(by: safeAreaInsets).intersection(layout.screen).insetBy(dx: 6, dy: 2)
    if !commands.isHidden, menuTop > area.minY + 120, area.maxY > menuTop {
      area.size.height = menuTop - area.minY
    }
    board.settle([item(enemy, false), item(status, true)], in: area, calm: beat != nil,
                 quiet: UIAccessibility.isReduceMotionEnabled)
  }
  private func controlArea(_ layout: Layout) -> CGRect {
    let safe = bounds.inset(by: safeAreaInsets).insetBy(dx: 12, dy: 9)
    let split = layout.mode == .book || layout.mode == .table
    var controls = safe
    if bounds.height > bounds.width && layout.mode != .book {
      controls.origin.x = 17
      controls.size.width = bounds.width - 34
    }
    return split ? controls.intersection(layout.deck.insetBy(dx: 12, dy: 12)) : controls
  }

  private func wideRow(_ area: CGRect) -> Bool { area.width > 590 && area.height < 440 }

  var controllerUsesWideRow: Bool {
    guard let layout else { return false }
    return wideRow(controlArea(layout))
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    commands.frame = bounds
    guard let layout, let e = event else { return }
    let safe = bounds.inset(by: safeAreaInsets).insetBy(dx: 12, dy: 9)
    let split = layout.mode == .book || layout.mode == .table
    // Duo's corner camera reserves a side inset for the whole window.
    // Only the status row occupies that corner in portrait.
    var controls = safe
    if bounds.height > bounds.width && layout.mode != .book {
      controls.origin.x = 17
      controls.size.width = bounds.width - 34
    }
    let area = controlArea(layout)
    let focus = safe.intersection(layout.screen)
    guard !area.isEmpty, !focus.isEmpty else { return }
    // Clips and snapshots are local to the previous deck size.
    if outgoing.frame != area {
      if !outgoing.bounds.isEmpty { finishPass() }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      outgoing.frame = area
      CATransaction.commit()
    }
    let stage = split ? focus : controls
    let bannerWidth = resultText ? min(stage.width, 410) : 168
    banner.frame = CGRect(
      x: stage.midX - bannerWidth / 2, y: stage.maxY - 75, width: bannerWidth, height: 59)
    actor.frame = CGRect(x: 8, y: 7, width: 152, height: 15)
    move.frame =
      resultText
      ? banner.bounds.insetBy(dx: bannerWidth * 0.12, dy: 9)
      : CGRect(x: 8, y: 20, width: 152, height: 32)
    let wide = wideRow(area)
    let count = keys.filter { !$0.isHidden }.count
    let rows = !wide && (e.mode == 4 || (e.mode == 5 && count > 2)) ? 2 : 1
    let cols = max(1, (count + rows - 1) / rows)
    let w = min(area.width, wide ? 740 : 490)
    let h = min(65, (area.height - 65) / CGFloat(rows))
    let total = CGFloat(rows) * (h + 9) + 48
    let box = CGRect(x: area.midX - w / 2, y: area.maxY - total, width: w, height: total)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let start = layout.mode == .book ? layout.deck.minX : 0
    panel.frame = CGRect(
      x: start, y: box.minY - 72, width: bounds.maxX - start, height: bounds.maxY - box.minY + 72)
    CATransaction.commit()
    menuTop = split ? .greatestFiniteMagnitude : box.minY - 4
    let sheetHeight = min(134, max(60, box.minY - (split ? area.minY : focus.minY + 52) - 10))
    growth.frame = CGRect(x: box.minX, y: box.minY - sheetHeight - 5, width: w, height: sheetHeight)
    let compact = score.compact
    let cardWidth = min(focus.width, compact ? 238 : 430)
    let bottom = split ? focus.maxY : min(box.minY, focus.maxY)
    let cardHeight = min(compact ? 74 : 174, max(90, bottom - focus.minY - 8))
    scorePaper.frame = CGRect(
      x: focus.midX - cardWidth / 2,
      y: bottom - cardHeight, width: cardWidth, height: cardHeight)
    score.frame = scorePaper.bounds
    stopRecord.frame = CGRect(x: box.maxX - 48, y: area.maxY - 44, width: 48, height: 44)
    original.frame = CGRect(x: box.minX, y: box.minY, width: 46, height: 42)
    back.frame = CGRect(x: box.maxX - 46, y: box.minY, width: 46, height: 42)
    title.frame = CGRect(x: box.minX + 52, y: box.minY - 3, width: w - 104, height: 48)
    if e.mode == 4 && !wide && !title.isHidden {
      let available = box.height - 49
      keys[0].frame = CGRect(x: box.minX, y: box.minY + 50, width: w * 0.51, height: available)
      for i in 1...3 {
        keys[i].frame = CGRect(
          x: box.minX + w * (0.565 - 0.022 * CGFloat(i)),
          y: box.minY + 49 + CGFloat(i - 1) * available / 3, width: w * 0.43, height: available / 3)
      }
      return
    }
    let kw = (w - CGFloat(cols - 1) * 10) / CGFloat(cols)
    for (i, k) in keys.enumerated() where !k.isHidden {
      k.frame = CGRect(
        x: box.minX + CGFloat(i % cols) * (kw + 10), y: box.minY + 50 + CGFloat(i / cols) * (h + 9),
        width: kw, height: h)
    }
  }
}
