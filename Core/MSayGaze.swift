import Foundation

/// The two components are camera-plane coordinates in meters until calibrated.
/// In board coordinates, the center is zero and the corner dots are at ±1.
typealias SayPoint = SIMD2<Double>

struct SayCalibration {
    static let dots: [SayPoint] = [.zero, [-1, -1], [1, -1], [1, 1], [-1, 1]]
    let center: SayPoint
    private let xAxis: SayPoint
    private let yAxis: SayPoint
    private let determinant: Double
    private let verticalOffset: Double
    let planar: Bool

    init?(_ samples: [SayPoint], planar: Bool) {
        guard samples.count == 5, samples.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let top = samples[2] - samples[1]
        let bottom = samples[3] - samples[4]
        xAxis = (top + bottom) / 4
        let left = samples[4] - samples[1]
        let right = samples[3] - samples[2]
        yAxis = (left + right) / 4
        let width = hypot(xAxis.x, xAxis.y)
        let height = hypot(yAxis.x, yAxis.y)
        determinant = xAxis.x * yAxis.y - xAxis.y * yAxis.x
        self.planar = planar
        guard width > 0.004, !planar || (height > 0.004 && abs(determinant) > 0.45 * width * height) else {
            return nil
        }
        let corners = samples.dropFirst().reduce(.zero, +) / 4
        // Downward gaze can have a shorter range. Anchor vertical zero at
        // the measured center and fit the two half-ranges independently.
        let delta = corners - samples[0]
        verticalOffset = planar ? (delta.y * xAxis.x - delta.x * xAxis.y) / determinant : 0
        guard abs(verticalOffset) <= 0.55 else { return nil }
        center = (corners + samples[0] - yAxis * verticalOffset) / 2
        // Check that the measured directions actually distinguish the requested targets.
        for (sample, dot) in zip(samples, Self.dots) {
            let error = project(sample) - dot
            guard abs(error.x) < 0.72, !planar || abs(error.y) < 0.72 else { return nil }
        }
    }

    /// Persist the fitted transform only. Validate restored axes with the same
    /// separation checks used for fresh measurements.
    struct Profile: Codable {
        let center: SayPoint
        let xAxis: SayPoint
        let yAxis: SayPoint
        let planar: Bool
        var verticalOffset: Double? = nil

        var mapping: SayCalibration? {
            // Older profiles have a single vertical scale.
            let reference = SayCalibration.dots.map { dot -> SayPoint in
                let y = dot.y == 0 ? 0 : dot.y + (verticalOffset ?? 0)
                return center + xAxis * dot.x + yAxis * y
            }
            return SayCalibration(reference, planar: planar)
        }
    }

    var profile: Profile {
        Profile(center: center, xAxis: xAxis, yAxis: yAxis, planar: planar, verticalOffset: verticalOffset)
    }

    /// Reuse only if the center is still near neutral. A median alone could
    /// hide a gaze alternating between targets, so check the individual frames.
    func acceptsCenter(_ samples: [SayPoint]) -> Bool {
        guard samples.count >= 10 else { return false }
        let centered = samples.filter { sample in
            let point = project(sample)
            return abs(point.x) < 0.4 && abs(point.y) < 0.4
        }
        return centered.count * 4 >= samples.count * 3
    }

    func project(_ point: SayPoint) -> SayPoint {
        let p = point - center
        if !planar {
            return [(p.x * xAxis.x + p.y * xAxis.y) / (xAxis.x * xAxis.x + xAxis.y * xAxis.y), 0]
        }
        let y = (p.y * xAxis.x - p.x * xAxis.y) / determinant
        return [(p.x * yAxis.y - p.y * yAxis.x) / determinant,
                y / (y < 0 ? 1 - verticalOffset : 1 + verticalOffset)]
    }
}

