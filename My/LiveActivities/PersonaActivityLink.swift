import Foundation

nonisolated enum PersonaActivityLink {
    static let scheme = "my-persona"

    static func readyURL(requestID: String) -> URL? {
        guard isValidRequestID(requestID) else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = "ready"
        components.queryItems = [URLQueryItem(name: "requestID", value: requestID)]
        return components.url
    }

    static func readyRequestID(from url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == scheme, components.host == "ready",
              components.path.isEmpty, components.user == nil, components.password == nil,
              components.port == nil, components.fragment == nil,
              let items = components.queryItems, items.count == 1,
              items[0].name == "requestID", let requestID = items[0].value,
              isValidRequestID(requestID) else { return nil }
        return requestID
    }

    private static func isValidRequestID(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 80 && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
        }
    }
}
