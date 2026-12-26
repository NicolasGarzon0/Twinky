import AppKit
import ServiceManagement // only for Open at Login

// Twinky: a Dachshund that lives on top of the Dock.
// Everything is event-driven. Nothing repeats while it is idle: it animates only during a jump,
// a fall or a throw, and for about a second when petted, doing a trick or reacting to the Mac.
//
// Positions are measured from the Dock, whichever side of the screen it is on: x runs along it, from its
// left (or top) end, and y is the distance from that edge of the screen. "Up" is away from the Dock.

let size = NSSize(width: 72, height: 48)
let jumpHeight: CGFloat = 60
let gravity: CGFloat = 3000 // points per second, per second
let throwSpeed: CGFloat = 500 // letting go slower than this is a drop, not a throw
let topSpeed: CGFloat = 2500
let sleepDelay: TimeInterval = 180 // seconds untouched before it curls up
let positionKey = "position" // 0 = left or top end of the Dock, 1 = right or bottom end
let welcomedKey = "welcomed" // whether the welcome window has been shown

enum Side: String { case bottom, left, right }
enum Pose { case sit, tired, perk, stretch, jump, held, land, back, backKick, sleep }
enum Eye { case open, half, shut }

final class DogView: NSView {
    private(set) var pose = Pose.sit { didSet { if pose != oldValue { needsDisplay = true } } }
    private var squash: CGFloat = 1 { didSet { if squash != oldValue { needsDisplay = true } } } // height of the pose
    var facingLeft = false { didSet { if facingLeft != oldValue { needsDisplay = true } } }
    private var wagsLeft = 0 { didSet { needsDisplay = true } }

    // MARK: Drawing. The dog faces right, with its feet at y = 0, and is mirrored to face left.

    private let coat = NSColor(srgbRed: 0.60, green: 0.31, blue: 0.14, alpha: 1)
    private let shade = NSColor(srgbRed: 0.42, green: 0.20, blue: 0.09, alpha: 1) // ear and far legs
    private let tan = NSColor(srgbRed: 0.87, green: 0.62, blue: 0.36, alpha: 1)
    private let ink = NSColor(srgbRed: 0.10, green: 0.07, blue: 0.06, alpha: 1)

    /// A thick, round-ended curve through one bend. Most of the dog is made of these.
    private func limb(_ from: NSPoint, _ bend: NSPoint, _ to: NSPoint, _ width: CGFloat, _ color: NSColor) {
        let path = NSBezierPath()
        path.move(to: from)
        path.curve(to: to, controlPoint1: bend, controlPoint2: bend)
        path.lineWidth = width
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }

    private func leg(_ from: NSPoint, _ to: NSPoint, _ color: NSColor) {
        limb(from, from, to, 6, color)
        oval(to.x + 1, to.y, 7, 5, tan) // paw
    }

