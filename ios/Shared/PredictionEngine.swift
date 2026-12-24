import Foundation

/// Lightweight 4,770-word offline predictive text & autocorrect engine (~400 KB RAM)
/// safe for strict iOS keyboard extension memory limits.
final class PredictionEngine {
    private let words: [String]
    private let rankByWord: [String: Int]
    private let byPrefix2: [String: [Int]]
    private let byFirstAndLen: [String: [Int]]

    private static let contractions: [String: String] = [
        "im": "I'm",
        "ive": "I've",
        "ill": "I'll",
        "id": "I'd",
        "dont": "don't",
        "cant": "can't",
        "wont": "won't",
        "isnt": "isn't",
        "arent": "aren't",
        "wasnt": "wasn't",
        "werent": "weren't",
        "didnt": "didn't",
        "doesnt": "doesn't",
        "havent": "haven't",
        "hasnt": "hasn't",
        "hadnt": "hadn't",
        "wouldnt": "wouldn't",
        "couldnt": "couldn't",
        "shouldnt": "shouldn't",
        "youre": "you're",
        "youve": "you've",
        "youll": "you'll",
        "theyre": "they're",
        "theyve": "they've",
        "theyll": "they'll",
        "were": "were",
        "weve": "we've",
        "thats": "that's",
        "whats": "what's",
        "heres": "here's",
        "theres": "there's",
        "wheres": "where's",
        "its": "its",
        "lets": "let's",
        "i": "I",
    ]

    private static let defaultStarters = ["The", "I", "Hello"]

    private static let nextWordHints: [String: [String]] = [
        "i": ["am", "have", "think"],
        "i'm": ["going", "not", "sure"],
        "the": ["best", "first", "same"],
        "to": ["be", "the", "get"],
        "in": ["the", "a", "my"],
        "on": ["the", "my", "a"],
        "for": ["the", "you", "me"],
        "of": ["the", "course", "all"],
        "is": ["a", "the", "not"],
        "it": ["is", "was", "will"],
        "you": ["are", "can", "have"],
        "we": ["are", "can", "have"],
        "thank": ["you", "god", "heavens"],
        "thanks": ["for", "a", "so"],
        "good": ["morning", "night", "idea"],
        "how": ["are", "to", "about"],
        "what": ["is", "are", "do"],
        "see": ["you", "the", "what"],
        "let": ["me", "us", "know"],
    ]

    init() {
        var loaded: [String] = []
        var ranks: [String: Int] = [:]
        var prefixBuckets: [String: [Int]] = [:]
        var lenBuckets: [String: [Int]] = [:]

        if let url = Bundle.main.url(forResource: "en_common", withExtension: "txt"),
           let content = try? String(contentsOf: url, encoding: .utf8) {
            let lines = content.components(separatedBy: .newlines)
            loaded.reserveCapacity(lines.count)
            ranks.reserveCapacity(lines.count)
            for raw in lines {
                let w = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !w.isEmpty else { continue }
                let lower = w.lowercased()
                guard ranks[lower] == nil else { continue }
                let idx = loaded.count
                loaded.append(w)
                ranks[lower] = idx
                if lower.count >= 2 {
                    let p2 = String(lower.prefix(2))
                    prefixBuckets[p2, default: []].append(idx)
                }
                if let first = lower.first {
                    let key = "\(first)_\(lower.count)"
                    lenBuckets[key, default: []].append(idx)
                }
            }
        }

        self.words = loaded
        self.rankByWord = ranks
        self.byPrefix2 = prefixBuckets
        self.byFirstAndLen = lenBuckets
    }

    func currentWord(in beforeCursor: String) -> String {
        var chars: [Character] = []
        for ch in beforeCursor.reversed() {
            if ch.isLetter || ch == "'" || ch == "\u{2019}" {
                chars.append(ch)
            } else {
                break
            }
        }
        return String(chars.reversed())
    }

    func suggestions(beforeCursor: String, shouldCapitalize: Bool) -> [String] {
        let token = currentWord(in: beforeCursor)
        if token.isEmpty {
            let trimmed = beforeCursor.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                return Self.defaultStarters
            }
            let lastWord = currentWord(in: trimmed).lowercased()
            if let hints = Self.nextWordHints[lastWord] {
                return hints.map { shouldCapitalize ? capitalized($0) : $0 }
            }
            return ["the", "and", "to"].map { shouldCapitalize ? capitalized($0) : $0 }
        }

        let lower = token.lowercased()
        let preserveAllCaps = token.count > 1 && token == token.uppercased()
        let preserveFirstCap = token.first?.isUppercase == true

