import Foundation

struct PartyMember: Equatable {
  let name: String
  let level: Int32
  let icon: UInt32
  let hp, maxHP: Int32
  let status: UInt32
  let held: Bool
  var item: String?
  var itemID: Int32 = 0
  var partner = false
  var towerTrainer: String?
  var egg: Bool { icon == 412 }

  var condition: String? {
    if egg { return nil }
    if hp == 0 { return "FNT" }
    if status & 7 != 0 { return "SLP" }
    if status & 0x88 != 0 { return "PSN" }
    if status & 0x10 != 0 { return "BRN" }
    if status & 0x20 != 0 { return "FRZ" }
    if status & 0x40 != 0 { return "PAR" }
    return nil
  }
}

// Private swiftcall readers in Party.c. The public PartyMenuState and the
// eight cartridge action IDs are also consumed by the battle adapters.
@_silgen_name("partyPanelRead")
private func panelRead(
  _ state: UnsafeMutablePointer<PartyMenuState>, _ actions: UnsafeMutablePointer<UInt8>,
  _ prompt: UnsafeMutablePointer<CChar>, _ labels: UnsafeMutablePointer<CChar>,
  _ item: UnsafeMutablePointer<CChar>
) -> Int32

@_silgen_name("partyHeldName")
private func heldName(_ row: Int32, _ name: UnsafeMutablePointer<CChar>) -> Int32

@_silgen_name("partyTowerSlide")
private func towerSlide() -> UInt32

@_silgen_name("partyPartnerRows")
private func partnerRows(_ name: UnsafeMutablePointer<CChar>) -> UInt32

@_silgen_name("partyGiftRead")
private func giftRead(
  _ state: UnsafeMutablePointer<BagMenuState>, _ labels: UnsafeMutablePointer<CChar>,
  _ stock: UnsafeMutablePointer<Int32>, _ detail: UnsafeMutablePointer<CChar>
) -> Int32

@_silgen_name("partyGiftIcon")
func partyGiftIcon(_ pixels: UnsafeMutablePointer<UInt32>) -> Int32

struct PartyPage: Equatable {
  enum Mode: Int32 {
    case browse = 1
    case printing, waiting, question, changing, letter, arriving, choosingMove
    case targetingHP, donatingHP, receivingHP
  }
  struct Pocket: Equatable {
    let index, first, count: Int
    let names: [String]
    let stock: [Int32]
  }
  let members: [PartyMember]
  let selected, cursor: Int
  let actions: [UInt8]
  let switching, swapping: Bool
  var departing: Bool
  let mode: Mode
  let prompt, item: String
  let labels: [String]
  let pocket: Pocket?
  var transferring: Bool { mode == .donatingHP || mode == .receivingHP }
  var recovery: Bool { mode == .targetingHP || transferring }
  var list: Bool {
    recovery || ((mode == .browse || mode == .arriving) && pocket == nil && actions.isEmpty)
  }
  var modal: Bool { !recovery && mode != .arriving && (mode != .browse || !actions.isEmpty) }
  var interactiveRoster: Bool {
    list && !transferring && !preview && !swapping && !departing && mode != .arriving
  }
  var rosterPrompt: String {
    guard transferring else { return prompt }
    return "\(members[selected].name)  →  \(members[cursor].name)"
  }
  var mixed: Bool { members.contains(where: \.partner) }
  var partnerOffset: UInt32 = 0
  var preview: Bool { mixed && selected == -1 }
  var partnerName: String { members.first(where: \.partner)?.towerTrainer ?? "STEVEN" }
  func cardSlot(_ index: Int) -> Int {
    mixed && members.count == 6 ? [0, 1, 2, 4, 3, 5][index] : index
  }
  func locked(_ index: Int) -> Bool {
    members.indices.contains(selected) && members[selected].partner &&
      actions.indices.contains(index) && (actions[index] == 10 || actions[index] == 11)
  }
}

final class PartyMenu {
  private enum Request {
    case select(Int)
    case scroll(Int)
    case pocket(Int)
    case advance, back
  }
  private(set) var page: PartyPage?
  private var actions = [UInt8](repeating: 0, count: 8)
  private var nickname = [CChar](repeating: 0, count: 32)
  private var labels = [CChar](repeating: 0, count: 8 * 72)
  private var prompt = [CChar](repeating: 0, count: 256)
  private var item = [CChar](repeating: 0, count: 48)
  private var held = [CChar](repeating: 0, count: 48)
  private var stock = [Int32](repeating: 0, count: 8)
  private var target: Request?
  private var ready = false, release = false
  var controllerReady: Bool { ready && !suspended }
  private var suspended = false
  private var remaining = 0

  private func titles(_ count: Int32) -> [String] {
    labels.withUnsafeBufferPointer { bytes in
      (0..<Int(count)).map { String(cString: bytes.baseAddress! + 72 * $0) }
    }
  }

  private func roster(_ state: PartyMenuState) -> [PartyMember]? {
    // The sprite bindings and names change on separate frames of a swap.
    if state.swapping, let members = page?.members, members.count == state.count { return members }
    var members = [PartyMember]()
    let partners = partnerRows(&nickname)
    let trainer = nickname[0] == 0 ? nil : String(cString: nickname)
    for i in 0..<state.count {
      var entry = PartyEntry()
      guard partyEntryRead(i, &entry, &nickname) else { return nil }
      let id = entry.held ? heldName(i, &held) : 0
      members.append(
        PartyMember(
          name: String(cString: nickname), level: entry.level, icon: entry.icon, hp: entry.hp,
          maxHP: entry.maxHP, status: entry.status, held: entry.held,
          item: id == 0 ? nil : String(cString: held), itemID: id,
          partner: partners & (1 << i) != 0,
          towerTrainer: partners & (1 << i) != 0 ? trainer : nil))
    }
    return members
  }