    private func oval(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: x - width / 2, y: y - height / 2, width: width, height: height)).fill()
    }

    /// The head, centred on `at`. `ear` is where the tip of the ear points, from the head.
    private func head(at: NSPoint, tilt: CGFloat = 0, ear: NSPoint, eye: Eye = .open, upsideDown: Bool = false) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let turn = NSAffineTransform()
        turn.translateX(by: at.x, yBy: at.y)
        turn.rotate(byDegrees: tilt)
        if upsideDown { turn.scaleX(by: 1, yBy: -1) }
        turn.concat()
        limb(NSPoint(x: 3, y: -2), NSPoint(x: 8, y: -3), NSPoint(x: 12, y: -3), 6, tan) // muzzle
        limb(NSPoint(x: 1, y: 1), NSPoint(x: 7, y: 0), NSPoint(x: 12, y: -1), 5, coat)
        oval(0, 0, 15, 14, coat)
        oval(14.5, -0.5, 4, 3.5, ink) // nose
        switch eye {
        case .open:
            oval(4, 2, 3, 3.4, ink)
            oval(4.6, 2.8, 1, 1, .white)
        case .half:
            oval(4, 1.6, 3, 3, ink)
            limb(NSPoint(x: 2, y: 3), NSPoint(x: 4, y: 3.2), NSPoint(x: 6, y: 2.4), 2, shade) // heavy eyelid
        case .shut:
            limb(NSPoint(x: 2.5, y: 1.5), NSPoint(x: 4.2, y: 0), NSPoint(x: 6, y: 1.5), 1.1, ink)
        }
        limb(NSPoint(x: -3, y: 3), NSPoint(x: (ear.x - 5) / 2, y: ear.y / 2), ear, 6.5, shade)
    }

    override func draw(_ dirtyRect: NSRect) {
        if side != .bottom, self === dog { // stands on a side Dock, feet towards the edge of the screen
            let turn = NSAffineTransform()
            turn.transformStruct = side == .left
                ? NSAffineTransformStruct(m11: 0, m12: -1, m21: 1, m22: 0, tX: 0, tY: size.width)
                : NSAffineTransformStruct(m11: 0, m12: -1, m21: -1, m22: 0, tX: size.height, tY: size.width)
            turn.concat()
        }
        if facingLeft {
            let mirror = NSAffineTransform()
            mirror.translateX(by: size.width, yBy: 0)
            mirror.scaleX(by: -1, yBy: 1)
            mirror.concat()
        }
        if squash != 1 { // flatter and a little longer, with its feet still on the ground
            let flatten = NSAffineTransform()
            flatten.translateX(by: size.width / 2, yBy: 0)
            flatten.scaleX(by: 1 + (1 - squash) * 0.15, yBy: squash)
            flatten.translateX(by: -size.width / 2, yBy: 0)
            flatten.concat()
        }
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
        /// The tail's tip: still, or at one of the two ends of a wag.
        func wagging(_ still: NSPoint, _ one: NSPoint, _ other: NSPoint) -> NSPoint {
            wagsLeft == 0 ? still : wagsLeft % 2 == 0 ? one : other
        }
        let red = NSColor.systemRed // collar
        switch pose {
        case .sit:
            limb(p(13, 9), p(5, 9), wagging(p(3, 14), p(3, 27), p(13, 30)), 4, coat)
            leg(p(44, 16), p(48, 3), shade)
            limb(p(17, 10.5), p(31, 13), p(44, 20), 16, coat)
            leg(p(43, 16), p(43, 3), coat)
            oval(17, 9.5, 19, 18, coat)
            oval(25, 3, 12, 5, tan)
            limb(p(45, 22), p(47, 26), p(49, 33), 11, coat)
            limb(p(42.5, 28.5), p(47, 26.5), p(52.5, 26.5), 2.5, red)
            head(at: p(51, 37), ear: p(-6, -9))
        case .tired: // lying down, chin on its paws
            limb(p(13, 8), p(6, 5), wagging(p(3, 3), p(3, 16), p(9, 20)), 4, coat)
            limb(p(17, 9.5), p(31, 11), p(43, 10), 15, coat)
            oval(17, 9, 19, 17, coat)
            oval(25, 3, 12, 5, tan)
            leg(p(42, 6), p(58, 3), coat)
            limb(p(42.5, 17), p(46, 13), p(46, 7), 2.5, red)
            head(at: p(52, 12), tilt: -6, ear: p(-7, -7), eye: .half)
        case .perk: // sitting tall, ear and tail up
            limb(p(13, 9), p(4, 12), p(5, 27), 4, coat)
            leg(p(45, 16), p(49, 3), shade)
            limb(p(17, 10.5), p(31, 14), p(44, 22), 16, coat)
            leg(p(44, 16), p(44, 3), coat)
            oval(17, 9.5, 19, 18, coat)
            oval(25, 3, 12, 5, tan)
            limb(p(45, 23), p(47, 29), p(49, 36), 11, coat)
            limb(p(42.5, 30.5), p(47, 29), p(53, 29), 2.5, red)
            head(at: p(51, 38.5), tilt: 10, ear: p(-12, 2))
        case .stretch: // front down, rear up
            limb(p(14, 27), p(6, 31), wagging(p(5, 40), p(3, 36), p(13, 42)), 4, coat)
            leg(p(20, 24), p(21, 3), shade)
            leg(p(47, 9), p(63, 3), shade)
            limb(p(17, 25), p(31, 23), p(44, 11), 15, coat)
            leg(p(15, 23), p(14, 3), coat)
            leg(p(44, 8), p(58, 3), coat)
            limb(p(45, 12), p(48, 15), p(51, 18), 11, coat)
            limb(p(43.5, 18), p(48, 16), p(53, 13), 2.5, red)
            head(at: p(53, 21), tilt: 12, ear: p(-9, -5), eye: .shut)
        case .back, .backKick: // belly up, paws in the air
            let kick: CGFloat = pose == .back ? 0 : 9
            limb(p(12, 8), p(6, 5), p(3, 4 + kick), 4, coat)
            leg(p(23, 13), p(27 - kick, 27), shade)
            leg(p(44, 13), p(48 - kick, 26), shade)
            limb(p(17, 9), p(31, 8), p(46, 9), 15, coat)
            limb(p(20, 13.5), p(31, 13), p(43, 13.5), 5, tan) // belly
            leg(p(18, 13), p(14 + kick, 27), coat)
            leg(p(40, 13), p(36 + kick, 27), coat)
            limb(p(47, 16), p(49.5, 10), p(48, 3), 2.5, red)
            head(at: p(54, 9), tilt: 8, ear: p(-9, 4), upsideDown: true)
        case .jump:
            limb(p(15, 21), p(8, 24), p(3, 32), 4, coat)
            leg(p(48, 20), p(58, 13), shade)
            leg(p(19, 17), p(9, 7), shade)
            limb(p(18, 20), p(32, 21), p(46, 25), 15, coat)
            leg(p(46, 20), p(53, 9), coat)
            leg(p(18, 17), p(5, 11), coat)
            limb(p(46, 26), p(49, 29), p(51, 33), 11, coat)
            limb(p(44.5, 31), p(48, 28.5), p(54, 27.5), 2.5, red)
            head(at: p(54, 36), tilt: 8, ear: p(-12, 5))
        case .held:
            limb(p(13, 25), p(6, 24), p(4, 12), 4, coat)
            leg(p(21, 24), p(21, 7), shade)
            leg(p(47, 24), p(47, 7), shade)
            limb(p(17, 27), p(31, 37), p(45, 28), 15, coat)
            leg(p(15, 24), p(14, 5), coat)
            leg(p(42, 24), p(41, 5), coat)
            limb(p(46, 29), p(49, 30), p(52, 30), 11, coat)
            limb(p(48, 35), p(50, 30), p(49, 24.5), 2.5, red)
            head(at: p(55, 29), tilt: -14, ear: p(-3, -13))
        case .land:
            limb(p(12, 11), p(6, 14), p(3, 21), 4, coat)
            leg(p(48, 8), p(58, 3), shade)
            leg(p(18, 8), p(5, 3), shade)
            limb(p(17, 10), p(31, 8), p(45, 11), 15, coat)
            leg(p(44, 8), p(51, 3), coat)
            leg(p(20, 8), p(13, 3), coat)
            limb(p(45, 12), p(48, 14), p(51, 17), 11, coat)
            limb(p(44.5, 18), p(48, 15), p(53, 12.5), 2.5, red)
            head(at: p(54, 20), tilt: -6, ear: p(-10, 9))
        case .sleep:
            oval(34, 12, 46, 24, coat)
            limb(p(20, 8), p(31, 19), p(45, 10), 1.2, shade) // the curl of the back leg
            limb(p(14, 8), p(20, 1.5), p(36, 3), 4, shade) // tail wrapped around
            limb(p(43, 15), p(45, 12), p(45, 8), 2.5, red)
            head(at: p(50, 9), tilt: -4, ear: p(-7, -5), eye: .shut)
        }
    }

    // MARK: Poses

    private var asleep = false
    private var act = 0 // counts changes of pose, so that a newer one cancels the rest of an older sequence
    private var acting = false

    /// Takes a pose and keeps it.
    private func strike(_ newPose: Pose) {
        act += 1
        acting = false
        squash = 1
        pose = newPose
    }

    /// Back to doing nothing: asleep, or sitting, or lying down in Low Power Mode.
    func settle() {
        strike(asleep ? .sleep : ProcessInfo.processInfo.isLowPowerModeEnabled ? .tired : .sit)
    }

    /// Goes through a few poses, each held for a moment, then settles.
    private func play(_ frames: [(pose: Pose, squash: CGFloat, seconds: TimeInterval)]) {
        guard let frame = frames.first else { return settle() }
        strike(frame.pose)
        squash = frame.squash
        acting = true
        let current = act
        DispatchQueue.main.asyncAfter(deadline: .now() + frame.seconds) { MainActor.assumeIsolated {
            if self.act == current { self.play(Array(frames.dropFirst())) }
        } }
    }

    private func rollOver() {
        rest()
        play([(.land, 0.8, 0.09), (.back, 0.75, 0.07), (.back, 1, 0.14), (.backKick, 1, 0.14), (.back, 1, 0.14),
              (.backKick, 1, 0.14), (.back, 0.75, 0.07), (.land, 0.8, 0.09)])
    }

    // MARK: Reacting to the Mac

    /// An app opened: looks up for a second. If it was asleep, it goes back to sleep.
    func perkUp() {
        guard !airborne, !acting, wagsLeft == 0 else { return }
        play([(.perk, 1, 1)])
    }

    /// The Mac woke up, and so does the dog.
    func wakeUp() {
        guard !airborne, !acting else { return }
        rest()
        play([(.stretch, 1, 1)])
    }

    /// Low Power Mode was turned on or off.
    func powerChanged() {
        if !airborne, !acting { settle() }
    }

    // MARK: Petting

    private var strokeStart: CGFloat = 0
    private var lastX: CGFloat = 0
    private var lastMove: TimeInterval = 0
    private var strokes = 0

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways], owner: self))
    }

    /// Two quick changes of direction over the dog count as petting. Passing by does not.
    override func mouseMoved(with event: NSEvent) {
        let x = side == .bottom ? event.locationInWindow.x : event.locationInWindow.y // along the dog
        if event.timestamp - lastMove > 0.5 { strokes = 0; strokeStart = x; lastX = x }
        lastMove = event.timestamp
        let turnedBack = (x - lastX) * (lastX - strokeStart) < 0
        if turnedBack {
            if abs(lastX - strokeStart) >= 8 { strokes += 1 }
            strokeStart = lastX
        }
        lastX = x
        if strokes >= 2 { strokes = 0; pet() }
    }

    private func pet() {
        guard !airborne, !acting else { return }
        let wasAsleep = asleep
        rest()
        if wasAsleep { play([(.stretch, 1, 0.5)]) }
        let alreadyWagging = wagsLeft > 0
        wagsLeft = 8
        if !alreadyWagging { wag() }
    }

    /// One flick of the tail, which leads to the next until none are left: about a second in all.
    private func wag() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { MainActor.assumeIsolated {
            self.wagsLeft -= 1
            if self.wagsLeft > 0 { self.wag() }
        } }
    }

    // MARK: Clicking, dragging and throwing

    private var grabOffset = NSPoint.zero
    private var pressPoint = NSPoint.zero
    private var dragged = false
    private var turnPoint: CGFloat = 0 // where the drag last turned the dog, or carried it on
    private var trail: [(time: TimeInterval, point: NSPoint)] = [] // the last moments of a drag
    private var pressTime: TimeInterval = 0
    private var clickTime = -TimeInterval.infinity // when the last click that could start a double click was pressed
    private var isSecondClick = false
    private var rollWhenLanded = false
    // Made the first time it is needed.
    private lazy var catcher = makePanel(CatcherView())

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        sleepTimer?.invalidate()
        if airborne { stopFlying(); strike(.held) } // caught in mid-air
        else if asleep { asleep = false; strike(.stretch) } // a quick stretch, until the button is released
        else { settle() }
        dragged = false
        rollWhenLanded = false
        trail = []
        pressTime = event.timestamp
        isSecondClick = pressTime - clickTime < NSEvent.doubleClickInterval
        clickTime = -.infinity
        refresh() // the Dock may have grown or shrunk since the last look
        let mouse = fromDock(NSEvent.mouseLocation)
        pressPoint = mouse
        turnPoint = mouse.x
        grabOffset = NSPoint(x: mouse.x - spot.x, y: mouse.y - spot.y)
    }

    override func mouseDragged(with event: NSEvent) {
        let mouse = fromDock(NSEvent.mouseLocation)
        // A few points of wobble still count as a click.
        if hypot(mouse.x - pressPoint.x, mouse.y - pressPoint.y) > 3 { dragged = true }
        guard dragged else { return }
        airborne = true
        if abs(mouse.x - turnPoint) > 3 { // looks where it is going, however slowly
            facingLeft = mouse.x < turnPoint
            turnPoint = mouse.x
        }
        trail.append((event.timestamp, mouse))
        trail.removeAll { event.timestamp - $0.time > 0.1 }
        setPosition(fromX: mouse.x - grabOffset.x)
        // It follows the mouse up and down too, but never below the Dock or off the screen.
        let y = min(max(mouse.y - grabOffset.y, ground), highestY)
        if y > ground { strike(.held) } else { settle() }
        moveDog(to: NSPoint(x: dockSpot().x, y: y))
    }

    override func mouseUp(with event: NSEvent) {
        if dragged { return launch(releaseVelocity(at: event.timestamp)) }
        if isSecondClick {
            if airborne { rollWhenLanded = true; launch(.zero) } else { rollOver() }
        } else if airborne {
            launch(.zero)
        } else {
            jump()
            clickTime = pressTime
            catchSecondClick(for: NSEvent.doubleClickInterval - (event.timestamp - pressTime))
        }
    }

    /// The first click of a double click makes the dog jump, away from the mouse. This keeps an invisible
    /// panel in its place for a moment, so that the second click doesn't land on whatever is behind.
    private func catchSecondClick(for seconds: TimeInterval) {
        guard seconds > 0 else { return }
        let click = clickTime
        catcher.setFrame(onScreen(dockSpot()), display: true)
        catcher.order(.below, relativeTo: window!.windowNumber)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated {
            if self.clickTime == click || self.clickTime == -.infinity { self.catcher.orderOut(nil) }
        } }
    }

    /// The second click landed where the dog was before it jumped.
    func caughtSecondClick() {
        catcher.orderOut(nil)
        clickTime = -.infinity
        if airborne { rollWhenLanded = true } else { rollOver() }
    }

    /// How fast the mouse was going in the last tenth of a second, or zero if that was too slow for a throw.
    private func releaseVelocity(at time: TimeInterval) -> CGVector {
        trail.removeAll { time - $0.time > 0.1 }
        guard let first = trail.first, let last = trail.last, last.time > first.time else { return .zero }
        let seconds = max(last.time - first.time, 0.01)
        let dx = (last.point.x - first.point.x) / seconds, dy = (last.point.y - first.point.y) / seconds
        let speed = hypot(dx, dy)
        guard speed > throwSpeed else { return .zero }
        let scale = min(1, topSpeed / speed)
        // A flick along the Dock still gets a little lift.
        return CGVector(dx: dx * scale, dy: dy >= 0 ? max(dy * scale, 300) : dy * scale)
    }

    // MARK: Flying

    private var link: CADisplayLink? // runs only while the dog is in the air
    private var velocity = CGVector.zero
    private var lastFrame: TimeInterval = 0

    func jump() {
        guard !airborne else { return }
        launch(CGVector(dx: 0, dy: sqrt(2 * gravity * jumpHeight)))
    }

    /// Lets go of the dog with this velocity. Zero simply drops it.
    private func launch(_ start: CGVector) {
        stopFlying()
        airborne = true
        guard start.dy > 0 || spot.y > ground else { return land(softly: true) }
        velocity = start
        if start.dx != 0 { facingLeft = start.dx < 0 }
        strike(.jump)
        lastFrame = 0
        link = displayLink(target: self, selector: #selector(fly))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func fly(_ link: CADisplayLink) {
        let time = CGFloat(min(lastFrame == 0 ? link.duration : link.timestamp - lastFrame, 1.0 / 30))
        lastFrame = link.timestamp
        var next = spot
        next.x += velocity.dx * time
        next.y += velocity.dy * time - gravity * time * time / 2
        velocity.dy -= gravity * time
        if next.x < track.lowerBound || next.x > track.upperBound { // bounces off the Dock's ends
            next.x = min(max(next.x, track.lowerBound), track.upperBound)
            velocity.dx *= -0.6
            facingLeft = velocity.dx < 0
        }
        if next.y > highestY { next.y = highestY; velocity.dy = min(velocity.dy, 0) }
        setPosition(fromX: next.x)
        if next.y <= ground { return land(softly: false) }
        moveDog(to: next)
    }

    private func stopFlying() {
        link?.invalidate()
        link = nil
    }

    private func land(softly: Bool) {
        stopFlying()
        airborne = false
        UserDefaults.standard.set(Double(position), forKey: positionKey)
        placeOnDock() // also catches up if the Dock changed in mid-air
        rest()
        if rollWhenLanded {
            rollWhenLanded = false
            rollOver()
        } else if !softly {
            play([(.land, 0.7, 0.07), (.land, 0.9, 0.07), (.sit, 0.92, 0.06)])
        }
    }

    // MARK: Sleeping

    private var sleepTimer: Timer?

    /// Settles down, and falls asleep if nothing touches it for a while. The timer fires once.
    func rest() {
        asleep = false
        settle()
        sleepTimer?.invalidate()
        sleepTimer = Timer.scheduledTimer(withTimeInterval: sleepDelay, repeats: false) { _ in
            MainActor.assumeIsolated { self.asleep = true; self.settle() }
        }
        sleepTimer?.tolerance = sleepDelay / 10 // lets macOS combine it with other work
    }

    // MARK: Menu

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Twinky", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        return menu
    }
}