        var results: [String] = []
        func appendUnique(_ candidate: String) {
            let formatted = format(candidate, allCaps: preserveAllCaps, firstCap: preserveFirstCap)
            if !results.contains(where: { $0.lowercased() == formatted.lowercased() }) {
                results.append(formatted)
            }
        }

        if let contraction = Self.contractions[lower], contraction.lowercased() != lower {
            appendUnique(contraction)
        }

        if lower.count == 1 {
            for w in words {
                if w.lowercased().hasPrefix(lower) {
                    appendUnique(w)
                    if results.count >= 3 { break }
                }
            }
        } else {
            let p2 = String(lower.prefix(2))
            if let bucket = byPrefix2[p2] {
                for idx in bucket {
                    let w = words[idx]
                    if w.lowercased().hasPrefix(lower) {
                        appendUnique(w)
                        if results.count >= 3 { break }
                    }
                }
            }
        }

        if results.count < 3, lower.count >= 3 {
            if let corrected = bestCorrection(for: lower) {
                appendUnique(corrected)
            }
        }

        if !results.contains(where: { $0.lowercased() == lower }) {
            if results.count >= 3 {
                results[2] = token
            } else {
                results.insert(token, at: 0)
            }
        }

        while results.count < 3 {
            results.append("")
        }
        return Array(results.prefix(3))
    }

    func autocorrectWord(_ token: String) -> String? {
        guard token.count >= 2 else { return nil }
        guard token.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "\u{2019}" }) else { return nil }
        let lower = token.lowercased()
        let allCaps = token.count > 1 && token == token.uppercased()
        let firstCap = token.first?.isUppercase == true

        if let contraction = Self.contractions[lower], contraction != token {
            if lower == "i" { return "I" }
            if contraction.contains("'") {
                return format(contraction, allCaps: allCaps, firstCap: firstCap)
            }
        }

        // Skip correction if already a valid dictionary word
        if rankByWord[lower] != nil {
            return nil
        }

        // Don't autocorrect intentional ALL-CAPS acronyms
        if allCaps && token.count <= 4 {
            return nil
        }

        guard let match = bestCorrection(for: lower) else { return nil }
        return format(match, allCaps: allCaps, firstCap: firstCap)
    }

    private func bestCorrection(for lower: String) -> String? {
        guard let first = lower.first else { return nil }
        let len = lower.count
        var bestWord: String?
        var bestScore = Int.max

        for candidateLen in max(2, len - 1)...(len + 1) {
            guard let indices = byFirstAndLen["\(first)_\(candidateLen)"] else { continue }
            for idx in indices {
                let candidate = words[idx]
                let candLower = candidate.lowercased()
                let dist = editDistance1orTranspose(lower, candLower)
                if dist <= 1 {
                    let score = dist * 10000 + idx
                    if score < bestScore {
                        bestScore = score
                        bestWord = candidate
                    }
                }
            }
        }
        return bestWord
    }

    /// Returns 0 for exact, 1 for single edit/adjacent transposition, or 2 otherwise.
    private func editDistance1orTranspose(_ a: String, _ b: String) -> Int {
        if a == b { return 0 }
        let ac = Array(a)
        let bc = Array(b)
        let an = ac.count
        let bn = bc.count
        if abs(an - bn) > 1 { return 2 }

        if an == bn {
            var diffs: [Int] = []
            for i in 0..<an where ac[i] != bc[i] {
                diffs.append(i)
                if diffs.count > 2 { return 2 }
            }
            if diffs.count == 1 { return 1 }
            if diffs.count == 2 {
                let i = diffs[0], j = diffs[1]
                if j == i + 1 && ac[i] == bc[j] && ac[j] == bc[i] {
                    return 1
                }
            }
            return 2
        }

        // Insertion / deletion of 1 char
        let shorter = an < bn ? ac : bc
        let longer = an < bn ? bc : ac
        var i = 0, j = 0, skipped = false
        while i < shorter.count && j < longer.count {
            if shorter[i] == longer[j] {
                i += 1
                j += 1
            } else if skipped {
                return 2
            } else {
                skipped = true
                j += 1
            }
        }
        return 1
    }

    private func format(_ word: String, allCaps: Bool, firstCap: Bool) -> String {
        if allCaps { return word.uppercased() }
        if firstCap { return capitalized(word) }
        return word
    }

    private func capitalized(_ word: String) -> String {
        guard let first = word.first else { return word }
        return String(first).uppercased() + word.dropFirst()
    }
}
