//
//  SidecarBrowserPage.swift
//  URnetwork
//
//  A page the sidecar asks to open, to sign in to a service: the sdk's
//  SidecarConnectHost, whose request is
//  {"url", "redirect_uri", "expires_at_ms"} (sidecar_connections_acts.go).
//

import Foundation

struct SidecarBrowserPage: Equatable {
    let url: URL
    /// The app's own scheme that the page comes back by, nil for one that
    /// comes back to the core itself or never does.
    let returnScheme: String?
    /// how long the person has for it, at most `longest`
    let seconds: TimeInterval

    static let longest: TimeInterval = 15 * 60

    /// Nil for what isn't a secure web page, for a way back that this app
    /// can't take, and for a request that is over.
    init?(requestJson: String, now: Date = Date()) {
        guard let request = try? JSONDecoder().decode(Request.self, from: Data(requestJson.utf8)),
              let url = URL(string: request.url ?? ""), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty
        else { return nil }
        self.url = url

        let redirect = request.redirect ?? ""
        if redirect.isEmpty || redirect.hasPrefix("http://127.0.0.1") {
            returnScheme = nil
        } else {
            guard let scheme = URL(string: redirect)?.scheme?.lowercased(), scheme != "http", scheme != "https" else {
                return nil
            }
            returnScheme = scheme
        }

        let expiresAtMillis = request.expiresAtMillis ?? 0
        let left = expiresAtMillis == 0
            ? Self.longest
            : Double(expiresAtMillis) / 1000 - now.timeIntervalSince1970
        guard 0 < left else { return nil }
        seconds = min(left, Self.longest)
    }

    private struct Request: Decodable {
        let url: String?
        let redirect: String?
        let expiresAtMillis: Int64?

        enum CodingKeys: String, CodingKey {
            case url
            case redirect = "redirect_uri"
            case expiresAtMillis = "expires_at_ms"
        }
    }
}