/// Takes the second click of a double click while the dog is in the air.
final class CatcherView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { dog.caughtSecondClick() }
}

/// The picture at the top of the welcome window: the dog outside, by day or, in dark mode, by night.
final class SceneView: NSView {
    private let portrait = DogView(frame: NSRect(origin: .zero, size: size))

    override func draw(_ dirtyRect: NSRect) {
        let night = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor {
            NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
            NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)).fill()
        }
        let low = night ? color(0.36, 0.42, 0.66) : color(0.80, 0.92, 0.98)
        let high = night ? color(0.11, 0.14, 0.32) : color(0.45, 0.72, 0.92)
        NSGradient(starting: low, ending: high)?.draw(in: bounds, angle: 90)
        if night {
            color(0.98, 0.95, 0.82).setFill()
            circle(296, 118, 15) // moon
            for (x, y) in [(70, 112), (108, 138), (150, 122), (212, 140), (262, 84), (334, 84), (40, 78)] {
                circle(CGFloat(x), CGFloat(y), 1.2)
            }
        } else {
            color(1, 0.86, 0.42).setFill()
            circle(296, 118, 17) // sun
            NSColor.white.withAlphaComponent(0.85).setFill()
            for (x, y, radius) in [(62, 100, 9), (76, 105, 13), (91, 100, 9), (238, 132, 6), (248, 135, 9), (258, 132, 6)] {
                circle(CGFloat(x), CGFloat(y), CGFloat(radius)) // clouds
            }
        }
        (night ? color(0.76, 0.80, 0.92) : color(0.97, 0.98, 1)).setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 30).fill() // the same ground as on the app icon
        let place = NSAffineTransform()
        place.translateX(by: (bounds.width - size.width * 2.2) / 2, yBy: 24)
        place.scale(by: 2.2)
        place.concat()
        portrait.draw(portrait.bounds)
    }
}

