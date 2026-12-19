import Foundation

extension RatesService {
    public func cryptoRates(symbols: [String]) async throws -> RateTable {
        let file = "rates-crypto.json"
        let wanted = Array(Set(symbols.map { $0.uppercased() }.filter { !$0.isEmpty })).sorted()
        let cached = readCache(file)
        let ttl = settings.cryptoCacheMinutes * 60
        let have = Set(cached?.rates.keys.map { $0 } ?? [])
        let scope = wanted.isEmpty ? have.sorted() : wanted
        let missing = wanted.filter { !have.contains($0) }
        func expired(_ syms: [String]) -> [String] {
            guard let c = cached else { return [] }
            return syms.filter { have.contains($0) && !isFresh(stamp(c, $0), ttl: ttl) }
        }
        let expiredWanted = expired(scope)

        if let c = cached, missing.isEmpty {
            if expiredWanted.isEmpty { return view(c, scope, fresh: [], ttl: ttl) }
            if refreshLauncher != nil { spawnRefreshIfDue(); return view(c, scope, fresh: [], ttl: ttl) }
        }

        // Without a launcher every expired cached coin is refreshed with the request.
        let toFetch = Set(missing).union(refreshLauncher == nil ? expired(have.sorted()) + wanted : expiredWanted)
        let fetchList = toFetch.isEmpty ? CoinMap.ids.keys.sorted() : toFetch.sorted()
        let result = await withDeadline(deadline, { await self.fetchCrypto(fetchList) }) ?? ([:], "coingecko")

        if result.0.isEmpty {
            guard let c = cached, wanted.allSatisfy({ c.rates[$0] != nil }) else {
                let names = wanted.isEmpty ? "" : " for \(wanted.sorted().joined(separator: ", "))"
                throw RatesError.unavailable("No crypto rates\(names): network unavailable and not cached")
            }
            return view(c, scope, fresh: [], ttl: ttl)
        }
        let table = commitCrypto(got: result.0, source: result.1, attempted: fetchList, ttl: ttl)
        return view(table, scope, fresh: Set(result.0.keys), ttl: ttl)
    }

    private func fetchCrypto(_ list: [String]) async -> ([String: Double], String) {
        let prices = await coinGecko(list)
        var got = prices, source = "coingecko"
        let missing = list.filter { got[$0] == nil }
        if !missing.isEmpty {
            let cb = await coinbase(missing)
            if !cb.isEmpty { got.merge(cb) { a, _ in a }; source = prices.isEmpty ? "coinbase" : "coingecko+coinbase" }
        }
        return (got, source)
    }

    private func commitCrypto(got: [String: Double], source: String, attempted: [String], ttl: Double) -> RateTable {
        let t = now()
        return withLock(".rates-crypto.lock") {
            let disk = readCache("rates-crypto.json")
            var rates = disk?.rates ?? [:], stamps: [String: Date] = [:]
            for k in rates.keys { stamps[k] = disk.map { stamp($0, k) } ?? t }
            for (sym, price) in got { rates[sym] = 1 / price; stamps[sym] = t }
            // Coins that failed a refresh after expiring are dropped once a day old.
            for sym in attempted where got[sym] == nil {
                if let s = stamps[sym], t.timeIntervalSince(s) >= Self.cryptoKeep { rates[sym] = nil; stamps[sym] = nil }
            }
            let table = RateTable(base: "USD", rates: rates, fetchedAt: stamps.values.max() ?? t, source: source, stamps: stamps)
            writeCache(table, "rates-crypto.json")
            return table
        }
    }

    /// The table as seen for `scope`: stale when any of its coins is expired and was not just refreshed; age is the oldest of them.
    private func view(_ table: RateTable, _ scope: [String], fresh: Set<String>, ttl: Double) -> RateTable {
        var t = table
        let live = scope.filter { table.rates[$0] != nil }
        let stamps = live.map { stamp(table, $0) }
        t.stale = zip(live, stamps).contains { !fresh.contains($0.0) && !isFresh($0.1, ttl: ttl) }
        t.fetchedAt = stamps.min() ?? table.fetchedAt
        return t
    }

    private func coinGecko(_ symbols: [String]) async -> [String: Double] {
        var idToSym: [String: String] = [:]
        for s in symbols { if let id = CoinMap.ids[s] { idToSym[id] = s } }
        guard !idToSym.isEmpty,
              let url = URL(string: "https://api.coingecko.com/api/v3/simple/price?ids=\(idToSym.keys.sorted().joined(separator: ","))&vs_currencies=usd"),
              let data = try? await http.get(url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var out: [String: Double] = [:]
        for (id, sym) in idToSym {
            if let usd = Self.positive((obj[id] as? [String: Any])?["usd"]) { out[sym] = usd }
        }
        return out
    }

    private func coinbase(_ symbols: [String]) async -> [String: Double] {
        var out: [String: Double] = [:]
        await withTaskGroup(of: (String, Double?).self) { group in
            for sym in symbols { group.addTask { (sym, await self.coinbasePrice(sym)) } }
            for await (sym, price) in group { if let p = price { out[sym] = p } }
        }
        return out
    }

    private func coinbasePrice(_ sym: String) async -> Double? {
        guard let url = URL(string: "https://api.coinbase.com/v2/prices/\(sym)-USD/spot"),
              let data = try? await http.get(url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let amount = (obj["data"] as? [String: Any])?["amount"] as? String,
              let d = Double(amount), d.isFinite, d > 0 else { return nil }
        return d
    }
}
