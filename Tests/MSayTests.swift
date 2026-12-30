import CryptoKit
import XCTest
#if SWIFT_PACKAGE
@testable import CareBoardCore
#else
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

    func testEyePagesReachSameChoicesIncludingSpellingAndConfirmClear() throws {
        for grid in SayGrid.allCases {
            var session = SaySession()
            let personal = ["စမ်းသပ်"]
            for page in [SayPage.answers, .home, .pain, .personal, .write, .topic(.drink), .letters, .group(3)] {
                session.apply(.home)
                if page != .home { session.apply(.open(page)) }
                let deck = SayEyeDeck(session: session, personal: personal, boards: false, pending: nil, speak: false)
                let pages = (0..<deck.pageCount(grid: grid)).map { deck.page($0, grid: grid) }
                let commands = pages.flatMap { $0 }.compactMap { $0?.command }
                let root = [SayPage.home, .answers, .personal, .write].contains(page)
                let back: SayEyeItem.Command = root ? .boards : .select(.back)
                XCTAssertTrue(pages.prefix(3).flatMap { $0 }.contains { $0?.command == back })
                if grid == .classic {
                    XCTAssertEqual(pages[0][2]?.command, back)
                    for visible in pages.dropFirst() { XCTAssertEqual(visible[2]?.command, .previous) }
                }
                for choice in page.choices(draft: "", personal: personal) {
                    XCTAssertTrue(commands.contains(.select(choice.action)), choice.title)
                }
                for items in pages where pages.count > 1 {
                    XCTAssertEqual(items.last??.command, .next)
                    XCTAssertEqual(items.count, grid.count)
                }
            }
            let confirm = SayEyeDeck(session: session, personal: [], boards: false, pending: .clear, speak: true)
            XCTAssertEqual(confirm.page(0, grid: grid).compactMap { $0?.command }, [.cancel, .confirm(.clear)])
            let menu = SayEyeDeck(session: session, personal: personal, boards: true, pending: nil, speak: true)
            let commands = (0..<menu.pageCount(grid: grid)).flatMap { menu.page($0, grid: grid) }.compactMap { $0?.command }
            for item in menu.items { XCTAssertTrue(commands.contains(item.command)) }
            session.apply(.home)
            session.apply(.open(.pain))
            session.apply(.say(SaySite.allCases[0].message))
            let message = SayEyeDeck(session: session, personal: [], boards: false, pending: nil, speak: true)
            let actions = (0..<message.pageCount(grid: grid)).flatMap { message.page($0, grid: grid) }
                .compactMap { $0?.command }
            XCTAssertTrue(actions.contains(.select(try XCTUnwrap(session.followUp).action)))
            XCTAssertTrue(actions.contains(.replay))
            XCTAssertTrue(actions.contains(.select(.backToChoices)))
            XCTAssertTrue(actions.contains(.boards))
        }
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
            let key = SHA256.hash(data: Data(phrase.utf8)).map { String(format: "%02x", $0) }.joined()
            let file = folder.appendingPathComponent(key + ".m4a")
            let audio = try Data(contentsOf: file)
            XCTAssertEqual(String(decoding: audio.dropFirst(4).prefix(4), as: UTF8.self), "ftyp", phrase)
        }
    }

    #if !SWIFT_PACKAGE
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