/// The window that says how to play and sets Open at Login. It shows the first time Twinky opens,
/// and whenever Twinky is opened again while it is already running.
final class Welcome: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow? // exists only while it is open
    private let login = NSSwitch()
    /// macOS runs a downloaded app from a temporary place until it is moved, usually to Applications.
    /// That place doesn't last, so it can't be opened from there at login.
    private let needsMoving = Bundle.main.bundlePath.contains("/AppTranslocation/")

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !UserDefaults.standard.bool(forKey: welcomedKey) { show() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show()
        return false
    }

    private func show() {
        if window == nil {
            window = makeWindow()
            window?.center()
        }
        showLoginState()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        // Until it is moved the switch can't be used, so the window shows again next time.
        if !needsMoving { UserDefaults.standard.set(true, forKey: welcomedKey) }
    }

    private func text(_ string: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular,
                      _ color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: string)
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        label.font = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
        label.textColor = color
        label.alignment = .center
        return label
    }

    /// One line of a card: a symbol on a small brown tile, a name, and something at the far end.
    private func row(_ symbol: String, _ name: String, _ end: NSView) -> NSView {
        let image = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        image.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
        image.contentTintColor = .white
        let tile = NSBox()
        tile.boxType = .custom
        tile.borderWidth = 0
        tile.cornerRadius = 7
        tile.fillColor = NSColor(srgbRed: 0.66, green: 0.36, blue: 0.18, alpha: 1)
        tile.contentViewMargins = .zero
        tile.contentView = image
        tile.widthAnchor.constraint(equalToConstant: 26).isActive = true
        tile.heightAnchor.constraint(equalToConstant: 26).isActive = true
        let row = NSStackView()
        row.setViews([tile, text(name, 13, .semibold)], in: .leading)
        row.setViews([end], in: .trailing)
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        row.widthAnchor.constraint(equalToConstant: 312).isActive = true
        row.heightAnchor.constraint(equalToConstant: 36).isActive = true
        return row
    }

    /// Rows on a rounded background.
    private func card(_ rows: [NSView]) -> NSView {
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.spacing = 0
        stack.edgeInsets = NSEdgeInsets(top: 5, left: 0, bottom: 5, right: 0)
        let box = NSBox()
        box.boxType = .custom
        box.borderWidth = 0
        box.cornerRadius = 12
        box.fillColor = .quaternarySystemFill
        box.contentViewMargins = .zero
        box.contentView = stack
        box.widthAnchor.constraint(equalToConstant: 312).isActive = true
        box.heightAnchor.constraint(equalToConstant: CGFloat(rows.count) * 36 + 10).isActive = true
        return box
    }

    private func makeWindow() -> NSWindow {
        let scene = SceneView()
        scene.widthAnchor.constraint(equalToConstant: 360).isActive = true
        scene.heightAnchor.constraint(equalToConstant: 160).isActive = true

        let controls = card([
            ("cursorarrow.click", "Click", "jump"), ("cursorarrow.click.2", "Double-click", "roll over"),
            ("hand.draw.fill", "Drag", "move or lift it"), ("wind", "Let go mid-swing", "throw it"),
            ("heart.fill", "Rub with the mouse", "pet it"), ("power", "Right-click", "quit"),
        ].map { row($0, $1, text($2, 13, .regular, .secondaryLabelColor)) })

        login.target = self
        login.action = #selector(toggleLogin)
        login.isEnabled = !needsMoving
        login.controlSize = .small
        login.setAccessibilityLabel("Open at Login")
        let hint = text(needsMoving
            ? "To turn this on, quit Twinky, move it to your\nApplications folder, then open it again."
            : "To change this later, open Twinky again.", 11, .regular, .secondaryLabelColor)

        let done = NSButton(title: "Done", target: self, action: #selector(close))
        done.controlSize = .large
        done.keyEquivalent = "\r"
        done.widthAnchor.constraint(equalToConstant: 312).isActive = true

        let title = text("Meet Twinky", 26, .bold)
        let subtitle = text("A little dog for your Dock", 13, .regular, .secondaryLabelColor)
        let loginCard = card([row("sunrise.fill", "Open at Login", login)])
        let stack = NSStackView(views: [scene, title, subtitle, controls, loginCard, hint, done])
        stack.orientation = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(16, after: scene)
        stack.setCustomSpacing(2, after: title)
        stack.setCustomSpacing(16, after: subtitle)
        stack.setCustomSpacing(8, after: loginCard)
        stack.setCustomSpacing(18, after: hint)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 24, right: 0)

        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Twinky"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.delegate = self
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
        return window
    }

    @objc private func close() { window?.close() }
    func windowWillClose(_ notification: Notification) { window = nil }
    // The setting may have been changed in System Settings meanwhile.
    func windowDidBecomeKey(_ notification: Notification) { showLoginState() }

    private func showLoginState() { login.state = SMAppService.mainApp.status == .enabled ? .on : .off }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if login.state == .on { try service.register() } else { try service.unregister() }
        } catch where service.status != .requiresApproval {
            NSAlert(error: error).runModal()
        } catch {}
        // Turned off in System Settings before: only the user can turn it back on there.
        if login.state == .on, service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        showLoginState()
    }
}

