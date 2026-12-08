import AppKit
import QuartzCore

struct IslandFrameTransition {
    let start: CGRect
    let target: CGRect
    let duration: TimeInterval
    private let expanded: Bool
    private let startValues: SIMD4<Double>
    private let travel: SIMD4<Double>
    private let initialRate: SIMD4<Double>
    private let settleStart: SIMD4<Double>
    private let settleRate: SIMD4<Double>
    private let brakeTime: TimeInterval

    init(start: CGRect, target: CGRect, expanded: Bool, duration: TimeInterval = 1,
         initialRate: SIMD4<Double> = .zero, previousTarget: CGRect? = nil) {
        self.start = start
        self.target = target
        self.expanded = expanded
        self.duration = duration
        let startValues = Self.values(for: start)
        let travel = Self.values(for: target) - startValues
        self.startValues = startValues
        self.travel = travel
        self.initialRate = initialRate

        // Preserve momentum briefly when direction changes. Bound the coast so even
        // a fast reversal cannot move appreciably past the frame the user clicked.
        if (0..<4).contains(where: { initialRate[$0] != 0 && initialRate[$0] * travel[$0] <= 0 }) {
            let previousTravel = previousTarget.map { Self.values(for: $0) - startValues }
            var time = duration * 0.25
            time = min(time, 0.026)
            for axis in 0..<4 where initialRate[axis] != 0 {
                let rate = initialRate[axis]
                time = min(time, 18 / abs(rate))
                if rate * travel[axis] > 0 { time = min(time, abs(travel[axis] / rate)) }
                if let previousTravel, rate * previousTravel[axis] > 0 {
                    time = min(time, 2 * abs(previousTravel[axis] / rate))
                }
            }
            brakeTime = time
            settleStart = startValues + initialRate * (time / 2)
            settleRate = .zero
        } else {
            brakeTime = 0
            settleStart = startValues
            // The ease curves remain monotonic up to these initial slopes.
            let maximumSlope = expanded ? 4.0 : 3.0
            var rates = SIMD4<Double>.zero
            for axis in 0..<4 where travel[axis] != 0 {
                let maximumRate = maximumSlope * abs(travel[axis]) / duration
                rates[axis] = min(maximumRate, max(-maximumRate, initialRate[axis]))
            }
            settleRate = rates
        }
    }

    func frame(at progress: CGFloat) -> CGRect {
        guard progress > 0 else { return start }
        guard progress < 1 else { return target }
        let elapsed = Double(progress) * duration
        if elapsed < brakeTime {
            return Self.frame(from: startValues + initialRate * (elapsed * (1 - elapsed / (2 * brakeTime))))
        }
        let settleTime = duration - brakeTime
        let t = (elapsed - brakeTime) / settleTime
        let remaining = 1 - t
        let amount = expanded ? 1 - remaining * remaining * remaining * (1 + 3 * t) : t * t * (3 - 2 * t)
        let carry = t * remaining * remaining * (expanded ? remaining : 1)
        let settledTravel = startValues + travel - settleStart
        return Self.frame(from: settleStart + settledTravel * amount + settleRate * (carry * settleTime))
    }

    // Rate of width, height, horizontal center and top in points per second.
    func rate(at progress: CGFloat) -> SIMD4<Double> {
        guard progress >= 0, progress < 1 else { return .zero }
        let elapsed = Double(progress) * duration
        if elapsed < brakeTime { return initialRate * (1 - elapsed / brakeTime) }
        let settleTime = duration - brakeTime
        let t = (elapsed - brakeTime) / settleTime
        let remaining = 1 - t
        let settledTravel = startValues + travel - settleStart
        let slope = expanded ? 12 * t * remaining * remaining : 6 * t * remaining
        let carrySlope = expanded ? remaining * remaining * (1 - 4 * t) : remaining * (1 - 3 * t)
        return settledTravel * (slope / settleTime) + settleRate * carrySlope
    }

    private static func values(for frame: CGRect) -> SIMD4<Double> {
        SIMD4(Double(frame.width), Double(frame.height), Double(frame.midX), Double(frame.maxY))
    }

    private static func frame(from values: SIMD4<Double>) -> CGRect {
        let (width, height, centerX, top) = (values.x, values.y, values.z, values.w)
        return CGRect(x: centerX - width / 2, y: top - height, width: width, height: height)
    }
}

@MainActor
final class IslandFrameAnimator: NSObject {
    private weak var panel: NSWindow?
    private var transition: IslandFrameTransition?
    private var startedAt: CFTimeInterval = 0
    private var visibleProgress: CGFloat = 0
    private var invalidateClock: (() -> Void)?

    func setFrame(_ target: CGRect, of panel: NSWindow, duration: TimeInterval, expanded: Bool) {
        if self.panel !== panel { stop() }
        let current = panel.frame
        guard duration.isFinite, duration > 0, current != target, panel.isVisible, panel.screen != nil else {
            stop()
            if current != target { panel.setFrame(target, display: true) }
            return
        }
        if transition?.target == target { return }

        var transitionDuration = duration
        let previous = transition
        if let previous {
            // A reversal close to its destination should cover only the distance left.
            let fullTravel = hypot(target.width - previous.target.width, target.height - previous.target.height)
            let remaining = hypot(target.width - current.width, target.height - current.height)
            if fullTravel > 0, remaining > 0 {
                transitionDuration *= max(0.45, sqrt(min(1, remaining / fullTravel)))
            }
        }
        self.panel = panel
        transition = IslandFrameTransition(start: current, target: target, expanded: expanded,
                                           duration: transitionDuration,
                                           initialRate: previous?.rate(at: visibleProgress) ?? .zero,
                                           previousTarget: previous?.target)
        visibleProgress = 0
        startedAt = CACurrentMediaTime()
        guard invalidateClock == nil else { return }
        if #available(macOS 14, *) {
            let link = panel.displayLink(target: self, selector: #selector(displayTick(_:)))
            link.add(to: .main, forMode: .common)
            invalidateClock = { link.invalidate() }
        } else {
            let timer = Timer(timeInterval: 1 / 60, target: self, selector: #selector(timerTick(_:)), userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            invalidateClock = { timer.invalidate() }
        }
    }

    @available(macOS 14, *)
    @objc private func displayTick(_ link: CADisplayLink) {
        advance(at: link.targetTimestamp)
    }

    @objc private func timerTick(_ timer: Timer) {
        advance(at: CACurrentMediaTime())
    }

    private func advance(at time: CFTimeInterval) {
        guard let transition, let panel else { stop(); return }
        let progress = CGFloat((time - startedAt) / transition.duration)
        let frame = transition.frame(at: progress)
        if progress >= 1 {
            stop()
            if panel.frame != frame { panel.setFrame(frame, display: true) }
        } else {
            let current = panel.frame
            let halfPixel = 0.5 / max(1, panel.backingScaleFactor)
            let displacement = max(abs(frame.minX - current.minX), abs(frame.minY - current.minY),
                                   abs(frame.maxX - current.maxX), abs(frame.maxY - current.maxY))
            if displacement >= halfPixel {
                visibleProgress = progress
                panel.setFrame(frame, display: true)
            }
        }
    }

    func stop() {
        invalidateClock?()
        invalidateClock = nil
        transition = nil
        panel = nil
    }
}
