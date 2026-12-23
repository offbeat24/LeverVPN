import Foundation

/// 처음 만난 서버의 인증서를 믿어도 되는지 정한다.
struct CertificateTrust: Equatable {
    /// 서버가 보여 준 지문
    let found: String
    /// macOS가 주소와 발급 기관을 확인했는지
    let systemTrusted: Bool
    /// 사용자가 붙여 넣은, 회사에서 받은 지문
    var received = ""
    /// 비교 없이 믿겠다고 따로 확인했는지
    var acceptedRisk = false

    enum Result: Equatable { case matched, mismatched, malformed, system, acceptedRisk, undecided }

    /// 받은 지문이 있으면 그 결과가 항상 우선한다. 다르면 다른 방법으로도 믿을 수 없다.
    var result: Result {
        if !received.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let r = Self.normalize(received) else { return .malformed }
            return r == found ? .matched : .mismatched
        }
        if systemTrusted { return .system }
        return acceptedRisk ? .acceptedRisk : .undecided
    }
    var trusted: Bool { [.matched, .system, .acceptedRisk].contains(result) }

    /// 대문자, 공백, 줄바꿈, 콜론, 하이픈, 앞에 붙은 이름을 정리한다. SHA-256 지문이 아니면 nil.
    static func normalize(_ s: String) -> String? {
        var t = s.lowercased()
        if let r = t.range(of: #"^\s*sha-?256[^:=\n]{0,20}[:=]"#, options: .regularExpression) { t.removeSubrange(r) }
        t.removeAll { $0.isWhitespace || $0 == ":" || $0 == "-" }
        return UpdateVerifier.isHex(t, 64) ? t : nil
    }
    static func display(_ f: String) -> String {
        let g = stride(from: 0, to: f.count, by: 4).map { String(Array(f)[$0..<min($0 + 4, f.count)]).uppercased() }
        return g.prefix(8).joined(separator: " ") + "\n" + g.dropFirst(8).joined(separator: " ")
    }
}
