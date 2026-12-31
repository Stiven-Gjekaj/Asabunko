import Foundation

/// Finds the answer of a site that asks for a check in a browser, such as the challenge of Cloudflare.
/// The app shows the page in a web view, the user passes the check, and the cookie of the check goes to the session.
public enum BrowserCheck {
    public static func isChallenge(status: Int, headers: [String: String], body: Data) -> Bool {
        let lower = Dictionary(headers.map { ($0.key.lowercased(), $0.value.lowercased()) }, uniquingKeysWith: { a, _ in a })
        if lower["cf-mitigated"] == "challenge" { return true }
        guard status == 403 || status == 503 || status == 429, lower["server"]?.contains("cloudflare") == true else { return false }
        let text = String(decoding: body.prefix(16_384), as: UTF8.self)
        return ["challenge-platform", "cf-chl", "Just a moment...", "cf_chl_opt", "Attention Required!"].contains { text.contains($0) }
    }

    /// True when the cookies hold the mark of a passed check for the host.
    public static func passed(_ cookies: [HTTPCookie], host: String) -> Bool {
        cookies.contains { $0.name == "cf_clearance" && isFor($0, host: host) }
    }

    /// True when a cookie is for the host: its domain is the host, or a parent of the host.
    /// The end of the name is not sufficient, because "mysite.test" also ends with "site.test".
    public static func isFor(_ cookie: HTTPCookie, host: String) -> Bool {
        let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return host == domain || host.hasSuffix("." + domain)
    }
}

/// The hosts whose check the user passed in this session.
public struct PassedChecks: Sendable {
    /// A late answer of a host does not ask again in this time. After it, the check of the site can be out of date.
    static let lateAnswer: TimeInterval = 60
    private var times: [String: Date] = [:]

    public init() {}

    public mutating func pass(_ host: String, at now: Date = .now) { times[host] = now }

    /// True when a check of the host is an answer from before the user passed it.
    public func isLate(_ host: String, at now: Date = .now) -> Bool {
        times[host].map { (0..<Self.lateAnswer).contains(now.timeIntervalSince($0)) } ?? false
    }
}