/// The screen with the Dock, and the side it is on: the edge that macOS keeps windows away from.
/// If the Dock is hidden no edge is, so this is the main screen and the side chosen in System Settings.
func findDock() -> (NSScreen, Side) {
    for screen in NSScreen.screens {
        let all = screen.frame, free = screen.visibleFrame
        if free.minY > all.minY { return (screen, .bottom) }
        if free.minX > all.minX { return (screen, .left) }
        if free.maxX < all.maxX { return (screen, .right) }
    }
    let chosen = UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation")
    return (NSScreen.screens[0], chosen.flatMap(Side.init) ?? .bottom)
}

// The Dock's own rectangle. This function is private to macOS (there is no public one), but it needs
// no permission. It is looked up by name so that Twinky still runs if a macOS update removes it.
typealias DockRectFunction = @convention(c) (UnsafeMutablePointer<CGRect>) -> Void
let dockRectFunction = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockGetRect") // -2 = RTLD_DEFAULT
    .map { unsafeBitCast($0, to: DockRectFunction.self) }

/// Updates where the dog may go, then puts it there.
func refresh() {
    guard !NSScreen.screens.isEmpty else { return }
    let (screen, newSide) = findDock()
    let all = screen.frame, free = screen.visibleFrame
    let length = newSide == .bottom ? all.width : all.height
    if newSide != side || all != screenFrame { track = 0...(length - size.width) } // until the Dock is found
    screenFrame = all
    if newSide != side {
        side = newSide
        dog.facingLeft = side != .bottom // looks up a side Dock rather than down
        dog.needsDisplay = true
    }
    switch side {
    case .bottom: ground = free.minY - all.minY
    case .left: ground = free.minX - all.minX
    case .right: ground = all.maxX - free.maxX
    }
    if let dockRectFunction {
        var dock = CGRect.zero
        dockRectFunction(&dock) // measured from the top left of the main screen
        let start = side == .bottom ? dock.minX - all.minX : dock.minY + all.maxY - NSScreen.screens[0].frame.maxY
        let long = side == .bottom ? dock.width : dock.height, short = side == .bottom ? dock.height : dock.width
        // Ignore an empty (hidden) Dock, or one still on its way to another side, and keep the last known ends.
        if long > short, long > size.width { track = start...(start + long - size.width) }
    }
    placeOnDock()
}