/// A missing or ambiguous face never supplies a selection. Wait for a
/// consistent signal before continuing, even after a brief loss of tracking.
struct SayRecovery {
    enum State: Equatable { case ready, waiting, settling, checkAlignment, expired }
    private var unavailable: Double?
    private var stable: Double?
    private var moved: Double?
    private var needsCheck = false
    private var previous: Double?

    mutating func update(visible: Bool, displaced: Bool = false, changed: Bool = false, at time: Double) -> State {
        defer { previous = time }
        if let previous, time - previous > 0.18 {
            unavailable = unavailable ?? previous
            stable = nil
        }
        if let unavailable, time - unavailable >= 300 { return .expired }
        if changed { needsCheck = true; stable = nil }
        if !visible {
            unavailable = unavailable ?? time
            moved = nil
            stable = nil
            return .waiting
        }
        if displaced {
            moved = moved ?? time
            if let moved, time - moved >= 1.5 { needsCheck = true }
        } else { moved = nil }
        if displaced || needsCheck { unavailable = unavailable ?? time }
        guard unavailable != nil else { return .ready }
        if displaced && !needsCheck { stable = nil; return .waiting }
        stable = stable ?? time
        guard let stable, time - stable >= 0.8 else { return .settling }
        let result: State = needsCheck ? .checkAlignment : .ready
        self = SayRecovery()
        return result
    }
}

/// Number of communication choices, excluding the navigation row.
/// The rendered rows and the hit test share the same cell boundaries.
enum SayGrid: Int, CaseIterable {
    case pair = 1, classic = 2, compact = 4, standard = 6, extended = 8

    var columns: Int { max(2, rawValue / 2) }
    var rows: Int { self == .pair ? 1 : (self == .classic ? 2 : 3) }
    var count: Int { self == .pair ? 2 : rawValue + min(3, columns) }

    func indices(in row: Int) -> Range<Int> {
        let start = row * columns
        return start..<min(count, start + columns)
    }

    // Dots are 10% in from either edge. Reserve a neutral strip on
    // internal boundaries, narrower when retaining a stable highlight.
    static let dotScale = 0.4

    func target(at point: SayPoint, retaining focus: Int?) -> Int? {
        guard abs(point.x) < 2.1, rows == 1 || abs(point.y) < 2.1 else { return nil }
        let y = (0.5 + point.y * Self.dotScale) * Double(rows)
        let row = rows == 1 ? 0 : min(rows - 1, max(0, Int(y)))
        let range = indices(in: row)
        let x = (0.5 + point.x * Self.dotScale) * Double(range.count)
        let column = min(range.count - 1, max(0, Int(x)))
        let index = range.lowerBound + column
        let margin = index == focus ? 0.096 : 0.176
        // Accept a shallower downward glance into each lower row. Keep a
        // neutral boundary and don't move the hit area of the row above.
        let topMargin = rows == 3 && row > 0 ? (index == focus ? 0.03 : 0.06) : margin
        guard column == 0 || x > Double(column) + margin,
              column == range.count - 1 || x < Double(column + 1) - margin,
              row == 0 || y > Double(row) + topMargin,
              row == rows - 1 || y < Double(row + 1) - margin else { return nil }
        return index
    }
}

struct SayGaze {
    enum Method: String, CaseIterable { case blink = "Long blink", dwell = "Dwell" }
    let grid: SayGrid
    let method: Method
    let duration: Double
    private var smoothedPoint: SayPoint?
    private(set) var focus: Int?
    private(set) var progress = 0.0
    private(set) var resting = false
    private var lastFrame: Double?
    private var candidate: Int?
    private var since = 0.0
    private var leftFocusAt: Double?
    private var lastDwellFrame: Double?
    private var reopenedAt: Double?
    private var closing: Double?
    private var closed: Double?
    private var lastClosed: Double?
    private var locked: Int?
    private var blocked: Int?
    private var awaySince: Double?
    private var cooldown = 0.0

