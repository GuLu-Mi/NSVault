import Foundation

/// Displacement and release speed are measured in cartridges, independent of window size.
struct ShelfStroke {
  let start: Double
  private(set) var travel = 0.0
  private(set) var velocity = 0.0
  private var lastTime: Double

  init(start: Double, time: Double) {
    self.start = start
    lastTime = time
  }

  var position: Double { start + travel }

  mutating func move(to value: Double, time: Double) {
    let dt = max(1 / 240, time - lastTime)
    let speed = min(24, max(-24, (value - travel) / dt))
    if speed * velocity < 0 { velocity = 0 }
    velocity += (speed - velocity) * (1 - exp(-dt / 0.036))
    travel = value
    lastTime = time
  }

  func releaseSpeed(at time: Double) -> Double {
    velocity * exp(-max(0, time - lastTime - 0.018) / 0.036)
  }
}