/// Turns a point on the screen into one measured from the Dock.
func fromDock(_ point: NSPoint) -> NSPoint {
    switch side {
    case .bottom: NSPoint(x: point.x - screenFrame.minX, y: point.y - screenFrame.minY)
    case .left: NSPoint(x: screenFrame.maxY - point.y, y: point.x - screenFrame.minX)
    case .right: NSPoint(x: screenFrame.maxY - point.y, y: screenFrame.maxX - point.x)
    }
}

/// The dog's window on the screen when the dog is at this spot, measured from the Dock.
func onScreen(_ spot: NSPoint) -> NSRect {
    let top = screenFrame.maxY - spot.x - size.width // only for side Docks
    return switch side {
    case .bottom: NSRect(x: screenFrame.minX + spot.x, y: screenFrame.minY + spot.y, width: size.width, height: size.height)
    case .left: NSRect(x: screenFrame.minX + spot.y, y: top, width: size.height, height: size.width)
    case .right: NSRect(x: screenFrame.maxX - spot.y - size.height, y: top, width: size.height, height: size.width)
    }
}

/// Where the dog sits on the Dock.
func dockSpot() -> NSPoint {
    NSPoint(x: track.lowerBound + position * (track.upperBound - track.lowerBound), y: ground)
}

func moveDog(to newSpot: NSPoint) {
    spot = newSpot
    let frame = onScreen(spot)
    if frame.size == panel.frame.size { panel.setFrameOrigin(frame.origin) } else { panel.setFrame(frame, display: true) }
}

