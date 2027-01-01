#if canImport(CryptoKit)
import CryptoKit
#endif
import XCTest
#if SWIFT_PACKAGE
@testable import CareBoardCore
#else
import SwiftUI
@testable import CareBoard
#endif

final class MSayTests: XCTestCase {
    func testFivePointCalibrationAndAmbiguousTargets() throws {
        let raw = SayCalibration.dots.map { point in
            SayPoint(0.02 + 0.04 * point.y, 0.01 - 0.018 * point.x)
        }
        let map = try XCTUnwrap(SayCalibration(raw, planar: true))
        let data = try JSONEncoder().encode(map.profile)
        let saved = try JSONDecoder().decode(SayCalibration.Profile.self, from: data)
        let restored = try XCTUnwrap(saved.mapping)
        XCTAssertNil(SayCalibration.Profile(center: .zero, xAxis: .zero, yAxis: .zero, planar: true).mapping)
        let steady = Array(repeating: raw[0], count: 12)
        XCTAssertTrue(map.acceptsCenter(steady))
        XCTAssertFalse(map.acceptsCenter(Array(steady.prefix(9))))
        XCTAssertFalse(map.acceptsCenter(Array(repeating: raw[1], count: 12)))
        XCTAssertFalse(map.acceptsCenter(Array(steady.prefix(6)) + Array(repeating: raw[2], count: 6)))
        for (sample, expected) in zip(raw, SayCalibration.dots) {
            XCTAssertEqual(restored.project(sample).x, expected.x, accuracy: 0.001)
            XCTAssertEqual(restored.project(sample).y, expected.y, accuracy: 0.001)
        }
        XCTAssertNil(SayCalibration(Array(repeating: .zero, count: 5), planar: false))
        let flat = raw.map { SayPoint(0, $0.y) }
        XCTAssertNil(SayCalibration(flat, planar: true))
        XCTAssertNotNil(SayCalibration(flat, planar: false))

        // In landscape a downward glance can travel only half as far as
        // an upward one, along the camera's horizontal axis.
        var asymmetric = raw
        for i in [3, 4] { asymmetric[i].x = 0.04 }
        let fit = try XCTUnwrap(SayCalibration(asymmetric, planar: true))
        let resumed = try XCTUnwrap(fit.profile.mapping)
        for (sample, expected) in zip(asymmetric, SayCalibration.dots) {
            XCTAssertEqual(resumed.project(sample).y, expected.y, accuracy: 0.001)
        }
        for i in [3, 4] { asymmetric[i].x = raw[0].x }
        XCTAssertNil(SayCalibration(asymmetric, planar: true))
        let legacy = SayCalibration.Profile(center: raw[0], xAxis: [0, -0.018], yAxis: [0.04, 0], planar: true)
        let oldData = try JSONEncoder().encode(legacy)
        let oldMap = try XCTUnwrap(JSONDecoder().decode(SayCalibration.Profile.self, from: oldData).mapping)
        XCTAssertEqual(oldMap.project(raw[3]).y, 1, accuracy: 0.001)
    }

    func testGazeCentersAndNeutralGapsIncludingShortNavigationRow() {
        for grid in SayGrid.allCases {
            var index = 0
            for row in 0..<grid.rows {
                let y = ((Double(row) + 0.5) / Double(grid.rows) - 0.5) / SayGrid.dotScale
                let columns = grid.indices(in: row).count
                for column in 0..<columns {
                    let x = ((Double(column) + 0.5) / Double(columns) - 0.5) / SayGrid.dotScale
                    XCTAssertEqual(grid.target(at: [x, y], retaining: nil), index)
                    if column > 0 {
                        let edge = (Double(column) / Double(columns) - 0.5) / SayGrid.dotScale
                        XCTAssertNil(grid.target(at: [edge, y], retaining: index))
                    }
                    index += 1
                }
            }
            XCTAssertEqual(index, grid.count)
        }
    }

    func testBlinkLocksTargetAndRejectsShortClosuresLossAndRest() {
        var gaze = SayGaze(grid: .classic, method: .blink, duration: 0.4)
        var time = 0.0
        var sent: [Int] = []
        func frames(_ count: Int, _ blink: Double, point: SayPoint = [-1, 1]) {
            for _ in 0..<count {
                time += 0.05
                if let item = gaze.update(point, left: blink, right: blink, at: time) { sent.append(item) }
            }
        }
        frames(15, 0)
        frames(3, 1)
        frames(16, 0)
        frames(10, 1)
        time += 0.5
        frames(16, 0)
        XCTAssertTrue(sent.isEmpty)
        frames(10, 1, point: [1, -1])
        frames(1, 0, point: [1, -1])
        XCTAssertEqual(sent, [2])
        frames(30, 0)
        frames(36, 1)
        frames(10, 0)
        XCTAssertTrue(gaze.resting)
        XCTAssertEqual(sent, [2])
        frames(34, 0)
        XCTAssertFalse(gaze.resting)
        XCTAssertEqual(sent, [2])
        frames(10, 1)
        frames(1, 0)
        XCTAssertEqual(sent, [2, 2])
    }

    func testGazeStaysSteadyAndCannotCommitDuringTransition() {
        var gaze = SayGaze(grid: .classic, method: .blink, duration: 0.4)
        var now = 0.0
        func look(_ x: Double, _ count: Int, closed: Double = 0) {
            for _ in 0..<count {
                now += 0.05
                XCTAssertNil(gaze.update([x, -1], left: closed, right: closed, at: now))
            }
        }
        look(-1, 12)
        XCTAssertEqual(gaze.focus, 0)
        look(-1, 3, closed: 1)
        look(-1, 1)
        XCTAssertEqual(gaze.focus, 0)
        for x in [0.02, -0.1, 0.08, -0.2, 0.17, -0.15] {
            look(x, 1)
            XCTAssertEqual(gaze.focus, 0)
        }
        look(-1, 14)
        look(1, 4)
        XCTAssertEqual(gaze.focus, 0)
        look(1, 11, closed: 1)
        look(1, 1)
        look(1, 12)
        XCTAssertEqual(gaze.focus, 1)
    }

