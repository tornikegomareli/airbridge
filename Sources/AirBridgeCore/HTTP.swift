import Foundation

/// The request line and headers of an HTTP request.
struct HTTPHead: Equatable {
    var method: String
    /// The path without the query.
    var path: String
    /// Header names are lowercase.
    var headers: [String: String]

    var contentLength: Int { Int(headers["content-length"] ?? "") ?? 0 }
}

/// What the server does with a request.
enum Route: Equatable {
    case health
    /// One of the files of a build folder.
    case file(token: String, name: String)
    /// Whether the phone has downloaded this build. The install page asks for it.
    case state(token: String)
    case log
    case notFound
}

enum HTTP {
    static let endOfHead = Data("\r\n\r\n".utf8)

    /// Parses the bytes before the blank line.
    static func parseHead(_ data: Data) -> HTTPHead? {
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\r\n")
        let requestLine = lines[0].split(separator: " ")
        guard requestLine.count == 3 else { return nil }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let target = String(requestLine[1])
        return HTTPHead(
            method: String(requestLine[0]),
            path: String(target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0]),
            headers: headers
        )
    }

    /// Only these paths exist. The token and the file name are checked, so no other file is reachable.
    static func route(method: String, path: String) -> Route {
        if method == "POST" { return path == "/log" ? .log : .notFound }
        guard method == "GET" || method == "HEAD" else { return .notFound }
        if path == "/health" { return .health }

        let parts = path.split(separator: "/").map(String.init)
        guard let token = parts.first, isToken(token) else { return .notFound }
        switch parts.count {
        case 1: return .file(token: token, name: "index.html")
        case 2 where ["manifest.plist", "app.ipa", "icon.png"].contains(parts[1]): return .file(token: token, name: parts[1])
        case 2 where parts[1] == "state" && method == "GET": return .state(token: token)
        default: return .notFound
        }
    }

    /// A token is 16 lowercase letters and digits.
    static func isToken(_ text: String) -> Bool {
        text.utf8.count == 16 && text.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) }
    }

    static func contentType(of name: String) -> String {
        switch name {
        case "index.html": "text/html; charset=utf-8"
        case "manifest.plist": "text/xml"
        case "icon.png": "image/png"
        default: "application/octet-stream"
        }
    }
}
