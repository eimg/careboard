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

/// Only these built-in commands can appear in the calibrated field. Documents
/// can supply message choices and local links, never application commands.
struct SayEyeItem: Equatable {
    enum Command: Hashable {
        case open(UUID), library, act(BoardSession.Action)
        case controls, closeControls, pause, resume, mute, captions, touch, next, previous
    }
    let title: String
    let icon: String
    let command: Command
    var choice: BoardChoice?
    var presentation = CardPresentation.textAndPicture
    var color = CardColor.white
    var subtitle: String?

    init(_ title: String, _ icon: String, _ command: Command) {
        self.title = title
        self.icon = icon
        self.command = command
    }

    init(_ choice: BoardChoice, presentation: CardPresentation) {
        self.init(choice.label, choice.symbol, .act(.choose(choice.id)))
        self.choice = choice
        self.presentation = presentation
        color = choice.color ?? .white
    }

    init(cover board: BoardDocument) {
        self.init(board.name, board.symbol, .open(board.id))
        presentation = board.illustratedCover ? .textAndPicture : .text
        color = board.coverColor ?? .white
        subtitle = board.coverSubtitle
    }

    static let controls = Self("Controls", "switch.2", .controls)
    static let close = Self("Return", "arrow.uturn.backward", .closeControls)
    static let library = Self("Boards", "rectangle.stack", .library)
    static let start = Self("Start page", "house.fill", .act(.home))
    static let back = Self("နောက်သို့", "chevron.backward", .act(.back))
    static let pause = Self("Pause", "pause.fill", .pause)
    static let resume = Self("Resume", "play.fill", .resume)
}

/// The same tracker lives across library, board, controls and rest screens.
/// Store the slice of choices separately from the controls menu's own paging.
struct CommunicationSession {
    enum Overlay { case none, controls, paused }
    enum Layout: Equatable {
        case touch(Int), gaze(SayGrid)

        func slice(containing index: Int) -> Int {
            switch self {
            case .touch(let capacity): return index / max(1, capacity)
            case .gaze(.pair): return index + index / 2 // every third screen is Controls
            case .gaze(let grid): return index / grid.rawValue
            }
        }
    }

    // Page numbers aren't interchangeable across touch and calibrated grids.
    // Remember the actual link or cover so changing layouts can locate it again.
    private struct ReturnPoint {
        let index: Int
        var slice: Int
    }
    private var layout: Layout?
    private(set) var board: BoardSession?
    private(set) var overlay = Overlay.none
    private(set) var slice = 0
    private var controlSlice = 0
    private var libraryOrigin = ReturnPoint(index: 0, slice: 0)
    private var parents = [ReturnPoint]()
    let preview: Bool

    init(initial: BoardDocument? = nil, preview: Bool = false) {
        board = initial.map { BoardSession(board: $0) }
        self.preview = preview
    }

    var visibleSlice: Int {
        if overlay == .controls { return controlSlice }
        return overlay == .paused || board?.pending != nil ? 0 : slice
    }

    mutating func useLayout(_ newLayout: Layout) {
        guard layout != newLayout else { return }
        layout = newLayout
        slice = 0
        controlSlice = 0
        libraryOrigin.slice = newLayout.slice(containing: libraryOrigin.index)
        for i in parents.indices {
            parents[i].slice = newLayout.slice(containing: parents[i].index)
        }
    }

    mutating func interrupt() {
        board?.perform(.cancel, confirm: false)
        if overlay == .controls { overlay = .none }
    }

    /// Navigation and selection are resolved here for both input methods.
    @discardableResult
    mutating func perform(_ command: SayEyeItem.Command, boards: [BoardDocument],
                          confirm: Bool, count: Int = 1) -> BoardSession.Feedback {
        guard overlay != .paused || command == .resume else { return .none }
        switch command {
        case .next:
            if overlay == .controls { controlSlice = (controlSlice + 1) % max(count, 1) }
            else { slice = (slice + 1) % max(count, 1) }
            return .none
        case .previous: slice = max(0, slice - 1)
        case .controls:
            controlSlice = 0
            overlay = .controls
            return .none
        case .closeControls, .resume, .touch: break
        case .pause:
            interrupt()
            overlay = .paused
            return .none
        case .act(.back) where board?.pending == nil && board?.path.count == 1:
            if preview {
                overlay = .none
                return .closePreview
            }
            fallthrough
        case .library:
            guard !preview, board != nil, board?.pending == nil else { return .none }
            board = nil
            slice = libraryOrigin.slice
            parents.removeAll()
        case .open(let id):
            guard !preview, board == nil, let index = boards.firstIndex(where: { $0.id == id }) else { return .none }
            libraryOrigin = ReturnPoint(index: index, slice: slice)
            slice = 0
            board = BoardSession(board: boards[index])
        case .act(let action):
            let depth = board?.path.count ?? 0
            let parent = board?.page
            let pendingID = board?.pending?.id
            let result = board?.perform(action, confirm: confirm) ?? .none
            let newDepth = board?.path.count ?? 0
            if newDepth > depth {
                let linkID: UUID?
                if case .choose(let id) = action { linkID = id }
                else { linkID = pendingID }
                let index = parent?.choices.firstIndex { $0.id == linkID } ?? 0
                parents.append(ReturnPoint(index: index, slice: slice))
                slice = 0
            } else if newDepth < depth {
                for _ in newDepth..<depth { slice = parents.popLast()?.slice ?? 0 }
            }
            overlay = .none
            return result
        case .mute, .captions: break
        }
        overlay = .none
        return .none
    }
}