    func testTrackingRecoveryWaitsAndRechecksAfterDisplacement() {
        var recovery = SayRecovery()
        XCTAssertEqual(recovery.update(visible: false, at: 0), .waiting)
        XCTAssertEqual(recovery.update(visible: false, at: 90), .waiting)
        for i in 0..<8 {
            XCTAssertEqual(recovery.update(visible: true, at: 90 + Double(i) / 10), .settling)
        }
        XCTAssertEqual(recovery.update(visible: true, at: 90.81), .ready)
        for i in 0..<15 {
            XCTAssertEqual(recovery.update(visible: true, displaced: true, at: 90.9 + Double(i) / 10), .waiting)
        }
        for i in 0..<8 {
            XCTAssertEqual(recovery.update(visible: true, displaced: true, at: 92.41 + Double(i) / 10), .settling)
        }
        XCTAssertEqual(recovery.update(visible: true, displaced: true, at: 93.22), .checkAlignment)
        XCTAssertEqual(recovery.update(visible: false, at: 93.3), .waiting)
        XCTAssertEqual(recovery.update(visible: false, at: 394), .expired)
    }

    func testDwellRequiresLeavingBeforeRepeating() {
        var gaze = SayGaze(grid: .pair, method: .dwell, duration: 1)
        var sent: [Int] = []
        for step in 0...120 {
            let x = (40...60).contains(step) ? 0.0 : 1.0
            if let item = gaze.update([x, 0], left: 0, right: 0, at: Double(step) / 10) { sent.append(item) }
        }
        XCTAssertEqual(sent, [1, 1])
    }

    func testLowerRowDwellPausesForBriefNoiseAndRequiresStableReturn() {
        for grid in [SayGrid.standard, .extended] {
            let lower = grid.rawValue + 1
            var gaze = SayGaze(grid: grid, method: .dwell, duration: 1)
            var time = 0.0
            var hits: [Int] = []
            func look(_ y: Double, frames: Int) {
                for _ in 0..<frames {
                    time += 0.05
                    if let hit = gaze.update([0, y], left: 0, right: 0, at: time) { hits.append(hit) }
                }
            }
            look(0.52, frames: 25)
            XCTAssertEqual(gaze.focus, lower)
            let almost = gaze.progress
            XCTAssertGreaterThan(almost, 0.9)
            look(0.41, frames: 2)
            XCTAssertEqual(gaze.progress, almost)
            look(0.52, frames: 2)
            XCTAssertTrue(hits.isEmpty)
            look(0.52, frames: 25)
            XCTAssertEqual(hits, [lower])
        }
    }

    func testDwellCannotCarryThroughLookAwayOrTrackingLoss() {
        for interruption in ["boundary", "other tile", "lost", "closed"] {
            var gaze = SayGaze(grid: .standard, method: .dwell, duration: 1)
            var time = 0.0
            func frames(_ count: Int, y: Double = 0.8, lid: Double = 0) {
                for _ in 0..<count {
                    time += 0.05
                    XCTAssertNil(gaze.update([0, y], left: lid, right: lid, at: time), interruption)
                }
            }
            frames(24)
            XCTAssertGreaterThan(gaze.progress, 0.8)
            switch interruption {
            case "boundary": frames(6, y: 0.41)
            case "other tile": frames(4, y: -0.9)
            case "lost": time += 0.3
            default: frames(32, lid: 1)
            }
            frames(10)
            XCTAssertLessThan(gaze.progress, 0.6, interruption)
        }
    }

    func testRepeatedAnswersStayOnSameBoard() {
        var session = SaySession()
        session.apply(.open(.answers))
        for answer in [SayPage.no, SayPage.no, SayPage.yes] {
            session.apply(answer.action)
            XCTAssertEqual(session.page, .answers)
            XCTAssertEqual(session.message, answer.title)
        }
        XCTAssertEqual(session.answerNumber, 3)
    }

    func testPainFollowUpRetainsOnlyTheChosenLocationAndDegree() throws {
        for site in SaySite.allCases {
            var session = SaySession()
            session.apply(.open(.pain))
            session.apply(.say(site.message))
            let follow = try XCTUnwrap(session.followUp)
            XCTAssertEqual(follow.action, .open(.intensity(site)))
            session.apply(follow.action)
            XCTAssertNil(session.message)
            let degrees = session.page.choices(draft: "", personal: [])
            XCTAssertEqual(degrees.count, 3)
            for choice in degrees {
                session.apply(choice.action)
                XCTAssertTrue(try XCTUnwrap(session.message).hasPrefix(site.rawValue))
                XCTAssertNil(session.followUp)
            }
        }
    }

    func testCompletionUndoPreservesTypedMarksAndNoMessageUntilSpeak() throws {
        var session = SaySession()
        session.apply(.open(.write))
        session.apply(.add("အ"))
        let starter = try XCTUnwrap(SayPage.completions(session.draft).first { $0.title == "အမေ" })
        session.apply(starter.action)
        XCTAssertEqual(session.draft, "အမေ")
        let choices = session.page.choices(draft: session.draft, personal: [])
        let full = try XCTUnwrap(choices.first { $0.title == "အမေ့ကို တွေ့ချင်တယ်" })
        session.apply(full.action)
        XCTAssertEqual(session.draft, full.title)
        XCTAssertNil(session.message)
        session.apply(.undo)
        XCTAssertEqual(session.draft, "အမေ")
        session.apply(.open(.letters))
        session.apply(.open(.group(3)))
        session.apply(.add("့"))
        XCTAssertEqual(session.page, .write)
        XCTAssertEqual(session.draft, "အမေ့")
        session.apply(.undo)
        XCTAssertEqual(session.draft, "အမေ")
        session.edit("ဒီနေ့ ကျော")
        let pick = try XCTUnwrap(SayPage.completions(session.draft, personal: ["ကျောင်းသွားမယ်"]).first)
        session.apply(pick.action)
        XCTAssertEqual(session.draft, "ဒီနေ့ ကျောင်းသွားမယ်")
        session.apply(.undo)
        XCTAssertEqual(session.draft, "ဒီနေ့ ကျော")
        XCTAssertTrue(SayPage.completions("ကျန်းမ").contains { $0.title == "ကျန်းမာရေး" })
        XCTAssertTrue(SayPage.completions("ဒီနေ့ ဘာ").contains { $0.title == "ဒီနေ့ ဘာနေ့လဲ" })
    }