  private func sampleGift(_ mode: PartyPage.Mode, _ bag: BagMenuState) {
    ready = false
    if mode == .changing {
      suspended = true
      if bag.departing { page?.departing = true }
      // Pocket flips destroy the old list. Only a tab request may outlive it.
      if case .pocket = target, bag.changing { return }
      cancel()
      return
    }
    let pocket = PartyPage.Pocket(
      index: Int(bag.pocket), first: Int(bag.first), count: Int(bag.count),
      names: titles(bag.visible), stock: Array(stock.prefix(Int(bag.visible))))
    if page?.mode != mode {
      cancel()
    } else if page?.pocket?.index != pocket.index {
      switch target {
      case .pocket: break
      default: cancel()
      }
    }
    ready = bag.ready
    page = PartyPage(
      members: [], selected: 0, cursor: Int(bag.cursor), actions: [], switching: false,
      swapping: false, departing: false, mode: mode, prompt: String(cString: prompt), item: "",
      labels: [], pocket: pocket)
  }

  func sample() {
    suspended = false
    var bag = BagMenuState()
    if let mode = PartyPage.Mode(rawValue: giftRead(&bag, &labels, &stock, &prompt)) {
      sampleGift(mode, bag)
      return
    }
    var state = PartyMenuState()
    guard let mode = PartyPage.Mode(rawValue: panelRead(&state, &actions, &prompt, &labels, &item))
    else {
      reset()
      return
    }
    if mode == .changing || state.departing {
      suspended = true
      if state.departing { page?.departing = true }
      ready = false
      cancel()
      return
    }
    // During loading the game reorders the party and transiently manipulates
    // its records to build the icons. Keep the controller's ordered snapshot
    // until the finished roster can replace it.
    if mode == .arriving, page?.mode == .arriving {
      suspended = true
      return
    }
    guard let members = roster(state) else {
      reset()
      return
    }
    let options = Array(actions.prefix(Int(state.actionCount)))
    let context = String(cString: item)
    let text = state.swapping ? page?.prompt ?? "" : String(cString: prompt)
    if page?.pocket != nil || mode != page?.mode || options != page?.actions
      || state.switching != page?.switching || state.swapping || context != page?.item
      || (mode != .printing && text != page?.prompt)
    {
      cancel()
    }
    suspended = mode == .arriving || mode == .donatingHP || mode == .receivingHP
    ready = state.ready
    page = PartyPage(
      members: members, selected: Int(state.selected), cursor: Int(state.cursor), actions: options,
      switching: state.switching, swapping: state.swapping, departing: state.departing,
      mode: mode, prompt: text, item: context, labels: titles(state.actionCount), pocket: nil,
      partnerOffset: state.selected == -1 ? towerSlide() : 0)
  }

  func reset() {
    page = nil
    suspended = false
    ready = false
    cancel()
  }

  private func cancel() {
    target = nil
    release = false
  }

  private func request(_ intent: Request) {
    guard !suspended else { return }
    target = intent
    remaining = 96
  }

  func select(_ slot: Int) {
    guard let page, !page.preview, !page.swapping, !page.departing else { return }
    if slot == -1 {
      request(.back)
      return
    }
    switch page.mode {
    case .printing, .waiting, .letter:
      if slot == 0 { request(.advance) }
      return
    case .question:
      guard (0...1).contains(slot) else { return }
    case .browse, .choosingMove, .targetingHP:
      if let pocket = page.pocket {
        guard pocket.names.indices.contains(slot - pocket.first) else { return }
      } else if page.list {
        guard page.members.indices.contains(slot) else { return }
      } else {
        guard page.actions.indices.contains(slot), !page.locked(slot) else { return }
      }
    case .changing, .arriving, .donatingHP, .receivingHP: return
    }
    request(.select(slot))
  }

  func pocket(_ index: Int) {
    guard page?.pocket != nil, page?.mode == .browse, (0..<5).contains(index) else { return }
    request(.pocket(index))
  }

  func scroll(_ delta: Int) {
    guard let page, let pocket = page.pocket, page.mode == .browse else { return }
    request(.scroll(min(pocket.count - 1, max(0, page.cursor + delta))))
  }

  func input(_ pad: Pad) -> Pad {
    guard let page, let target else { return pad }
    guard pad.keys == 0, pad.taps == 0, pad.digital == 0, remaining > 0 else {
      cancel()
      return pad
    }
    remaining -= 1
    if release || !ready {
      release = false
      return pad
    }
    var next = pad
    release = true
    switch target {
    case .back:
      next.taps = 2
      // After a refusal the picker can reappear before it accepts A/B.
      // Retry only while still targeting. A mode change retires the touch.
      if page.mode != .targetingHP { cancel() }
    case .advance:
      next.taps = 1
      // Speed up just this printer. Entering a wait or a question cancels
      // the request, so a touch cannot dismiss the page or choose YES.
      if page.mode != .printing { cancel() }
    case .pocket(let index):
      guard let pocket = page.pocket else {
        cancel()
        return pad
      }
      let distance = (index + 5 - pocket.index) % 5
      if distance == 0 { cancel() } else { next.taps = distance <= 2 ? 16 : 32 }
    case .select(let row), .scroll(let row):
      if row == page.cursor {
        if case .select = target, !page.locked(row) { next.taps = 1 }
        // An Egg accepts focus but A leaves the picker unchanged.
        if page.mode != .targetingHP || page.members[row].egg { cancel() }
      } else {
        next.taps = row < page.cursor ? 64 : 128
      }
    }
    return next
  }
}
