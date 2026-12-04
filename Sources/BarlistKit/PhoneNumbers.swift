import Foundation

/// S-062: phone numbers in a task's title, found by NSDataDetector, so a
/// click can copy one. The number stays in the title as typed.
public enum PhoneNumbers {
    public struct Match: Equatable, Sendable {
        /// Where it is in the title, in UTF-16 units (NSString, NSAttributedString).
        public let range: NSRange
        /// The number as typed: «8 (926) 426-55-55».
        public let text: String
    }

    private static let detector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue)

    /// Every phone number in `text`, left to right.
    public static func find(in text: String) -> [Match] {
        let ns = text as NSString
        return detector.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { result in
            let typed = ns.substring(with: result.range)
            // A phone has at least 7 digits; shorter runs are counts and codes.
            guard typed.filter(\.isNumber).count >= 7 else { return nil }
            return Match(range: result.range, text: typed)
        }
    }
}