    func testGuidedWritingAndRevisionUndo() throws {
        let examples = [
            ("ကျွန်မ ရေ", "ရေသောက်", "ကျွန်မ ရေသောက်"),
            ("ကျွန်မ ရေသောက်", "ရေမသောက်ချင်ဘူး", "ကျွန်မ ရေမသောက်ချင်ဘူး"),
            ("ထမင်းစား", "ထမင်းစားလို့ရလား", "ထမင်းစားလို့ရလား"),
            ("အမေ", "အမေ့ကို ခေါ်ပေးပါ", "အမေ့ကို ခေါ်ပေးပါ"),
            ("အဖေ့ကို တွေ့", "အဖေ့ကို မတွေ့ချင်ဘူး", "အဖေ့ကို မတွေ့ချင်ဘူး"),
            ("ခေါင်း", "ခေါင်းအရမ်းနာတယ်", "ခေါင်းအရမ်းနာတယ်"),
            ("မနက်ဖြန်", "မနက်ဖြန် ပြန်မယ်", "မနက်ဖြန် ပြန်မယ်"),
            ("ကျေးဇူးတင်ပါတယ် ", "ဂရုစိုက်ပါ", "ကျေးဇူးတင်ပါတယ် ဂရုစိုက်ပါ")
        ]
        var session = SaySession()
        session.apply(.open(.write))
        for (input, option, output) in examples {
            session.edit(input)
            let items = session.page.choices(draft: session.draft, personal: [])
            let choice = try XCTUnwrap(items.first { $0.title == option }, input)
            session.apply(choice.action)
            XCTAssertEqual(session.draft, output)
            XCTAssertNil(session.message)
            session.apply(.undo)
            XCTAssertTrue(session.draft.unicodeScalars.elementsEqual(input.unicodeScalars))
        }
        for topic in SayTopic.allCases {
            for word in topic.terms { XCTAssertFalse(SayGrammar.suggestions(word).isEmpty, word) }
        }
    }

    func testStarterFilesArePortableEditableDocuments() throws {
        let boards = try BoardDocument.templates()
        XCTAssertEqual(boards.count, 6)
        XCTAssertEqual(Set(boards.map(\.id)).count, boards.count)
        for board in boards {
            let encoded = try board.encoded()
            XCTAssertEqual(try JSONDecoder().decode(BoardDocument.self, from: encoded), board)
            for choice in board.pages.flatMap(\.choices) where choice.action != .link {
                XCTAssertTrue(SayPage.phrases.contains(choice.output), choice.output)
            }
        }
    }

    func testAllGazeLayoutsPreserveChoiceOrderAndNavigation() throws {
        let boards = try BoardDocument.templates()
        for board in boards {
            var queue = [CommunicationSession(initial: board)]
            var visited = Set<UUID>()
            while let session = queue.popLast() {
                let active = try XCTUnwrap(session.board)
                guard visited.insert(active.page.id).inserted else { continue }
                let deck = SayEyeDeck(session: session, boards: boards, captions: true, speak: false)
                for grid in SayGrid.allCases {
                    let count = deck.pageCount(grid: grid)
                    let pages = (0..<count).map { deck.page($0, grid: grid) }
                    let visible = pages.flatMap { $0 }.compactMap { $0 }
                    XCTAssertEqual(visible.compactMap(\.choice), active.page.choices)
                    XCTAssertTrue(visible.contains { $0.command == .controls })
                    for page in pages {
                        XCTAssertEqual(page.count, grid.count)
                        if count > 1 { XCTAssertEqual(page.last??.command, .next) }
                    }
                }
                for item in deck.items {
                    var next = session
                    next.perform(item.command, boards: boards, confirm: false)
                    if next.board?.path != active.path { queue.append(next) }
                }
            }
            XCTAssertEqual(visited.count, board.pages.count)
        }
    }

    /// Traverse only reachable calibrated targets, including single-choice layouts.
    func testHandsFreeTripThroughLibraryLinkedBoardsAndControls() throws {
        let boards = try BoardDocument.templates()
        let needs = try XCTUnwrap(boards.first { $0.coverSubtitle == "Everyday Needs" })
        let family = try XCTUnwrap(boards.first { $0.coverSubtitle == "Family & Comfort" })
        for grid in SayGrid.allCases {
            var session = CommunicationSession()
            var sound = true
            func deck() -> SayEyeDeck {
                SayEyeDeck(session: session, boards: boards, captions: false, speak: sound)
            }
            @discardableResult
            func select(_ command: SayEyeItem.Command) throws -> BoardSession.Feedback {
                let count = deck().pageCount(grid: grid)
                for _ in 0..<count {
                    let visible = deck().page(session.visibleSlice, grid: grid).compactMap { $0?.command }
                    if visible.contains(command) {
                        if command == .mute { sound.toggle() }
                        return session.perform(command, boards: boards, confirm: true, count: count)
                    }
                    guard visible.contains(.next) else { break }
                    session.perform(.next, boards: boards, confirm: true, count: count)
                }
                XCTFail("Unreachable \(command) on \(grid)")
                throw BoardError.missingLink
            }
            try select(.open(needs.id))
            let link = try XCTUnwrap(needs.pages[0].choices.first { $0.action == .link })
            try select(.act(.choose(link.id)))
            let choice = try XCTUnwrap(session.board?.page.choices.first)
            XCTAssertEqual(try select(.act(.choose(choice.id))), .preview(choice))
            try select(.act(.back))
            XCTAssertNil(session.board?.pending)
            XCTAssertNil(session.board?.delivered)
            XCTAssertEqual(session.board?.page.id, link.destination)
            try select(.act(.choose(choice.id)))
            XCTAssertEqual(try select(.act(.confirm)), .speak(choice))
            try select(.controls)
            XCTAssertEqual(try select(.act(.replay)), .speak(choice))
            try select(.controls)
            try select(.pause)
            let resting = deck().page(0, grid: grid).compactMap { $0?.command }
            XCTAssertEqual(resting, [.resume])
            session.perform(.library, boards: boards, confirm: false)
            session.perform(.act(.back), boards: boards, confirm: false)
            XCTAssertEqual(session.overlay, .paused)
            try select(.resume)
            XCTAssertEqual(session.board?.delivered, choice)
            try select(.controls)
            try select(.act(.clear))
            XCTAssertNil(session.board?.delivered)
            try select(.controls)
            try select(.act(.back))
            XCTAssertEqual(session.board?.page, needs.pages.first)
            try select(.controls)
            try select(.mute)
            XCTAssertFalse(sound)
            try select(.controls)
            try select(.act(.back))
            XCTAssertNil(session.board)
            try select(.open(family.id))
            XCTAssertEqual(session.board?.board.id, family.id)
            XCTAssertNil(session.board?.delivered)
            try select(.controls)
            try select(.closeControls)
            XCTAssertEqual(session.overlay, .none)
        }
    }