    init(grid: SayGrid, method: Method, duration: Double) {
        self.grid = grid
        self.method = method
        self.duration = duration
    }

    mutating func interrupt() {
        smoothedPoint = nil
        focus = nil
        candidate = nil
        leftFocusAt = nil
        lastDwellFrame = nil
        reopenedAt = nil
        progress = 0
        closing = nil
        closed = nil
        lastClosed = nil
        locked = nil
        lastFrame = nil
        awaySince = nil
    }

    // Never accept a blink across a tracking gap. Hold the pre-blink target
    // while the eyelids move, since gaze estimates during closure are unreliable.
    mutating func update(_ point: SayPoint, left: Double, right: Double, at time: Double) -> Int? {
        guard point.x.isFinite, point.y.isFinite, left.isFinite, right.isFinite else {
            interrupt()
            return nil
        }
        if let previous = lastFrame, time - previous > 0.18 || time <= previous { interrupt() }
        lastFrame = time
        if resting {
            guard max(left, right) < 0.42 else { reopenedAt = nil; return nil }
            reopenedAt = reopenedAt ?? time
            if let reopenedAt, time - reopenedAt >= 0.8 {
                resting = false
                interrupt()
            }
            return nil
        }
        if max(left, right) >= 0.42 {
            lastDwellFrame = nil
            if closing == nil {
                closing = time
                if method == .blink, candidate == focus, progress >= 1 { locked = focus }
            }
            if min(left, right) >= 0.62 {
                if closed == nil || time - (lastClosed ?? time) > 0.12 { closed = time }
                lastClosed = time
            }
            if let closing, time - closing > 1.4 {
                resting = true
                interrupt()
            }
            return nil
        }
        if let start = closing {
            let blink = closed.map { time - $0 >= duration } == true && time - start <= 1.4
                && lastClosed.map { time - $0 <= 0.12 } == true
            let target = locked
            if blink, let target { return deliver(target, at: time) }
            // A natural blink should not switch off the tile and flash it back on.
            self.closing = nil
            closed = nil
            lastClosed = nil
            locked = nil
            since += time - start
            if method == .blink, leftFocusAt != nil { leftFocusAt = time }
            return nil
        }
        let smooth = (smoothedPoint ?? point) * 0.72 + point * 0.28
        smoothedPoint = smooth
        // Keep the visible border steady through small excursions. Selection
        // requires agreement from both the current and filtered measurements.
        let raw = target(at: point)
        let next = raw == target(at: smooth) ? raw : nil
        if let blocked {
            if raw == blocked || target(at: smooth) == blocked { awaySince = nil }
            else if let awaySince {
                if time - awaySince > 0.25 { self.blocked = nil }
            } else { awaySince = time }
        }
        let eligible = time >= cooldown && next != blocked ? next : nil
        if candidate != eligible {
            candidate = eligible
            since = time
        }
        if eligible != focus {
            leftFocusAt = leftFocusAt ?? time
            lastDwellFrame = nil
            // Noise at a boundary can interrupt a single measurement.
            // Freeze only for ambiguity, never for a confirmed rival tile.
            if method == .dwell, eligible == nil, let leftFocusAt, time - leftFocusAt < 0.20 {
                return nil
            }
            progress = 0
            if eligible != nil, time - since >= (focus == nil ? 0.22 : 0.32) {
                focus = eligible
                // Let the user see the highlight before starting the ring.
                since = time
            } else {
                if let leftFocusAt, time - leftFocusAt >= 0.55, eligible == nil { focus = nil }
                return nil
            }
        }
        if let leftFocusAt, time - leftFocusAt >= 0.20 { progress = 0 }
        leftFocusAt = nil
        guard let focus else { progress = 0; return nil }
        if method == .blink {
            progress = min(1, (time - since) / 0.35)
        } else {
            // Only adjacent matching frames earn time. Require a final
            // stable look even when the ring was nearly full before a pause.
            if let lastDwellFrame {
                progress = min(1, progress + (time - lastDwellFrame) / duration)
            }
            lastDwellFrame = time
            if progress >= 1, time - since >= 0.12 { return deliver(focus, at: time) }
        }
        return nil
    }