struct SayEyeDeck {
    let title: String
    let text: String
    let items: [SayEyeItem]
    let pageIndex: Int
    let selected: UUID?
    private let mode: CommunicationSession.Overlay
    private let shortcut: SayEyeItem?
    let reviewing: Bool
    var paused: Bool { mode == .paused }

    init(session: CommunicationSession, boards: [BoardDocument], captions: Bool, speak: Bool) {
        pageIndex = session.visibleSlice
        mode = session.overlay
        let board = session.board
        selected = board?.delivered?.id
        let selection = board?.pending ?? board?.delivered
        let caption = captions ? selection?.caption ?? "" : ""
        let output = [selection?.output ?? "", caption].filter { !$0.isEmpty }.joined(separator: " · ")
        let nested = (board?.path.count ?? 0) > 1
        shortcut = board == nil ? nil : .back
        reviewing = board?.pending != nil && mode == .none
        switch mode {
        case .paused:
            title = "Paused"
            text = "Select Resume when ready"
            items = [.resume]
        case .controls:
            title = "Controls"
            text = output
            var list = [SayEyeItem]()
            if board != nil { list.append(.back) }
            if nested && !session.preview { list.append(.library) }
            if selection != nil {
                if speak { list.append(.init("Repeat", "speaker.wave.2.fill", .act(.replay))) }
                list.append(.init("Clear", "xmark.circle", .act(.clear)))
            }
            list.append(.pause)
            list.append(.init(speak ? "Mute" : "Sound on", speak ? "speaker.slash.fill" : "speaker.wave.2.fill", .mute))
            if session.slice > 0 { list.append(.init("Previous", "arrow.left", .previous)) }
            if nested { list.append(.start) }
            list.append(.init(captions ? "Hide captions" : "Captions", "captions.bubble", .captions))
            items = list
        case .none:
            text = output
            if reviewing {
                title = "Confirm?"
                items = [.back, .init("အတည်ပြုမယ်", "checkmark.circle.fill", .act(.confirm))]
            } else if let board {
                title = board.page.prompt.isEmpty ? board.board.name : board.page.prompt
                let page = board.page
                items = page.choices.map { SayEyeItem($0, presentation: page.presentation) }
            } else {
                title = "CareBoard"
                items = boards.map { SayEyeItem(cover: $0) }
            }
        }
    }

    // The horizontal layout has no navigation row. Insert an escape after
    // each pair of choices, including the final odd choice.
    func pageCount(grid: SayGrid) -> Int {
        if paused || reviewing { return 1 }
        if grid == .pair { return max(1, items.count + (items.count + 1) / 2) }
        return max(1, (items.count + grid.rawValue - 1) / grid.rawValue)
    }

    func page(_ index: Int, grid: SayGrid) -> [SayEyeItem?] {
        var cells = [SayEyeItem?](repeating: nil, count: grid.count)
        if paused {
            cells[grid.count - 1] = .resume
            return cells
        }
        if reviewing {
            cells[0] = items[0]
            cells[grid.columns - 1] = items[1]
            return cells
        }
        let count = pageCount(grid: grid)
        let current = index % count
        let last = current == count - 1
        let next = SayEyeItem(last ? "First" : "Next", last ? "arrow.uturn.backward" : "arrow.right", .next)
        let menu: SayEyeItem = mode == .controls ? .close : .controls
        if grid == .pair {
            let position = current / 3 * 2 + current % 3
            cells[0] = current % 3 == 2 || position >= items.count ? menu : items[position]
        } else {
            let capacity = grid.rawValue
            for (offset, item) in items.dropFirst(current * capacity).prefix(capacity).enumerated() {
                cells[offset] = item
            }
            cells[capacity] = menu
            if grid.columns >= 3 && mode == .none { cells[capacity + 1] = shortcut }
        }
        if count > 1 { cells[grid.count - 1] = next }
        return cells
    }
}
