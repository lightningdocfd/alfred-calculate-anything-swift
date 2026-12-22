import XCTest
@testable import CalcCore

/// Runs a tool's async evaluate from a synchronous test.
func miscBlockingEvaluate(_ tool: Tool, _ query: String, _ settings: Settings) -> [AlfredItem]? {
    final class Box: @unchecked Sendable { var value: [AlfredItem]? }
    let box = Box(), done = DispatchSemaphore(value: 0)
    let ctx = Context(settings: settings, dataDir: URL(fileURLWithPath: "/tmp"))
    Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
    done.wait()
    return box.value
}

final class StubRatesWorkflow: RatesProviding, @unchecked Sendable {
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["EUR": 0.9, "GBP": 0.8], fetchedAt: Date(), source: "test")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable {
        RateTable(base: "USD", rates: ["PEPE": 1_000_000, "BTC": 0.00002], fetchedAt: Date(), source: "test")
    }
}

func titlesFinance(_ tool: Tool, _ q: String, _ s: Settings = Settings()) -> [String]? {
    final class Box: @unchecked Sendable { var value: [AlfredItem]? }
    let box = Box(), done = DispatchSemaphore(value: 0)
    let ctx = Context(settings: s, dataDir: URL(fileURLWithPath: "/tmp"))
    Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
    done.wait()
    return box.value?.map(\.title)
}

/// Round-two review reproducers run through the full default engine.
func round2Run(
    _ query: String, _ settings: Settings = Settings(), rates: RatesProviding? = nil, now: Date = Date()
) -> [AlfredItem] {
    final class Box: @unchecked Sendable { var value: [AlfredItem] = [] }
    let box = Box(), done = DispatchSemaphore(value: 0)
    let ctx = Context(settings: settings, rates: rates, now: now, dataDir: URL(fileURLWithPath: "/tmp"))
    let engine = Engine(tools: DefaultEngine.tools(settings: settings))
    Task.detached { box.value = await engine.run(query, context: ctx).items; done.signal() }
    done.wait()
    return box.value
}

final class Rates: RatesProviding {
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["EUR": 0.9, "GBP": 0.8, "ILS": 3.5, "BDT": 120], fetchedAt: Date(), source: "test")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable { throw RatesError.unavailable("none") }
}

func blocking(_ tool: Tool, _ q: String, _ s: Settings = Settings(), now: TimeInterval = 1_795_447_845) -> [AlfredItem]? {
    final class Box: @unchecked Sendable { var value: [AlfredItem]? }
    let box = Box(), done = DispatchSemaphore(value: 0)
    let ctx = Context(settings: s, now: Date(timeIntervalSince1970: now), dataDir: URL(fileURLWithPath: "/tmp"))
    Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
    done.wait()
    return box.value
}

func rows(_ query: String) -> [AlfredItem] {
    miscBlockingEvaluate(FractionTool(), query, Settings()) ?? miscBlockingEvaluate(MathTool(), query, Settings()) ?? []
}

func firstTiny(_ query: String) -> AlfredItem? {
    let tools: [any Tool] = [PercentageTool(), FractionTool(), MathTool()]
    return tools.lazy.compactMap { miscBlockingEvaluate($0, query, Settings()) }.first?.first
}
