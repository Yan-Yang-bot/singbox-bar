import Foundation
import Darwin

/// One analysis owns the exact text shown/sent and its local-only reverse map.
struct DiagnosticSnapshot {
    let text: String
    private let originals: [String: String]

    init(_ logs: String, redact: Bool = true, hideDomains: Bool = true) {
        // Even with address masking off, never deliberately include credentials.
        var clean = logs
        for (pattern, replacement) in Self.secrets {
            clean = pattern.stringByReplacingMatches(in: clean, range: NSRange(clean.startIndex..., in: clean),
                                                     withTemplate: replacement)
        }
        guard redact else {
            text = clean
            originals = [:]
            return
        }

        let reserved = Set(Self.placeholder.matches(in: clean, range: NSRange(clean.startIndex..., in: clean))
            .map { (clean as NSString).substring(with: $0.range) })
        var aliases = [String: String]()
        var reverse = [String: String]()
        var counts = [String: Int]()
        func alias(_ kind: String, _ value: String) -> String {
            let key = kind + ":" + value
            if let existing = aliases[key] { return existing }
            var token: String
            repeat {
                counts[kind, default: 0] += 1
                token = "<\(kind)_\(counts[kind]!)>"
            } while reserved.contains(token)
            aliases[key] = token
            reverse[token] = value
            return token
        }

        text = Self.replace(Self.identifiers, in: clean) { value in
            if value.hasPrefix("/Users/") {
                return "/Users/" + alias("USER", String(value.dropFirst(7)))
            }
            if value.contains(":") {
                let host = String(value.prefix { $0 != "%" })
                var address = in6_addr()
                guard inet_pton(AF_INET6, host, &address) == 1 else { return value }
                if host == "::1" { return value }
                return alias("IPV6", value)
            }
            let parts = value.split(separator: ".").compactMap { UInt8($0) }
            if parts.count == 4 && value.allSatisfy({ $0.isNumber || $0 == "." }) {
                if parts[0] == 127 { return value }
                let local = parts[0] == 10 || (parts[0] == 172 && (16...31).contains(parts[1]))
                    || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 169 && parts[1] == 254)
                return alias(local ? "PRIVATE_IP" : "PUBLIC_IP", value)
            }
            return hideDomains ? alias("DOMAIN", value) : value
        }
        originals = reverse
    }

    func restore(_ report: String) -> String {
        Self.replace(Self.placeholder, in: report) { originals[$0] ?? $0 }
    }

    // Discard the rest of a credential field's line, including quoted values
    // with spaces. Never put discarded values in the reverse map.
    private static let secrets: [(NSRegularExpression, String)] = [
        (#"(?i)\b(?:authorization|cookie|password|passwd|pwd|secret|token|access[_-]?token|refresh[_-]?token|api[ _-]?key|private[_-]?key|client[_-]?secret|uuid)["']?\h*[:=].*"#, "[REDACTED]"),
        (#"(?i)\b(?:bearer|basic)\h+\S+|\bsk-[\w-]+|\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b"#, "[REDACTED]"),
        (#"(?i)\b(?:ss|ssr|vless|vmess|trojan|hysteria2?|hy2|tuic|wireguard)://\S+"#, "[REDACTED]"),
        (#"(?i)\b([a-z][a-z0-9+.-]*://)[^\s/?#]*@"#, "$1[REDACTED]@"),
        (#"(?i)\b([a-z][a-z0-9+.-]*://[^\s/?#]+)[/?#]\S*"#, "$1/[REDACTED]"),
        (#"\?\S+"#, "?[REDACTED]")
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    private static let identifiers = try! NSRegularExpression(pattern: [
        #"/Users/[^/\s]+"#,
        #"(?i)(?<![\w:])(?:[0-9a-f]{0,4}:){2,8}(?:\d{1,3}(?:\.\d{1,3}){3}|[0-9a-f]{0,4})(?:%[\w.-]+)?(?![\w:])"#,
        #"(?<![\w.])(?:\d{1,3}\.){3}\d{1,3}(?!\w)"#,
        #"(?i)(?<![\w.-])(?:[\p{L}\d_-]{1,63}\.)+(?:xn--[\w-]+|[\p{L}]{2,63})(?![\w-])"#
    ].joined(separator: "|"))
    private static let placeholder = try! NSRegularExpression(pattern: #"<[A-Z_0-9]+_\d+>"#)

    private static func replace(_ regex: NSRegularExpression, in input: String,
                                using transform: (String) -> String) -> String {
        let source = input as NSString
        var output = ""
        var offset = 0
        for match in regex.matches(in: input, range: NSRange(location: 0, length: source.length)) {
            output += source.substring(with: NSRange(location: offset, length: match.range.location - offset))
            output += transform(source.substring(with: match.range))
            offset = NSMaxRange(match.range)
        }
        return output + source.substring(from: offset)
    }
}