    func testBackRestoresEachParentAndCancelsOnlyThePendingChoice() throws {
        let last = BoardPage(title: "Last", choices: [BoardChoice(label: "One"), BoardChoice(label: "Two")])
        let next = BoardChoice(label: "Continue", action: .link, destination: last.id)
        let middle = BoardPage(title: "Middle", choices: [next])
        let start = BoardChoice(label: "Begin", action: .link, destination: middle.id)
        let board = BoardDocument(name: "Trip", pages: [BoardPage(title: "First", choices: [start]), middle, last])
        var session = CommunicationSession()
        @discardableResult
        func run(_ command: SayEyeItem.Command, confirm: Bool = false) -> BoardSession.Feedback {
            session.perform(command, boards: [board], confirm: confirm, count: 4)
        }

        run(.next)
        run(.open(board.id))
        run(.next)
        run(.next)
        run(.act(.choose(start.id)))
        run(.next)
        run(.act(.choose(next.id)))
        run(.act(.choose(last.choices[0].id)))
        run(.next)
        run(.act(.choose(last.choices[1].id)), confirm: true)
        let back = SayEyeItem.back.command
        XCTAssertEqual(run(back), .none)
        XCTAssertNil(session.board?.pending)
        XCTAssertEqual(session.board?.delivered, last.choices[0])
        XCTAssertEqual(session.board?.page, last)
        XCTAssertEqual(session.visibleSlice, 1)
        XCTAssertEqual(run(.act(.confirm)), .none)
        run(back)
        XCTAssertEqual(session.board?.page, middle)
        XCTAssertNil(session.board?.delivered)
        XCTAssertEqual(session.visibleSlice, 1)
        run(back)
        XCTAssertEqual(session.board?.page, board.pages[0])
        XCTAssertEqual(session.visibleSlice, 2)
        run(back)
        XCTAssertNil(session.board)
        XCTAssertEqual(session.visibleSlice, 1)
        run(back)
        XCTAssertNil(session.board)
        XCTAssertEqual(session.visibleSlice, 1)
    }

    func testGazeBackTargetsAndLibraryShortcutAcrossLayouts() throws {
        let boards = try BoardDocument.templates()
        let board = try XCTUnwrap(boards.first { $0.coverSubtitle == "Everyday Needs" })
        let link = try XCTUnwrap(board.pages[0].choices.first { $0.action == .link })
        for grid in SayGrid.allCases {
            var session = CommunicationSession()
            func targets() -> [SayEyeItem] {
                let deck = SayEyeDeck(session: session, boards: boards, captions: false, speak: false)
                let cells = deck.page(0, grid: grid)
                if grid.columns >= 3 && session.board != nil && session.overlay == .none {
                    XCTAssertEqual(cells[grid.rawValue + 1], .back)
                }
                return (0..<deck.pageCount(grid: grid)).flatMap { deck.page($0, grid: grid).compactMap { $0 } }
            }
            XCTAssertFalse(targets().contains(.back))
            session.perform(.open(board.id), boards: boards, confirm: false)
            XCTAssertFalse(targets().contains(.library))
            session.perform(.controls, boards: boards, confirm: false)
            XCTAssertEqual(targets().first, .back)
            XCTAssertFalse(targets().contains(.library))
            session.perform(.closeControls, boards: boards, confirm: false)
            session.perform(.act(.choose(link.id)), boards: boards, confirm: false)
            XCTAssertFalse(targets().contains(.library))
            XCTAssertFalse(targets().contains(.start))
            session.perform(.controls, boards: boards, confirm: false)
            XCTAssertEqual(targets().first, .back)
            let shortcut = try XCTUnwrap(targets().first { $0.command == .library })
            session.perform(shortcut.command, boards: boards, confirm: false)
            XCTAssertNil(session.board)
            XCTAssertEqual(session.overlay, .none)
        }
    }

    func testPreviewBackOnlyClosesAtRootAfterConfirmationIsCancelled() throws {
        let boards = try BoardDocument.templates()
        let board = try XCTUnwrap(boards.first { $0.coverSubtitle == "Everyday Needs" })
        let link = try XCTUnwrap(board.pages[0].choices.first { $0.action == .link })
        var preview = CommunicationSession(initial: board, preview: true)
        let back = SayEyeItem.back.command
        preview.perform(.act(.choose(link.id)), boards: boards, confirm: false)
        XCTAssertEqual(preview.perform(back, boards: boards, confirm: false), .none)
        XCTAssertEqual(preview.board?.page, board.pages.first)
        preview.perform(.act(.choose(board.pages[0].choices[0].id)), boards: boards, confirm: true)
        XCTAssertNotNil(preview.board?.pending)
        XCTAssertEqual(preview.perform(back, boards: boards, confirm: true), .none)
        XCTAssertNil(preview.board?.pending)
        preview.perform(.controls, boards: boards, confirm: false)
        let controls = SayEyeDeck(session: preview, boards: boards, captions: false, speak: false)
        XCTAssertEqual(controls.items.first, .back)
        XCTAssertFalse(controls.items.contains(.library))
        XCTAssertEqual(preview.perform(back, boards: boards, confirm: false), .closePreview)
        XCTAssertEqual(preview.board?.board.id, board.id)
    }

    func testRestorePagesAndDiscardUnconfirmedMessagesWhenInterrupted() throws {
        let boards = try BoardDocument.templates()
        let needs = try XCTUnwrap(boards.first { $0.coverSubtitle == "Everyday Needs" })
        var session = CommunicationSession()
        session.perform(.next, boards: boards, confirm: false, count: 3)
        session.perform(.open(needs.id), boards: boards, confirm: false)
        session.perform(.next, boards: boards, confirm: false, count: 3)
        session.perform(.next, boards: boards, confirm: false, count: 3)
        let link = try XCTUnwrap(needs.pages[0].choices.first { $0.action == .link })
        session.perform(.act(.choose(link.id)), boards: boards, confirm: false)
        XCTAssertEqual(session.slice, 0)
        let id = try XCTUnwrap(session.board?.page.choices.first?.id)
        session.perform(.act(.choose(id)), boards: boards, confirm: true)
        session.interrupt()
        XCTAssertEqual(session.perform(.act(.confirm), boards: boards, confirm: true), .none)
        session.perform(.act(.back), boards: boards, confirm: false)
        XCTAssertEqual(session.slice, 2)
        session.perform(.library, boards: boards, confirm: false)
        XCTAssertEqual(session.slice, 1)
        var preview = CommunicationSession(initial: needs, preview: true)
        preview.perform(.library, boards: boards, confirm: false)
        XCTAssertEqual(preview.board?.board.id, needs.id)
    }

