import Foundation

@main
enum LogPrivacyTests {
    static func main() {
        let logs = """
        10:01:02 错误🚧 dial example.org:443 via 10.0.0.2:5000
        10:01:03 dial other.org:443 via 10.0.0.2:5000
        example.org 203.0.113.5 [2001:db8::1]:443 [fe80::1%en0]:80
        127.0.0.1:1080 [::1]:80 /Users/alice/config.json
        """
        let snapshot = DiagnosticSnapshot(logs)
        precondition(snapshot.text == """
        10:01:02 错误🚧 dial <DOMAIN_1>:443 via <PRIVATE_IP_1>:5000
        10:01:03 dial <DOMAIN_2>:443 via <PRIVATE_IP_1>:5000
        <DOMAIN_1> <PUBLIC_IP_1> [<IPV6_1>]:443 [<IPV6_2>]:80
        127.0.0.1:1080 [::1]:80 /Users/<USER_1>/<DOMAIN_3>
        """, snapshot.text)
        precondition(snapshot.restore(snapshot.text) == logs)
        precondition(snapshot.restore("<DOMAIN_1> <DOMAIN_10>") == "example.org <DOMAIN_10>")
        let next = DiagnosticSnapshot("<DOMAIN_1> new.net")
        precondition(next.text == "<DOMAIN_1> <DOMAIN_2>")
        precondition(next.restore(next.text) == "<DOMAIN_1> new.net")
        let visible = DiagnosticSnapshot("example.org 172.16.0.1", hideDomains: false)
        precondition(visible.text == "example.org <PRIVATE_IP_1>")
        let secrets = """
        https://bob:hunter2@example.org/sensitive?code=opaque
        Authorization: Bearer abcdef
        {"password": "my secret phrase"}
        uuid=550e8400-e29b-41d4-a716-446655440000
        sk-proj-something
        vless://credential@server.example:443
        /search?q=private
        """
        for mask in [true, false] {
            let filtered = DiagnosticSnapshot(secrets, redact: mask)
            for value in ["bob", "hunter2", "sensitive", "opaque", "abcdef", "phrase",
                          "550e8400", "something", "credential", "private"] {
                precondition(!filtered.text.contains(value))
                precondition(!filtered.restore(filtered.text).contains(value))
            }
            precondition(filtered.text.contains("example.org") == !mask)
        }
        let many = DiagnosticSnapshot((1...500).map { "host\($0).test:443" }.joined(separator: "\n"))
        precondition(many.restore("<DOMAIN_500>") == "host500.test")
        print("Log privacy tests passed")
    }
}
