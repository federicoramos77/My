import Foundation

/// Near-duplicate detection for short declarative facts (user memories and
/// persona self-facts). Both `MemoryRepository` and `PersonaSelfFactRepository`
/// route their `isDuplicate` check through here so dedup behavior stays in
/// lockstep.
///
/// Returns `true` when `candidate` is, against any entry in `existing`,
/// either: equal (case-insensitive), a substring/superstring, or shares a
/// meaningful word bigram. The bigram check catches near-restates that share
/// a distinctive phrase ("likes Men I Trust" vs "is interested in Men I
/// Trust" both yield the bigram "men trust" after stopword removal) without
/// requiring semantic matching. Stopwords drop the "The user [verb]…"
/// preamble that prefixes most auto-extracted memories; without that drop
/// the bigram check would mis-fire on shared filler.
///
/// False positives are intentional: the cost of dropping an auto-extracted
/// candidate is one missing fact, and the user can always add it manually
/// in Settings. The cost of a duplicate is a visibly stuttering persona.
func textIsNearDuplicate(of candidate: String, in existing: [String]) -> Bool {
    let needle = candidate.lowercased()
    let needleBigrams = meaningfulBigrams(in: needle)
    for raw in existing {
        let hay = raw.lowercased()
        if hay == needle { return true }
        if hay.contains(needle) || needle.contains(hay) { return true }
        if !needleBigrams.isEmpty,
           !needleBigrams.intersection(meaningfulBigrams(in: hay)).isEmpty {
            return true
        }
    }
    return false
}

private let stopwords: Set<String> = [
    "the", "a", "an", "and", "or", "but", "is", "are", "was", "were",
    "be", "been", "being", "am",
    "in", "on", "at", "to", "for", "of", "with", "by", "from", "as",
    "it", "its", "this", "that", "these", "those",
    "i", "me", "you", "your", "yours", "he", "she", "we", "us", "they", "them",
    "user", "users", "their", "his", "her", "my", "our", "mine", "ours",
    "has", "have", "had", "having",
    "do", "does", "did", "doing", "done",
    "will", "would", "can", "could", "should", "may", "might", "must",
    "if", "so", "not", "no", "yes",
    "any", "some", "all", "every",
    "into", "out", "up", "down", "over", "under", "about", "around",
    "just", "really", "very", "much", "more", "most", "less",
    "than", "then", "also", "only",
]

private func meaningfulTokens(in text: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    for scalar in text.unicodeScalars {
        if CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) {
            current.unicodeScalars.append(scalar)
        } else if !current.isEmpty {
            if !stopwords.contains(current) { tokens.append(current) }
            current = ""
        }
    }
    if !current.isEmpty, !stopwords.contains(current) { tokens.append(current) }
    return tokens
}

private func meaningfulBigrams(in text: String) -> Set<String> {
    let tokens = meaningfulTokens(in: text)
    guard tokens.count >= 2 else { return [] }
    var bigrams = Set<String>()
    for i in 0..<(tokens.count - 1) {
        bigrams.insert("\(tokens[i]) \(tokens[i + 1])")
    }
    return bigrams
}
