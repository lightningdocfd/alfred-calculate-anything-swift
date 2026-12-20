import XCTest
@testable import CalcCore

/// Runs the recorded upstream corpus through the engine; a difference fails unless approved_diffs.txt lists that query with that exact output.
final class GoldenTests: XCTestCase {
    private static let goldenDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("golden")

    private func signature(title: String, valid: Bool, arg: String) -> String { "\(title)\t\(valid)\t\(arg)" }

    func testGoldenCorpusMatchesUpstreamExceptApproved() async throws {
        let approvedText = try String(contentsOf: Self.goldenDir.appendingPathComponent("approved_diffs.txt"), encoding: .utf8)
        let approved = Set(approvedText.split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("#") })
        let corpus = try String(contentsOf: Self.goldenDir.appendingPathComponent("expected_upstream.jsonl"), encoding: .utf8)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("golden-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let settings = Settings()
        let engine = Engine(tools: DefaultEngine.tools(settings: settings))
        let context = Context(settings: settings, strings: .en, rates: nil, now: Date(), dataDir: dir)

        var unexpected: [String] = []
        var differing = Set<String>()
        var checked = 0
        for line in corpus.split(separator: "\n") {
            let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            let action = obj["action"] as? String ?? ""
            let query = try XCTUnwrap(obj["query"] as? String)
            if action == "color" { continue }
            let output = try XCTUnwrap(JSONSerialization.jsonObject(with: Data((obj["output"] as? String ?? "{}").utf8)) as? [String: Any])
            let up = ((output["items"] as? [[String: Any]]) ?? []).map {
                signature(title: $0["title"] as? String ?? "", valid: $0["valid"] as? Bool ?? true, arg: $0["arg"].map { "\($0)" } ?? "")
            }.joined(separator: " | ")
            let q = (action == "vat" && !query.contains("vat")) ? "vat \(query)" : query
            let result = await engine.run(q, context: context)
            let sw = result.items.map { signature(title: $0.title, valid: $0.valid, arg: $0.arg) }.joined(separator: " | ")
            checked += 1
            if up != sw {
                let entry = query + "\t" + sw
                differing.insert(entry)
                if !approved.contains(entry) { unexpected.append("\(query)\n  upstream: \(up)\n  swift:    \(sw)") }
            }
        }
        XCTAssertGreaterThan(checked, 50)
        XCTAssertTrue(unexpected.isEmpty, "unapproved differences:\n" + unexpected.joined(separator: "\n"))
        let stale = approved.subtracting(differing).sorted()
        XCTAssertTrue(stale.isEmpty, "approved entries that no longer differ or whose output changed: \(stale)")
    }
}