func placeOnDock() {
    if !airborne { moveDog(to: dockSpot()) }
}

func setPosition(fromX x: CGFloat) {
    position = min(max((x - track.lowerBound) / (track.upperBound - track.lowerBound), 0), 1)
}

let app = NSApplication.shared
let welcome = Welcome()
app.delegate = welcome
app.setActivationPolicy(.accessory)

UserDefaults.standard.register(defaults: [positionKey: 0.5])
// All of these are set by refresh().
var side = Side.bottom
var screenFrame = NSRect.zero // of the screen with the Dock
var ground: CGFloat = 0 // the Dock's thickness
var track: ClosedRange<CGFloat> = 0...1 // allowed x range for the dog's left edge
/// The highest the dog can go without leaving the screen.
var highestY: CGFloat { (side == .bottom ? screenFrame.height : screenFrame.width) - size.height }

var spot = NSPoint.zero // where the dog is, exactly: macOS rounds a window's position to whole points
var airborne = false // jumping, being dragged or falling
var position = min(max(CGFloat(UserDefaults.standard.double(forKey: positionKey)), 0), 1)

func makePanel(_ view: NSView) -> NSPanel {
    let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.ignoresMouseEvents = false
    panel.level = .statusBar // above the Dock
    // On every desktop, but never over full-screen apps.
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
    panel.contentView = view
    return panel
}