    private func target(at point: SayPoint) -> Int? {
        grid.target(at: point, retaining: focus)
    }

    private mutating func deliver(_ target: Int, at time: Double) -> Int {
        interrupt()
        cooldown = time + 0.85
        if method == .dwell { blocked = target }
        return target
    }
}

/// Shared communication actions are paginated only for gaze. Navigation
/// occupies the last target, so a page change never shifts Next onto speech.
struct SayEyeItem: Equatable {
    enum Command: Equatable {
        case select(SayChoice.Action), board(SayPage), boards, resume, replay, mute, captions, touch
        case next, previous, confirm(SayChoice.Action), cancel
    }
    let title: String
    let icon: String
    let command: Command

    init(_ title: String, _ icon: String, _ command: Command) {
        self.title = title
        self.icon = icon
        self.command = command
    }

    init(_ choice: SayChoice) {
        self.init(choice.title, choice.icon, .select(choice.action))
    }
}

struct SayEyeDeck {
    let title: String
    let text: String
    let items: [SayEyeItem]
    let depth: Int
    private var back: SayEyeItem?
    private var launcher = false
    private static let previous = SayEyeItem("နောက်သို့", "arrow.backward", .previous)
    private static let menu = SayEyeItem("CareBoard", "square.grid.2x2.fill", .boards)

    init(session: SaySession, personal: [String], boards: Bool, pending: SayChoice.Action?, speak: Bool, captions: Bool = false) {
        depth = session.path.count
        if let pending {
            title = "Confirm"
            if case .say(let message) = pending { text = message }
            else { text = "စာအားလုံး ရှင်းမလား" }
            items = [.init("မလုပ်တော့ဘူး", "xmark.circle.fill", .cancel),
                     .init("အတည်ပြုမယ်", "checkmark.circle.fill", .confirm(pending))]
            return
        }
        if boards {
            launcher = true
            title = "CareBoard"
            text = "ဘယ်လိုပြောချင်ပါသလဲ"
            var links: [SayEyeItem] = [
                .init("Yes / No", "checkmark.bubble.fill", .board(.answers)),
                .init("Quick Talk", "square.grid.2x2.fill", .board(.home)),
                .init("Free Talk", "text.cursor", .board(.write))
            ]
            if !personal.isEmpty {
                links.append(.init(SayPage.personal.title, "star.fill", .board(.personal)))
            }
            links += [.init(SayPage.clarify.title, "bubble.left.and.bubble.right.fill", .board(.clarify)),
                      .init("နောက်သို့", "arrow.backward", .resume),
                      .init(speak ? "Mute" : "Unmute", speak ? "speaker.slash.fill" : "speaker.wave.2.fill", .mute),
                      .init(captions ? "Hide captions" : "Show captions", "captions.bubble.fill", .captions),
                      .init("Touch", "hand.tap.fill", .touch)]
            items = links
            return
        }

        let replay = SayEyeItem("ထပ်ပြောမယ်", "speaker.wave.2.fill", .replay)
        let resume = SayEyeItem("နောက်သို့", "arrow.backward", .select(.backToChoices))
        if let message = session.message, session.page != .answers {
            title = "Message"
            text = message
            items = [session.followUp.map(SayEyeItem.init), replay, resume, Self.menu].compactMap { $0 }
            return
        }
        title = session.page == .answers && session.message != nil
            ? "Last answer · \(session.answerNumber)" : session.page.title
        text = session.message ?? (session.writing ? session.draft : "")
        var list = session.page.choices(draft: session.draft, personal: personal).map(SayEyeItem.init)
        if session.page == .write, !session.draft.isEmpty {
            // Put the first continuations within one selection. Keep Speak
            // on the first page for complete sentences, Undo near the front.
            if !SayGrammar.suggestions(session.draft).isEmpty {
                let edits = list.prefix(2)
                list = Array(list.dropFirst(2))
                list.insert(contentsOf: edits, at: min(2, list.count))
            }
        }
        if session.page == .answers, session.message != nil {
            list += [replay, .init("Clear answer", "xmark.circle", .select(.backToChoices))]
        }
        let root = session.path.isEmpty || (depth == 1 && [.answers, .personal, .clarify, .write].contains(session.page))
        back = root ? Self.menu : SayEyeItem("နောက်သို့", "arrow.backward", .select(.back))
        items = list
    }

