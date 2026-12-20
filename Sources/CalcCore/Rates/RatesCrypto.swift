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
            return syms.filter { have.contains($0) && !isFresh(c.stamp($0), ttl: ttl) }
        }
        let expiredWanted = expired(scope)

        if let c = cached, missing.isEmpty {
            if expiredWanted.isEmpty { return view(c, scope, fresh: [], ttl: ttl) }
            if refreshLauncher != nil { spawnRefreshIfDue(); return view(c, scope, fresh: [], ttl: ttl) }
        }

        // Without a launcher every expired cached coin is refreshed with the request.
        let toFetch = Set(missing).union(refreshLauncher == nil ? expired(have.sorted()) + wanted : expiredWanted)
        let fetchList = toFetch.isEmpty ? CoinMap.ids.keys.sorted() : toFetch.sorted()
        let box = Box(CryptoGot())
        _ = await withDeadline(deadline) { await self.fetchCrypto(fetchList, into: box) }
        let result = box.get().result

        if result.0.isEmpty {
            guard let c = cached, wanted.allSatisfy({ c.rates[$0] != nil }) else {
                let names = wanted.isEmpty ? "" : " for \(wanted.sorted().joined(separator: ", "))"
                throw RatesError.unavailable("No crypto rates\(names): network unavailable and not cached")
            }
            return view(c, scope, fresh: [], ttl: ttl)
        }
        let table = commitCrypto(got: result.0, source: result.1, attempted: fetchList)
        return view(table, scope, fresh: Set(result.0.keys), ttl: ttl)
    }

    /// Prices gathered so far; read after the deadline so a stalled source cannot discard what the other returned.
    private struct CryptoGot {
        var prices: [String: Double] = [:], gecko = 0, coinbase = 0
        var result: ([String: Double], String) {
            (prices, gecko > 0 && coinbase > 0 ? "coingecko+coinbase" : coinbase > 0 ? "coinbase" : "coingecko")
        }
    }

    /// CoinGecko first (capped at half the deadline so Coinbase still gets time), then Coinbase for the coins it lacked.
    private func fetchCrypto(_ list: [String], into box: Box<CryptoGot>) async {
        let prices = await withDeadline(deadline / 2) { await self.coinGecko(list) } ?? [:]
        box.update { $0.prices = prices; $0.gecko = prices.count }
        let missing = list.filter { prices[$0] == nil }
        if !missing.isEmpty {
            await coinbase(missing) { sym, price in box.update { $0.prices[sym] = price; $0.coinbase += 1 } }
        }
    }

    private func commitCrypto(got: [String: Double], source: String, attempted: [String]) -> RateTable {
        let t = now()
        let merged: RateTable? = withLock(".rates-crypto.lock") {
            let table = mergeCrypto(readCache("rates-crypto.json"), got: got, source: source, attempted: attempted, at: t)
            writeCache(table, "rates-crypto.json")
            return table
        }
        if let merged { return merged }
        // The cache lock stayed busy: serve the fetch merged with an unlocked read of the cache, without writing.
        cacheWriteFailed.set(true)
        return mergeCrypto(readCache("rates-crypto.json"), got: got, source: source, attempted: attempted, at: t)
    }

    /// The cached coins overlaid with fresh prices; coins that failed a refresh after expiring are dropped once a day old.
    private func mergeCrypto(_ disk: RateTable?, got: [String: Double], source: String, attempted: [String], at t: Date) -> RateTable {
        var rates = disk?.rates ?? [:], stamps: [String: Date] = [:]
        for k in rates.keys { stamps[k] = disk.map { $0.stamp(k) } ?? t }
        for (sym, price) in got where (1 / price).isFinite { rates[sym] = 1 / price; stamps[sym] = t }
        for sym in attempted where got[sym] == nil {
            if let s = stamps[sym], t.timeIntervalSince(s) >= Self.cryptoKeep { rates[sym] = nil; stamps[sym] = nil }
        }
        return RateTable(base: "USD", rates: rates, fetchedAt: stamps.values.max() ?? t, source: source, stamps: stamps)
    }

    /// The table as seen for `scope`: stale when any of its coins is expired and was not just refreshed; age is the oldest of them.
    private func view(_ table: RateTable, _ scope: [String], fresh: Set<String>, ttl: Double) -> RateTable {
        var t = table
        let live = scope.filter { table.rates[$0] != nil }
        let stamps = live.map { table.stamp($0) }
        let old = zip(live, stamps).filter { !fresh.contains($0.0) && !isFresh($0.1, ttl: ttl) }.map { $0.0 }
        t.stale = !old.isEmpty
        t.staleCodes = old.isEmpty ? nil : Set(old)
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

    private func coinbase(_ symbols: [String], _ onPrice: @escaping (String, Double) -> Void) async {
        await withTaskGroup(of: (String, Double?).self) { group in
            for sym in symbols { group.addTask { (sym, await self.coinbasePrice(sym)) } }
            for await (sym, price) in group { if let p = price { onPrice(sym, p) } }
        }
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
