import Foundation

/// 숫자 뒤에 붙는 한국어 조사 선택.
///
/// 숫자는 마지막 자릿수의 읽는 소리로 받침 유무가 정해진다.
/// 받침 없음(→ "는"): 2(이)·4(사)·5(오)·9(구) / 받침 있음(→ "은"): 0(영·공)·1(일)·3(삼)·6(육)·7(칠)·8(팔).
enum KoreanParticle {

    /// 주제격 조사 "은/는". 문자열의 마지막 숫자를 기준으로 판정하며, 숫자가 없으면 "는".
    static func topic(after numberText: String) -> String {
        guard let last = numberText.last(where: { $0.isNumber }),
              let digit = last.wholeNumberValue else { return "는" }
        switch digit {
        case 2, 4, 5, 9: return "는"
        default:         return "은"
        }
    }

    /// 낱말 마지막 한글 글자의 받침 — 한글이 아니면 nil.
    private static func jongseong(_ word: String) -> Int? {
        guard let c = word.unicodeScalars.last(where: { !CharacterSet.whitespaces.contains($0) }),
              (0xAC00...0xD7A3).contains(c.value) else { return nil }
        return Int((c.value - 0xAC00) % 28)
    }

    /// "을/를" — 한글은 받침으로, 숫자는 마지막 자릿수의 읽는 소리로. 그 밖 글자는 "를"
    static func object(after word: String) -> String {
        if let j = jongseong(word) { return j == 0 ? "를" : "을" }
        guard let digit = word.trimmingCharacters(in: .whitespaces).last?.wholeNumberValue else { return "를" }
        switch digit {
        case 2, 4, 5, 9: return "를"
        default:         return "을"
        }
    }

    /// "과/와" — 받침 있으면 "과", 없거나 한글이 아니면 "와"
    static func and(after word: String) -> String { (jongseong(word) ?? 0) == 0 ? "와" : "과" }

    /// "으로/로" — 받침 없음·ㄹ 받침(8)이면 "로", 그 밖 받침이면 "으로"
    static func instrumental(after word: String) -> String {
        guard let j = jongseong(word), j != 0, j != 8 else { return "로" }
        return "으로"
    }
}