let dog = DogView(frame: NSRect(origin: .zero, size: size))
let panel = makePanel(dog)
/// Refreshes when `name` is posted, and again a second later once the Dock has finished animating.
func refreshOn(_ name: Notification.Name, from center: NotificationCenter) {
    _ = center.addObserver(forName: name, object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { refresh() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { refresh() } }
    }
}

// Displays changed, or the Dock was resized, moved or hidden.
refreshOn(NSApplication.didChangeScreenParametersNotification, from: .default)
// Opening or quitting an app can change the Dock's length.
refreshOn(NSWorkspace.didLaunchApplicationNotification, from: NSWorkspace.shared.notificationCenter)
refreshOn(NSWorkspace.didTerminateApplicationNotification, from: NSWorkspace.shared.notificationCenter)

/// Calls `react` on the main thread when `name` is posted.
func on(_ name: Notification.Name, from center: NotificationCenter, _ react: @escaping @MainActor () -> Void) {
    _ = center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { react() } }
}

on(NSWorkspace.didLaunchApplicationNotification, from: NSWorkspace.shared.notificationCenter) { dog.perkUp() }
on(NSWorkspace.didWakeNotification, from: NSWorkspace.shared.notificationCenter) { dog.wakeUp() }
// If the Mac wakes to a lock screen the dog can't be seen, so it stretches after that instead.
on(Notification.Name("com.apple.screenIsUnlocked"), from: DistributedNotificationCenter.default()) { dog.wakeUp() }
on(.NSProcessInfoPowerStateDidChange, from: .default) { dog.powerChanged() }

refresh()
dog.rest()
panel.orderFrontRegardless()
app.run()
