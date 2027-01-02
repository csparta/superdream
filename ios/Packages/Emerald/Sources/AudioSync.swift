import Synchronization

/// Schedule one cartridge frame per session tick, at the core's own rate.
/// The display can interpolate between ticks. Each tick emits all its audio.
/// Keep this object on the display thread. Capture only `preroll` in the
/// render block. Reset while stopped, before starting the engine.
final class AudioSync {
  static let sampleRate = 48_000
  static let queueLimit = 4_096  // Game.c admission limit, not the ring size
  static let maxTicks = 4

  let preroll = Preroll()
  private var last: Double?
  private var sessionStep = false
  private var credit = 0.5
  /// Position between the previous and current cartridge samples for presentation only.
  var fraction: Double { credit }

  /// Pass true only after Session.init's gameStep(0). Resume starts empty.
  func reset(sessionStep: Bool = false) {
    preroll.close()
    self.sessionStep = sessionStep
    last = nil
    credit = 0.5
  }

  /// Start immediately, then round elapsed cartridge time to the nearest frame.
  /// Flooring elapsed time skips the second refresh at 59.73 Hz on 60 Hz.
  func ticks(at timestamp: Double, rate: Double, speed: Double = 1) -> Int {
    guard timestamp.isFinite, timestamp >= 0, rate.isFinite, rate > 0,
      speed.isFinite, speed >= 1, speed <= 5 else { return 0 }
    guard let previous = last else {
      last = timestamp
      preroll.start(at: timestamp, sessionStep: sessionStep)
      return 1
    }
    guard timestamp > previous else { return 0 }
    last = timestamp
    // A 100 ms hitch would publish six batches into a five-batch queue.
    // Leave a tick of headroom for the next refresh. Retain fractional
    // phase, never a backlog of stale inputs to run again on that refresh.
    let elapsed = (timestamp - previous) * rate * speed
    // Accelerated ticks produce proportionally fewer PCM frames, keeping
    // the real-time audio queue bounded at the hardware sample rate.
    let limit = speed == 1 ? Self.maxTicks : 12
    if elapsed >= Double(limit) { return limit }
    credit += elapsed
    let due = Int(credit)
    credit -= Double(due)
    return min(due, limit)
  }

  /// The display and engine can start in either order. Publish just one
  /// deadline in monotonic seconds. No PCM or queue index crosses this path.
  final class Preroll: Sendable {
    private let deadline = Atomic<UInt64>(Double.infinity.bitPattern)

    fileprivate func close() {
      deadline.store(Double.infinity.bitPattern, ordering: .relaxed)
    }

    fileprivate func start(at timestamp: Double, sessionStep: Bool) {
      // A missed 60 Hz refresh (1600) plus a 1024-frame pull, less the
      // clock's half-tick lead (400), rounded up to a 128-frame boundary.
      let lead = 2304 - (sessionStep ? sampleRate / 60 : 0)
      let time = timestamp + Double(lead) / Double(sampleRate)
      deadline.store(time.bitPattern, ordering: .relaxed)
    }

    /// Use the same monotonic time base as the display link. Zero this prefix
    /// in both channels, then call gameAudio only for the nonempty suffix.
    /// The C consumer continues to own all priming and short-read decisions.
    func silence(requested: Int, at timestamp: Double) -> Int {
      guard requested > 0 else { return 0 }
      let start = Double(bitPattern: deadline.load(ordering: .relaxed))
      guard timestamp.isFinite, start.isFinite else { return requested }
      if timestamp >= start { return 0 }
      let frames = (start - timestamp) * Double(sampleRate)
      return frames >= Double(requested) ? requested : Int(frames.rounded())
    }
  }
}