    func pageCount(grid: SayGrid) -> Int {
        if grid.rows == 3 {
            let choices = launcher ? items.count - 1 : items.count
            return max(1, (choices + grid.rawValue - 1) / grid.rawValue)
        }
        if grid == .pair {
            // A way out after every pair of choices, even in a long word list.
            if back != nil { return max(1, items.count + (items.count + 1) / 2) }
            return items.count <= 2 ? 1 : items.count
        }
        // The first launcher page has three boards. Other pages have two choices.
        if launcher { return 1 + (items.count - 2) / 2 }
        return back == nil ? 1 : max(1, (items.count + 1) / 2)
    }

    func page(_ index: Int, grid: SayGrid) -> [SayEyeItem?] {
        let count = pageCount(grid: grid)
        let current = index % count
        let last = current == count - 1
        let next = SayEyeItem(last ? "ပထမစာမျက်နှာ" : "နောက်ထပ်", last ? "arrow.uturn.backward" : "arrow.right", .next)
        if grid.rows == 3 {
            var cells = [SayEyeItem?](repeating: nil, count: grid.count)
            if !launcher && back == nil {
                if items.first?.command == .cancel {
                    cells[0] = items[0]
                    cells[grid.columns - 1] = items[1]
                } else {
                    for (index, item) in items.dropLast(2).enumerated() { cells[index] = item }
                    cells[grid.rawValue] = items[items.count - 2]
                    cells[grid.rawValue + 1] = Self.menu
                }
                return cells
            }
            let choices = launcher ? items.filter { $0.command != .resume } : items
            let capacity = grid.rawValue
            for (index, item) in choices.dropFirst(current * capacity).prefix(capacity).enumerated() {
                cells[index] = item
            }
            let parent = launcher ? items.first { $0.command == .resume } : back
            let hasHome = grid.columns >= 3 && !launcher
            if current > 0 { cells[capacity] = Self.previous }
            else if !hasHome || parent?.command != .boards { cells[capacity] = parent }
            if hasHome { cells[capacity + 1] = Self.menu }
            if count > 1 { cells[grid.count - 1] = next }
            return cells
        }
        if grid == .pair {
            if let back {
                let position = current / 3 * 2 + current % 3
                let shortcut = current % 3 == 2 || position >= items.count
                return [shortcut ? back : items[position], count == 1 ? nil : next]
            }
            if count == 1 { return [items[0], items[1]] }
            return [items[current], next]
        }
        if launcher && current == 0 { return [items[0], items[1], items[2], next] }
        if !launcher && back == nil {
            // Confirmations and messages keep their own cancel / return actions.
            if items.count == 2 { return [items[0], items[1], nil, nil] }
            if items.count == 3 { return [items[0], nil, items[1], items[2]] }
            return items.map(Optional.some)
        }
        let start = current * 2 + (launcher ? 1 : 0)
        let left = items.indices.contains(start) ? items[start] : nil
        let right = items.indices.contains(start + 1) ? items[start + 1] : nil
        return [left, right, current == 0 ? back : Self.previous,
                count > 1 ? next : (back?.command == .boards ? nil : Self.menu)]
    }
}