    func testBackFindsOpeningLinkAndCoverAfterSwitchingLayouts() throws {
        let boards = try BoardDocument.templates()
        let board = try XCTUnwrap(boards.first { $0.coverSubtitle == "Everyday Needs" })
        let coverIndex = try XCTUnwrap(boards.firstIndex { $0.id == board.id })
        let linkIndex = try XCTUnwrap(board.pages[0].choices.firstIndex { $0.action == .link })
        let link = board.pages[0].choices[linkIndex]
        for grid in SayGrid.allCases {
            var session = CommunicationSession()
            session.useLayout(.touch(6))
            session.perform(.open(board.id), boards: boards, confirm: false)
            session.perform(.act(.choose(link.id)), boards: boards, confirm: false)
            session.useLayout(.gaze(grid))
            session.perform(.act(.back), boards: boards, confirm: false)
            let parent = SayEyeDeck(session: session, boards: boards, captions: false, speak: false)
            XCTAssertTrue(parent.page(parent.pageIndex, grid: grid).contains { $0?.choice?.id == link.id })
            session.perform(.act(.back), boards: boards, confirm: false)
            let library = SayEyeDeck(session: session, boards: boards, captions: false, speak: false)
            XCTAssertTrue(library.page(library.pageIndex, grid: grid).contains { $0?.command == .open(board.id) })
            session.perform(.open(board.id), boards: boards, confirm: false)
            session.perform(.act(.choose(link.id)), boards: boards, confirm: false)
            session.useLayout(.touch(2))
            session.perform(.act(.back), boards: boards, confirm: false)
            XCTAssertEqual(session.slice, linkIndex / 2)
            session.perform(.act(.back), boards: boards, confirm: false)
            XCTAssertEqual(session.slice, coverIndex / 2)
        }
    }

    func testBackRestoresTheConfirmedLinkEvenWhenSeveralLeadToTheSamePage() throws {
        let child = BoardPage(title: "Child", choices: [BoardChoice(label: "Done")])
        let links = (0..<5).map { BoardChoice(label: "Choice \($0)", action: .messageAndLink, destination: child.id) }
        let board = BoardDocument(name: "Trip", pages: [BoardPage(title: "First", choices: links), child])
        var session = CommunicationSession(initial: board)
        session.useLayout(.touch(6))
        session.perform(.act(.choose(links[4].id)), boards: [board], confirm: true)
        session.perform(.act(.confirm), boards: [board], confirm: true)
        session.useLayout(.gaze(.classic))
        session.perform(.act(.back), boards: [board], confirm: true)
        XCTAssertEqual(session.slice, 2)
    }

    func testChangingLayoutsDoesNotLoseLinkedPageOrRestoreAnInvalidSlice() throws {
        let boards = try BoardDocument.templates()
        let needs = try XCTUnwrap(boards.first { $0.coverSubtitle == "Everyday Needs" })
        let link = try XCTUnwrap(needs.pages[0].choices.first { $0.action == .link })
        var session = CommunicationSession(initial: needs)
        session.perform(.next, boards: boards, confirm: false, count: 3)
        session.perform(.act(.choose(link.id)), boards: boards, confirm: false)
        session.useLayout(.touch(6))
        XCTAssertEqual(session.board?.page.id, link.destination)
        session.perform(.next, boards: boards, confirm: false, count: 3)
        session.perform(.act(.back), boards: boards, confirm: false)
        XCTAssertEqual(session.board?.page.id, needs.pages[0].id)
        XCTAssertEqual(session.slice, 0)
    }

    func testConfirmCancelAndReplayDoNotNavigateUntilCommit() throws {
        let board = try XCTUnwrap(BoardDocument.templates().first { $0.coverSubtitle == "Pain & Discomfort" })
        var session = BoardSession(board: board)
        let choice = session.page.choices[0]
        XCTAssertEqual(session.perform(.choose(choice.id), confirm: true), .preview(choice))
        XCTAssertEqual(session.perform(.replay, confirm: true), .preview(choice))
        XCTAssertNil(session.delivered)
        XCTAssertEqual(session.path, [0])
        var review = CommunicationSession(initial: board)
        review.perform(.act(.choose(choice.id)), boards: [board], confirm: true)
        let deck = SayEyeDeck(session: review, boards: [board], captions: true, speak: false)
        for grid in SayGrid.allCases {
            XCTAssertEqual(deck.page(0, grid: grid).compactMap { $0?.command }, [.act(.back), .act(.confirm)])
        }
        session.perform(.cancel, confirm: true)
        XCTAssertEqual(session.perform(.confirm, confirm: true), .none)
        XCTAssertNil(session.delivered)
        session.perform(.choose(choice.id), confirm: true)
        XCTAssertEqual(session.perform(.confirm, confirm: true), .speak(choice))
        XCTAssertEqual(session.page.id, choice.destination)
        XCTAssertEqual(session.perform(.replay, confirm: true), .speak(choice))
        XCTAssertEqual(session.perform(.confirm, confirm: true), .none)
        session.perform(.back, confirm: true)
        XCTAssertEqual(session.path, [0])
        XCTAssertNil(session.delivered)
    }

    func testLegacyPresentationSurvivesReopeningAndCopying() throws {
        // A v1 library written before color and text-first pages existed.
        let json = """
        {"version":1,"name":"Original","symbol":"heart.fill","id":"\(UUID())","pages":[{
          "id":"\(UUID())","title":"Home","prompt":"","picturesOnly":false,"choices":[{
            "id":"\(UUID())","label":"Home","caption":"","message":"","action":"message","symbol":"house.fill"
          }]
        }]}
        """
        for picturesOnly in [false, true] {
            let bytes = Data(json.replacingOccurrences(of: "false", with: String(picturesOnly)).utf8)
            let original = try BoardDocument.decode(bytes)
            let saved = try BoardDocument.decode(original.copy(named: "Copy").encoded())
            XCTAssertTrue(saved.illustratedCover)
            XCTAssertEqual(saved.pages[0].presentation, picturesOnly ? .picture : .textAndPicture)
            XCTAssertEqual(SayEyeItem(cover: saved).presentation, .textAndPicture)
            XCTAssertEqual(SayEyeItem(cover: saved).color, .white)
            XCTAssertNil(saved.pages[0].choices[0].color)
        }
    }

