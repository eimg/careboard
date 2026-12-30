import Foundation

enum SpeechText {
    /// Burmese spelling units for limits and model boundaries only. The editor
    /// still needs its own cursor offsets and the exact, unmodified source.
    struct Units: Sequence, IteratorProtocol {
        private var rest: Substring

        init(_ text: Substring) { rest = text }

        private func isBase(_ scalar: Unicode.Scalar) -> Bool {
            switch scalar.value {
            case 0x1000...0x102A, 0x103F, 0x1050...0x1055, 0x105A...0x105D, 0x1061, 0x1065...0x1066,
                 0x106E...0x1070, 0x1075...0x1081, 0x108E, 0xA9E0...0xA9E4, 0xAA60...0xAA6F: return true
            default: return false
            }
        }

        mutating func next() -> Substring? {
            guard let first = rest.first else { return nil }
            let start = rest.startIndex
            var end = rest.index(after: start)
            if isBase(first.unicodeScalars.first!) {
                var previous = first
                while end < rest.endIndex {
                    let next = rest[end]
                    let scalar = next.unicodeScalars.first!
                    if isBase(scalar) {
                        // A virama joins the next base. A killed final belongs
                        // to the preceding base, but kinzi starts the next stack.
                        let marks = next.unicodeScalars.dropFirst().drop(while: { $0.value == 0x1037 })
                        let final = marks.first?.value == 0x103A && marks.dropFirst().first?.value != 0x1039
                        guard final || previous.unicodeScalars.last?.value == 0x1039 else { break }
                    } else if !(0x102B...0x103E).contains(scalar.value) {
                        break
                    }
                    previous = next
                    end = rest.index(after: end)
                }
            }
            let unit = rest[start..<end]
            rest = rest[end...]
            return unit
        }
    }

    /// Return the same bounded count for preview and validation. Never slice a stack.
    static func writtenCount(_ text: String, limit: Int = 2000,
                             byteLimit: Int = 32768) -> Int? {
        guard text.utf8.count <= byteLimit else { return nil }
        var count = 0
        for unit in Units(text[...]) {
            // Even a single pathological combining sequence must fit one section.
            guard unit.utf8.count <= 32768 else { return nil }
            count += 1
            if count > limit { return nil }
        }
        return count
    }

    static func oversized(_ text: String) -> Bool { writtenCount(text) == nil }
}

extension SpeechText {
    /// Prefer sentence/word boundaries. Never split a stacked Burmese spelling unit.
    static func sections(_ text: String, limit: Int, forSpeech: Bool = false) throws -> [String] {
        var result: [String] = []
        // Let the speech frontend distinguish soft wraps from paragraph breaks.
        for line in forSpeech ? [text[...]] : text.split(whereSeparator: \.isNewline) {
            var rest = line
            while !rest.isEmpty {
                var end = rest.startIndex
                var preferred: String.Index?
                var sentence: String.Index?
                var bytes = 0
                for (index, unit) in Units(rest).enumerated() {
                    bytes += unit.utf8.count
                    if index == limit || bytes > 32768 { break }
                    end = unit.endIndex
                    if index >= limit / 2 || (forSpeech && bytes >= 32768 / 2),
                       let last = unit.last {
                        if last.isWhitespace || "။၊.!?".contains(last) { preferred = end }
                        if forSpeech && ("။!?。！？".contains(last) ||
                            (last == "." && end < rest.endIndex && rest[end].isWhitespace)) {
                            sentence = end
                        }
                    }
                }
                guard end > rest.startIndex else { throw CocoaError(.fileReadTooLarge) }
                if end < rest.endIndex { end = sentence ?? preferred ?? end }
                let slice = rest[..<end]
                if forSpeech {
                    result.append(String(slice))
                } else {
                    let part = slice.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !part.isEmpty { result.append(part) }
                }
                rest = rest[end...]
            }
        }
        return result
    }
}