    private func legacyStarters() throws -> [BoardDocument] {
        // These fields were absent from the original six version 1 files.
        var originals = try BoardDocument.templates()
        for i in originals.indices {
            originals[i].name = try XCTUnwrap(originals[i].coverSubtitle)
            originals[i].coverColor = nil
            originals[i].coverSubtitle = nil
            originals[i].showCoverArt = nil
            for j in originals[i].pages.indices {
                originals[i].pages[j].textOnly = nil
                for k in originals[i].pages[j].choices.indices {
                    originals[i].pages[j].choices[k].color = nil
                }
            }
        }
        return originals
    }

    func testMyanmarScriptDetection() {
        for text in ["မြန်မာ", "Text · နားထောင်ပါ။", "\u{A9E0}", "\u{AA60}", "\u{116D0}"] {
            XCTAssertTrue(text.containsMyanmar)
        }
        XCTAssertFalse("Family & Comfort".containsMyanmar)
        XCTAssertFalse("".containsMyanmar)
    }

    func testBurmeseFirstCoversForNewAndPreviouslyStyledBoards() throws {
        let boards = try BoardDocument.templates()
        let english = ["Yes or No", "Everyday Needs", "Pain & Discomfort", "Family & Comfort",
                       "Guided Conversation", "Picture Board"]
        let burmese = ["ဟုတ် / မဟုတ်", "နေ့စဉ် လိုအပ်တာများ", "နာတဲ့နေရာ", "မိသားစု", "အဆင်ပြေလား။", "ပုံကတ်များ"]
        let library = SayEyeDeck(session: CommunicationSession(), boards: boards, captions: false, speak: false)
        XCTAssertEqual(library.items.map(\.title), burmese)
        XCTAssertEqual(library.items.compactMap(\.subtitle), english)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        var previous = boards
        for i in previous.indices {
            previous[i].name = english[i]
            previous[i].coverSubtitle = english[i] == "Picture Board" ? nil : burmese[i]
        }
        _ = try store.load(phrases: [], templates: previous)
        XCTAssertEqual(try store.load(phrases: []).boards, boards)
        previous[0].name = "My answers"
        previous[1].coverSubtitle = "Custom subtitle"
        previous[2].coverSubtitle = nil
        let copy = previous[3].copy(named: previous[3].name)
        for board in Array(previous.prefix(3)) + [copy] { try store.save(board) }
        let loaded = try store.load(phrases: []).boards
        XCTAssertTrue(loaded.contains(copy))
        for board in previous.prefix(3) { XCTAssertTrue(loaded.contains(board)) }
        for board in boards.suffix(3) { try store.save(board) }
        XCTAssertEqual(try store.load(phrases: []).boards, loaded)
    }

    func testOriginalStartersAdoptNewDesignWithoutWritingOnLaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        let originals = try legacyStarters()
        _ = try store.load(phrases: [], templates: originals)
        let current = try BoardDocument.templates()
        let upgraded = try store.load(phrases: [])
        XCTAssertEqual(upgraded.boards, current)
        XCTAssertEqual(upgraded.unreadable, 0)
        for old in originals {
            let file = directory.appendingPathComponent(old.id.uuidString).appendingPathExtension("careboard")
            XCTAssertEqual(try Data(contentsOf: file), try old.encoded())
        }
        for board in upgraded.boards {
            XCTAssertEqual(try BoardDocument.decode(board.encoded()), board)
            try store.save(board)
        }
        XCTAssertEqual(try store.load(phrases: []).boards, current)
    }

    func testStarterAppearanceFollowsIDsAndPreservesEdits() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        let old = try store.load(phrases: ["Personal"], templates: legacyStarters()).boards
        var board = try XCTUnwrap(old.first { $0.name == "Everyday Needs" })
        board.name = "My morning"
        board.symbol = "star.fill"
        board.pages[0].prompt = "Ready?"
        board.pages[0].choices[0].recording = Data([1, 2])
        board.pages[0].choices[1].label = "Thank you"
        board.pages[0].choices[1].message = "Thanks for visiting."
        board.pages[0].choices[1].caption = "Thanks"
        board.pages[0].choices[3].color = .white
        board.pages[0].choices.remove(at: 2)
        board.pages[0].choices.swapAt(0, 2)
        let extra = BoardPage(title: "Mine", textOnly: nil, choices: [BoardChoice(label: "Custom")])
        board.pages[0].choices.append(BoardChoice(label: "Go", action: .link, destination: extra.id))
        board.pages.append(extra)
        board.pages[1].choices[0].photo = Data([3, 4])
        board.pages[2].choices[0].symbol = "sun.max.fill"
        board.pages[3].picturesOnly = true
        board.pages.swapAt(1, 3)
        try store.save(board)
        let duplicate = board.copy(named: "Everyday Needs")
        try store.save(duplicate)
        let deleted = try XCTUnwrap(old.first { $0.name == "Yes or No" })
        try store.delete(deleted)

        let loaded = try store.load(phrases: []).boards
        XCTAssertTrue(loaded.contains(duplicate))
        XCTAssertTrue(loaded.contains(try XCTUnwrap(old.first { $0.name == "My phrases" })))
        XCTAssertFalse(loaded.contains { $0.id == deleted.id })
        let updated = try XCTUnwrap(loaded.first { $0.id == board.id })
        XCTAssertEqual(updated.pages.map(\.id), board.pages.map(\.id))
        XCTAssertEqual(updated.pages.map(\.presentation), [.text, .picture, .textAndPicture, .textAndPicture, .textAndPicture])
        XCTAssertTrue(updated.illustratedCover)
        XCTAssertNil(updated.coverSubtitle)
        XCTAssertEqual(updated.pages[0].choices.map(\.color), [.white, nil, .lavender, .iris, .iris, nil])
        XCTAssertEqual(updated.pages.last, extra)
        var content = updated
        content.showCoverArt = nil
        content.coverColor = nil
        for i in content.pages.indices {
            content.pages[i].textOnly = board.pages[i].textOnly
            for j in content.pages[i].choices.indices {
                content.pages[i].choices[j].color = board.pages[i].choices[j].color
            }
        }
        XCTAssertEqual(content, board)
    }

    func testMissingLibraryMarkerDoesNotOverwriteOrReseedBoards() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        var restored = try XCTUnwrap(legacyStarters().first)
        restored.pages[0].choices[0].message = "My own answer"
        try store.save(restored)
        let result = try store.load(phrases: [])
        XCTAssertEqual(result.boards.count, 1)
        let board = try XCTUnwrap(result.boards.first)
        XCTAssertEqual(board.pages[0].presentation, .text)
        XCTAssertEqual(board.pages[0].choices[0].output, "My own answer")
        XCTAssertNil(board.pages[0].choices[0].color)
        let file = directory.appendingPathComponent(board.id.uuidString).appendingPathExtension("careboard")
        XCTAssertEqual(try BoardDocument.read(file), restored)
        try store.delete(board)
        XCTAssertTrue(try store.load(phrases: []).boards.isEmpty)
    }

    func testSavedAppearanceOverridesSurviveRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        _ = try store.load(phrases: [], templates: legacyStarters())
        var board = try XCTUnwrap(store.load(phrases: []).boards.first)
        board.showCoverArt = true
        board.coverColor = .dustyRose
        board.coverSubtitle = nil
        board.pages[0].presentation = .textAndPicture
        board.pages[0].choices[0].color = .white
        try store.save(board)
        XCTAssertEqual(try store.load(phrases: []).boards.first, board)
    }

    func testAppearanceRoundTripsWithoutChangingChoicesOrMedia() throws {
        var board = BoardDocument(name: "Home")
        XCTAssertFalse(board.illustratedCover)
        XCTAssertEqual(board.pages[0].presentation, .text)
        board.coverSubtitle = "Everyday choices"
        board.coverColor = .lavender
        board.pages[0].choices = CardColor.allCases.map {
            BoardChoice(label: $0.rawValue, photo: Data([1, 2]), recording: Data([3, 4]), color: $0)
        }
        for style in CardPresentation.allCases {
            board.pages[0].presentation = style
            let saved = try BoardDocument.decode(board.encoded())
            XCTAssertEqual(saved, board)
            XCTAssertEqual(saved.pages[0].picturesOnly, style == .picture)
            let library = SayEyeDeck(session: CommunicationSession(), boards: [saved], captions: false, speak: false)
            XCTAssertEqual(library.items.first?.subtitle, board.coverSubtitle)
            XCTAssertEqual(library.items.first?.color, .lavender)
            XCTAssertEqual(library.items.first?.presentation, .text)
            let deck = SayEyeDeck(session: CommunicationSession(initial: saved), boards: [saved], captions: true, speak: false)
            XCTAssertEqual(deck.items.map(\.color), CardColor.allCases)
            XCTAssertEqual(deck.items.compactMap(\.choice), board.pages[0].choices)
            XCTAssertTrue(deck.items.allSatisfy { $0.presentation == style })
        }
        let data = try board.encoded()
        let invalid = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "lavender", with: "amber")
        XCTAssertThrowsError(try BoardDocument.decode(Data(invalid.utf8)))
        board.coverSubtitle = String(repeating: "a", count: 121)
        XCTAssertThrowsError(try board.encoded())
    }

    func testStarterCardStylesAndLinkFeedback() throws {
        let boards = try BoardDocument.templates()
        let needs = try XCTUnwrap(boards.first { $0.coverSubtitle == "Everyday Needs" })
        var session = CommunicationSession(initial: needs)
        func current() -> SayEyeDeck {
            SayEyeDeck(session: session, boards: boards, captions: true, speak: false)
        }
        let items = current().items
        XCTAssertEqual(items.map(\.color), [.lavender, .dustyRose, .dustyRose, .mistBlue, .iris, .iris])
        XCTAssertTrue(items.allSatisfy { $0.presentation == .text })
        session.perform(items[0].command, boards: boards, confirm: true)
        XCTAssertNil(current().selected)
        session.perform(.act(.confirm), boards: boards, confirm: true)
        XCTAssertEqual(current().selected, items[0].choice?.id)
        session.perform(items[4].command, boards: boards, confirm: true)
        XCTAssertNil(current().selected)
        XCTAssertEqual(session.board?.page.id, items[4].choice?.destination)
        XCTAssertEqual(boards.first { $0.coverSubtitle == "Pain & Discomfort" }?.pages.first?.presentation, .textAndPicture)
        XCTAssertEqual(boards.first { $0.coverSubtitle == "Picture Board" }?.pages.first?.presentation, .picture)
    }

    func testRejectMalformedBoardAndAllowCycles() throws {
        var board = BoardDocument(name: "Test")
        XCTAssertThrowsError(try board.validate())
        board.pages[0].choices = [BoardChoice(label: "Message")]
        board.pages.append(BoardPage(title: "Follow up", choices: [
            BoardChoice(label: "Again", action: .link, destination: board.pages[0].id)
        ]))
        XCTAssertThrowsError(try board.validate())
        board.pages[0].choices = [BoardChoice(label: "Continue", action: .link, destination: board.pages[1].id)]
        try board.validate()
        var session = BoardSession(board: board)
        for _ in 0..<100 {
            XCTAssertEqual(session.perform(.choose(session.page.choices[0].id), confirm: true), .none)
        }
        XCTAssertEqual(session.path, [0])
        board.pages[0].choices[0].destination = UUID()
        XCTAssertThrowsError(try board.validate())
        board.pages[0].choices[0].destination = board.pages[1].id
        board.pages[0].choices.append(board.pages[0].choices[0])
        XCTAssertThrowsError(try board.validate())
        board.pages[0].choices.removeLast()
        board.version = 99
        XCTAssertThrowsError(try board.validate())
    }

    func testSilentLinkAndStaleSelections() throws {
        let next = BoardPage(title: "Next", choices: [BoardChoice(label: "Short", message: "Full message")])
        let link = BoardChoice(label: "Next", action: .link, destination: next.id)
        let board = BoardDocument(name: "New", pages: [BoardPage(title: "Start", choices: [link]), next])
        try board.validate()
        var session = BoardSession(board: board)
        XCTAssertEqual(session.perform(.choose(link.id), confirm: true), .none)
        XCTAssertEqual(session.page, next)
        XCTAssertNil(session.pending)
        XCTAssertNil(session.delivered)
        XCTAssertEqual(session.perform(.choose(link.id), confirm: false), .none)
        let reply = next.choices[0]
        XCTAssertEqual(session.perform(.choose(reply.id), confirm: false), .speak(reply))
        XCTAssertEqual(session.delivered?.output, "Full message")
        session.perform(.clear, confirm: false)
        XCTAssertEqual(session.perform(.replay, confirm: false), .none)
        session.perform(.home, confirm: false)
        XCTAssertEqual(session.path, [0])
    }

    func testImportBoundsAndLongPersonalPhrases() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        let phrase = String(repeating: "Long phrase ", count: 100)
        let initial = try store.load(phrases: [phrase])
        let saved = try store.load(phrases: [])
        XCTAssertEqual(initial.boards, saved.boards)
        XCTAssertEqual(saved.boards.first?.pages.first?.choices.first?.output, phrase)
        XCTAssertThrowsError(try BoardDocument.decode(Data("{}".utf8)))
        XCTAssertThrowsError(try BoardDocument.decode(Data(count: BoardDocument.limit + 1)))
        var large = initial.boards[0]
        large.pages[0].choices[0].photo = Data(count: 1_000_001)
        XCTAssertThrowsError(try large.encoded())
    }

    func testLibraryMigrationMediaRoundTripAndDeletion() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        let initial = try store.load(phrases: ["Hello", "မင်္ဂလာပါ"])
        XCTAssertEqual(initial.boards.count, 7)
        let personal = try XCTUnwrap(initial.boards.first { $0.name == "My phrases" })
        XCTAssertEqual(personal.pages[0].choices.map(\.label), ["Hello", "မင်္ဂလာပါ"])
        var copy = personal.copy(named: "Copy")
        copy.pages[0].choices[0].recording = Data([1, 2, 3])
        copy.pages[0].choices[0].photo = Data([7, 8])
        try store.save(copy)
        XCTAssertNotEqual(copy.id, personal.id)
        let reloaded = try store.load(phrases: ["Ignored"])
        XCTAssertEqual(reloaded.boards.first { $0.id == copy.id }, copy)
        var bad = copy
        bad.pages = []
        XCTAssertThrowsError(try store.save(bad))
        XCTAssertTrue(try store.load(phrases: []).boards.contains(copy))
        for board in reloaded.boards { try store.delete(board) }
        try Data("bad".utf8).write(to: directory.appendingPathComponent("invalid.careboard"))
        let final = try store.load(phrases: ["Ignored"])
        XCTAssertEqual(final.unreadable, 1)
        XCTAssertTrue(final.boards.isEmpty)
    }

    func testFixedPhrasesHaveMatchingOfflineAudio() throws {
        #if SWIFT_PACKAGE
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("App/MSayAudio")
        #else
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "MSayAudio", withExtension: nil))
        #endif
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".m4a") }
        XCTAssertEqual(files.count, SayPage.phrases.count)
        for phrase in SayPage.phrases {
            XCTAssertNotNil(SayCaption.english[phrase], phrase)
            #if canImport(CryptoKit)
            let key = SHA256.hash(data: Data(phrase.utf8)).map { String(format: "%02x", $0) }.joined()
            #else
            let hash = Process()
            hash.executableURL = URL(fileURLWithPath: "/usr/bin/sha256sum")
            let input = Pipe(), output = Pipe()
            hash.standardInput = input
            hash.standardOutput = output
            try hash.run()
            try input.fileHandleForWriting.write(contentsOf: Data(phrase.utf8))
            try input.fileHandleForWriting.close()
            hash.waitUntilExit()
            let key = String(decoding: output.fileHandleForReading.readDataToEndOfFile().prefix(64), as: UTF8.self)
            #endif
            let file = folder.appendingPathComponent(key + ".m4a")
            let audio = try Data(contentsOf: file)
            XCTAssertEqual(String(decoding: audio.dropFirst(4).prefix(4), as: UTF8.self), "ftyp", phrase)
        }
    }

    #if !SWIFT_PACKAGE
    @MainActor func testMyanmarReadoutSpacingScalesWithDynamicType() {
        @MainActor func extraHeight(_ text: String, at size: DynamicTypeSize) -> CGFloat {
            let label = Text(verbatim: text).font(.title.bold()).fixedSize(horizontal: false, vertical: true)
            let plain = UIHostingController(rootView: label.dynamicTypeSize(size))
            let spaced = UIHostingController(rootView: label.burmeseLineSpacing(text, relativeTo: .title)
                .dynamicTypeSize(size))
            let proposal = CGSize(width: 240, height: 2000)
            return spaced.sizeThatFits(in: proposal).height - plain.sizeThatFits(in: proposal).height
        }
        let line = "ကျော အရမ်းနာတယ်"
        let lines = line + "\n" + line
        let single = extraHeight(line, at: .large)
        let wrapped = extraHeight(lines, at: .large)
        XCTAssertGreaterThan(single, 0)
        XCTAssertGreaterThan(wrapped, single)
        XCTAssertGreaterThan(extraHeight(lines, at: .accessibility1), wrapped)
        XCTAssertEqual(extraHeight("Everyday\nNeeds", at: .large), 0, accuracy: 1)
    }

    func testStandaloneVoiceResources() throws {
        XCTAssertEqual(Set(VoicePack.catalog.map(\.id)), Set(ReadingVoice.allCases))
        for voice in ReadingVoice.allCases {
            XCTAssertNotNil(Bundle.main.url(forResource: voice.id, withExtension: "m4a", subdirectory: "voices"))
        }
        for path in ["nara/frontend.js", "nara/pack/rules.json", "nara/pack/english.js",
                     "BurmeseNextWords.tsv", "BurmeseRanked.txt"] {
            let file = try XCTUnwrap(Bundle.main.resourceURL).appending(path: path)
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), path)
        }
    }

    @MainActor func testOfflineVoicePack() async throws {
        let archive = URL.documentsDirectory.appending(path: "nara-htet-myat-mixed.zip")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: archive.path), "Optional Htet Myat test pack absent")
        let pack = try XCTUnwrap(ReadingVoice.htetMyat.pack)
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try pack.install(archive: archive, in: root)
        XCTAssertTrue(pack.ready(in: root))
        let renderer = NativeSpeechRenderer(folder: pack.folder(in: root))
        defer { renderer.close() }
        let result = try await renderer.next("မင်္ဂလာပါ", wide: false)
        let window = try XCTUnwrap(result)
        XCTAssertGreaterThan(window.pcm.count, 2400)
        XCTAssertTrue(window.pcm.contains { $0 != 0 })
    }
    #endif
}
