# Calculate Anything (Swift)

A fork of [biati-digital/alfred-calculate-anything](https://github.com/biati-digital/alfred-calculate-anything), rewritten in Swift. It is a single native binary with no runtime, no API keys and no setup. Type a calculation in Alfred and get the answer.

This is a personal project, shared as is: use it, change it and pass it on as you like (MIT). There is no support promise, but issues and pull requests are welcome.

**Download:** [CalculateAnything-5.0.6.alfredworkflow](https://github.com/lightningdocfd/alfred-calculate-anything-swift/releases/latest) from the latest release, then see [Install](#install).

Select text in any app and use the Universal Action **Convert with Calculate Anything** to convert it. Enter copies the formatted value, Cmd+Enter copies the raw number, and Alt+Enter copies the value with its unit.

## What changed from upstream

- **No runtime to install.** One `calc` binary for Apple silicon, about 1 MB. Intel Macs are not supported from 5.0.5; [5.0.4](https://github.com/lightningdocfd/alfred-calculate-anything-swift/releases/tag/v5.0.4) is the last release that runs on them.
- **No API keys.** Fiat rates come from [Frankfurter](https://frankfurter.dev) and [fawazahmed0/currency-api](https://github.com/fawazahmed0/exchange-api). Crypto prices come from CoinGecko, with Coinbase spot as the fallback.
- **Works offline.** Rates are cached on disk. If every source is down, the last cached rates are shown and labelled as stale.
- **Fixed upstream bugs:** Fahrenheit to Celsius and Celsius to Kelvin, the UK gallon, millilitres to ounces, VAT rounding, a stray extra row for feet and inches, and doubled spaces in time units.
- **New:** arithmetic and functions, `k`/`M`/`B`/`T` suffixes, more units, more percentage phrasings, timezone conversion with daylight-saving notes (a time that is skipped or repeated on a clock change is flagged), a clear error for unknown zones, date arithmetic (`10 days after`, business days, weekday and week number of a date), compound amounts (`5 ft 3 in to cm`), fuel economy, tip and bill splitting, a rates refresh keyword, colour contrast and lighten/darken, exact fractions, compound interest with monthly deposits, and sales tax, stacked discounts, price changes and margin/markup. Units also accept a bare amount (`10 km`, `1 lb`, `100 f`) and show a few common conversions, force units (newton, lbf, kgf) are added, and more currency names work (`nis`, `shekel`, `taka`, `baht`, `zloty`, `ruble`, `ringgit`, `rand`, and `pound` when a money target is given).
- **Tidier workflow canvas.** In Alfred the keywords are laid out left to right in labelled columns (numbers, functions, finance, calculator and dates, colours, conversion), each with its own copy step, so no line crosses another group.

## Examples

| Tool | Try |
| --- | --- |
| Math | `12*(3+4)`, `2 x 3` (a spaced `x` is times), `1 000 000 / 4` (digits grouped by spaces are one number, except in text shaped like a phone number or date, so write `1 000 - 1` with spaces around the minus), `2^10`, `sqrt(144)`, `√16`, `50 % 7`, `1.5k * 3`, `10 + 5 * 2`. A result too large for a double (`10^400`, `1e308*10`, `171!`) is invalid input with the subtitle "Result is too large", and one too small (`1/10^400`) says "Result is too small"; any step may leave that range part way through (`1e-400 * 1e300` is 1e-100, `3001! / 3000!` is 3,001), and a result whose digits were lost on the way (`(1e300 + pi) - 1e300`, `sin(116!)`) is reported the same way instead of shown. Typed digits stay exact through `+ - * %` up to 38 significant digits (`3 * 9007199254740993 % 2` is 1), and whole numbers combined with `+ - * ^ !` stay exact for `%` and differences up to about 20,000 digits (`3^200 % 7` is 2, `(1e300 + 7) - 1e300` is 7) |
| Currency | `100 usd to eur`, `100€ to $`, `100 usd mxn`, `100 pounds to usd`, `350 nis to usd`, `1200 taka to usd`, `120 euros` (converts to your base currency), `100 c$ to usd` (`c$` and `ca$` are Canadian dollars, `a$` Australian dollars, `₽` roubles; the Nicaraguan córdoba is `nio`) |
| Crypto | `1 btc to usd`, `0.5 eth to eur` |
| Units | `10 km to mi`, `100 f to c`, `2 cups to ml`, `5 stone to kg`, `3 tbsp to tsp`, `1 acre to m2`, `1 furlong to m`, `10 lakh` (shows 1,000,000), `5 lakh usd to eur`, `3.2e-5 m to mm`, `5 ft 3 in to cm`, `1h 30m to min`, `30 mpg to l/100km`, `1 newton to lbf`, `1 Gm 1 Mm to m`, `5 Mbps to MB/s`, `5 Mb/s to MB/s` (a small `b` is bits, a capital `B` bytes). SI prefixes follow case (`Mm` megametre, `mm` millimetre, `ML` megalitre, `mL` millilitre); a symbol whose case makes the prefix unclear (`Ms`, `pA`, `Nm` or `N m`, or `MM` next to lower-case units) shows an "Ambiguous unit" row, while units typed entirely in capitals (`10 KM to MI`, `5 MM to IN`) fall back to the lower-case reading. An amount with no target shows two or three common conversions: `10 km`, `100 f`, `1 lb`, `5 cups`. `8 oz` lists weight and fluid separately. `10k` and `5M` stay number suffixes. |
| Data storage | `2 gb to mb`, `400 MiB to kib`, `8 mbit to MB`. In sizes a bare `b` means bytes by default, whatever its case: `8 Mb to MB` is 8 MB, `8 kb to kB` is 8 kB and `8 b to B` is 8 B (write `bit`, `kbit`, `Mbit` for bits). The exact-case IEC symbols `Kib`, `Mib`, `Gib`, `Tib`, `Pib` and `Eib` are always bits (`1 Gib to MiB` is 128 MiB). With the `size_b_unit` setting at `bits`, a lower-case `b` is bits and a capital `B` bytes (`8 Mb to MB` is 1 MB, `8 b to B` is 1 B). Rates (`kb/s`, `Mbps`, `Mb/s`) are always bits |
| Percentage | `20% of 150`, `what is 20% of 150`, `150 + 20%`, `20% off 150`, `50 is what % of 200`, `what percent is 5 of 20`, `what percent of 20 is 5`, `20 is 10% of what`, `% change from 50 to 75`; in arithmetic a percent followed by `*`, `/` or a parenthesis is a plain fraction (`100 + 20% * 50` is 110, `20% (5)` is 1), `15% of 80 + 1` is 13, `50% % 3` is 0.5, and a spaced `20 % (5)` is modulo |
| px / em / rem | `12px to em`, `1.5rem to px` |
| VAT | `100 vat`, `vat 250`, `vat 100 at 5%`, `100 + vat 21%`, `vat 100 at -10%` (a rate in the query overrides the setting), `vat 100 + vat 5%` or `vat 100 - 21%` (a spaced sign, `with` or `without` shows only the plus or minus row), `vat 121 incl 21%` or `vat 121 inc. 21%` (all three rows: the price before VAT first, then the VAT the amount contains, 21), `vat 100 excl 21%` (all three rows, led by the price with VAT added); a sign glued to the rate is its sign (`vat 100 -10%` is a rate of -10%) and a negative amount (`vat -100`) is invalid input, `vat -0` is 0 |
| Time | `time +15 years`, `3pm in PT`, `9am EST to Tokyo`, `2025-01-31 + 1 month`, `days until 31 december`, `time hours between march 8 2026 and march 9 2026`, `time 2026-12-25 - today`, `time +1 week 2 days` (later terms without a sign take the last sign; amounts use the decimal separator setting, e.g. `time +1,5 days`), `3pm on 2026-07-01 est to tokyo`, `tomorrow in tokyo` or `monday in tokyo` (that moment, or that day's midnight here, in the target zone), `time 1700000000`, `time 10 days after 2026-12-25`, `time 3pm in 5 days`, `time 5 business days from now`, `time business days until 2027-01-01` (weekends and days a zone skipped are not counted, holidays are), `what day is 2026-12-25`, `time week number of 2026-12-25`, `time start of minute`, `time end of next minute`. `time 2026-03-01 in tokyo` (midnight of that date in your zone, shown in Tokyo). A date that does not exist (`time 2026-02-30`, `what day is feb 30`, `2026-02-30 + 1 day`, `3pm on 2026-02-30 est to tokyo`, `what day is 2026-02-29 3pm`) shows "Enter a valid date", while a day number outside 1 to 31 next to a month word (`40 oct`, `may 0`) is not read as a date; `days since` a future date reads "in 13 days". Two dates without a year are put in the earlier of their years (`time halloween to christmas`), a year-less `feb 29` is the next leap day everywhere (`what day is feb 29`, `time feb 29 + 1 day`), and a bare `today`, `tomorrow` or `yesterday` against a date with no clock time is a whole day (`days between tomorrow and christmas`), as is a bare `tomorrow` or `yesterday` after until or since (`hours until tomorrow` counts to midnight, as `hours until 2026-12-21` does) |
| Tip | `tip 85`, `tip 85 at 18%`, `tip 18% of 85 split 3`, `85 tip 20% between 4` (no rate shows 15, 18, 20 and 25%) |
| Fractions | `1/3 + 1/4`, `1 1/2 * 3`, `3/4 of 80`, `0.75 to fraction`, `frac 6/8`, `(1/2 + 1/3) * 6` (needs two fractions, a mixed number or the `frac` keyword; `10/4` stays plain division, a spaced division such as `1/2 / 1/4` or `2 1/2 / 1 1/4` divides the two fractions or mixed numbers (2), `frac 1e-5` is 1/100000 (a number beyond exact 64-bit fractions, `frac 1e-20`, is invalid input), ` x ` multiplies next to a fraction (`1/2 x 3` is 1.5), fractions stay grouped next to any other arithmetic (`1/2 / 1/4 + 1,000` is 1,002, `1/2 / 1/4 + sqrt(4)` is 4), while unspaced `1/2/1/4` is read left to right by the math tool (0.125)) |
| Interest | `1000 at 5% for 10 years`, `invest 5000 at 4.5% for 30 years monthly adding 200 per month`, `1000 at 5% for 6 months continuously` (annual compounding unless stated) |
| Pricing | `80 plus 8% tax`, `108 incl 8% tax`, `20% + 10% off 100`, `20% off 80 plus 8% tax`, `was 80 now 60` (price change), `cost 60 markup 50%`, `cost 60 margin 40%`, `price 100 margin 40%`, `cost 60 price 100`, `price 100 margin 100%` (a cost of 0) |
| Radix | `255 to hex`, `0x1F` (a lone `0x`, `0b` or `0o` number shows its decimal value), `0xff to dec`, `ff hex to bin` |
| Colour | `#ff8800`, `rgb(255,136,0)`, `hsl(32,100%,50%)`, `contrast white vs black`, `lighten #336699 20%`, `darken red 10%` |

**Implicit multiplication.** A number glued to a constant or function with no space (`2pi`, `2sin(0)`; a glued `e` such as `3e` is left alone as an unfinished exponent, so write `3 e` or `3*e`) binds tighter than `/` and `*`, so `1/2pi` is `1/(2*pi)` and `2pi / 2pi` is 1. A space or a parenthesis keeps strict left-to-right order: `6/2 pi` and `6/2(1+2)` are both read as `(6/2) * ...`.

## Install

1. Download `CalculateAnything-5.0.6.alfredworkflow` from the [latest release](https://github.com/lightningdocfd/alfred-calculate-anything-swift/releases/latest), or build it yourself. Building the package needs the Swift 6.0 toolchain or later, from Xcode 16 or its Command Line Tools.

   ```sh
   zsh Packaging/build.sh
   ```

   The result is `Packaging/dist/CalculateAnything.alfredworkflow`.
2. Double-click it to import it into Alfred. An Apple silicon Mac and Alfred 5 with the Powerpack are required. Importing over an earlier version of this fork offers an Update that keeps your settings.
3. The release is ad-hoc signed, not notarized by Apple. A package downloaded in a browser is quarantined by macOS, and the binary will not run until you clear that once, for this workflow's folder only (its bundle id is `com.calculateanything.swift`):

   ```sh
   for d in ~/Library/Application\ Support/Alfred/Alfred.alfredpreferences/workflows/*/; do
     grep -q '<string>com.calculateanything.swift</string>' "${d}info.plist" 2>/dev/null && xattr -dr com.apple.quarantine "${d}"
   done
   ```

   Use your own Alfred preferences folder if it is elsewhere. A package you build locally is not quarantined. See [Packaging/README.md](Packaging/README.md) for Developer ID signing and notarization.

Rates are stored in the workflow's data folder (`alfred_workflow_data`). Outside Alfred the binary uses `./.data`. To clear the cache, delete `rates-*.json` there, or use the `_caclear` keyword. `_carefresh` forces a refresh now and reports the source and count (or that it stayed offline).

## Keywords

Alfred only runs a workflow for a typed query when a keyword matches. A query that starts with a digit, `.` or `-` always works. For anything else the workflow defines these keywords, which are typed as part of the query: `calc` (or `=`) plus any text, `conv` (units, currency or crypto) and `cur` (currency), which take the plain query (`conv 10 km to mi`), `#`, `(`, `%`, `vat`, `tip`, `frac`, `invest`, `cost`, `price`, `tax`, `was`, `time`, `what`, `days`, `contrast`, `lighten`, `darken`, `rgb`, `rgba`, `hsl`, `hsla`, `hsv`, `hsva`, `hwb`, `cmyk`, `lab`, `lch`, `xyz`, and the functions `sqrt`, `abs`, `round`, `floor`, `ceil`, `ln`, `log`, `sin`, `cos`, `tan`, `exp`, `√`. Anything else needs the `calc` prefix, for example `calc 100 usd to eur`. `_caclear` clears the rates cache and `_carefresh` refreshes it.

## Configuration

Open the workflow's configuration panel in Alfred. The same names work as environment variables when you run the binary yourself.

| Setting | Default | Meaning |
| --- | --- | --- |
| `language` | `en_EN` | Interface language: `en_EN`, `es_ES` or `sv_SE`. Unknown values fall back to English. |
| `decimal_separator` | `.` | `.` or `,` for typed input and output. Mixed input such as `1.234,56` is detected automatically. |
| `number_grouping` | `western` | `western` (1,234,567) or `indian` (12,34,567) digit grouping in results. |
| `decimals` | `2` | Decimal places, 0 to 12; a value outside that range is clamped to it. Rounding is half away from zero. |
| `base_currency` | `USD` | Targets for a bare amount such as `120 euros`: one fiat code, or several separated by commas, spaces or semicolons (`USD,GBP`). The source currency and unknown codes are skipped without a warning; if nothing is left, `USD` is used (`EUR` for a dollar amount when no code is valid, `EUR`, `GBP` and `JPY` when only `USD` is set). |
| `currency_cache_hours` | `6` | How long fiat rates are reused before a refresh. |
| `crypto_cache_minutes` | `5` | Environment variable only; how long crypto rates are reused. |
| `base_pixels` | `16` | Pixels per em/rem; a zero or negative setting uses 16. A `base` typed in the query must be positive (`1em to px base 0` is invalid input). |
| `vat_percentage` | `16` | Default VAT rate. |
| `size_b_unit` | `bytes` | How a bare `b` in a data size (`b`, `kb`, `Mb`, `gib`) is read: `bytes` (`8 Mb` is 8 MB) or `bits` (a lower-case `b` is bits, `B` bytes, so `8 Mb` is 1 MB). `Kib` to `Eib` in exactly that case, and rates such as `Mb/s`, are bits either way. Any other value means `bytes`. |
| `calorie_unit` | `kcal` | What `cal`, `calorie` and `calories` mean: `kcal` (the food calorie, 4184 J) or `small` (4.184 J). `kcal`, `Cal` and `food calorie` are always 4184 J. Any other value means `kcal`. |
| `timezone` | none | Zone for time answers, for example `Europe/Stockholm`. An unknown value adds a warning row to time answers and the system zone is used. |
| `time_format` | empty (language default, `F jS, Y, g:i:s a` in English) | Date format for time answers. |

## Languages

English, Spanish and Swedish packs for the result text are built into the binary (`Sources/CalcCore/LanguagePacks.swift`). Only the interface text is translated. The newer tools are English-only: the fraction, interest, pricing (discount, cost, price, plus-tax) and tip results, the calendar row labels (weekday, day of year, week number), the business-days subtitle, the time-zone warnings and the daylight-saving notes are English in every language, as are unit names, unit-type labels and currency names. Month and weekday names are localized for `es_ES` and `sv_SE`. To add a language, add a pack there with the same keys; a test checks that every pack has the same keys and placeholders as English.

## Develop

The tests need full Xcode, which provides XCTest. The Command Line Tools alone can build and package, but not run the tests.

```sh
swift build
swift test                   # 600+ tests; set RUN_LIVE=1 to include the live-network test
./.build/debug/calc "20% of 150"
Tests/golden/compare.sh      # exits non-zero on differences not in Tests/golden/approved_diffs.txt (query, tab, approved Swift output); compares the Swift output with recorded upstream outputs over a query corpus
CALC_BIN="$(swift build -c release --show-bin-path)/calc" zsh Tests/golden/compare.sh   # the same against an already built binary
```

CI (`.github/workflows/ci.yml`, macOS) runs SwiftLint, packages the workflow with `Packaging/build.sh` (ad-hoc signed, no notarization), lists the archive and verifies the signature of its `calc`, runs the golden comparison against that binary and runs `swift test`; any failure fails the job. It runs on pushes to `main`, on pull requests and on manual dispatch.

The code is a `CalcCore` library (tools, rates, formatting), a thin `calc` executable and an XCTest target. A tool returns `nil` for queries that are not its own, and the engine takes the first answer in this order: tip, VAT, percentage, discount and tax, compound interest, fractions, px/em/rem, data storage, time, radix, units, crypto, currency, colour, math.

The golden corpus in `Tests/golden/` holds outputs recorded from the upstream workflow; every difference from them was reviewed as an intended fix or addition.

## Known limitations

- A bare `pound` is a weight (`1 pound` gives kg and oz). It means sterling only with a money target (`100 pounds to usd`, `100 usd to pounds`), or as `£100` or `100 gbp`.
- Keywords typed alone (`frac`, `invest`, `tax`) and invalid interest inputs such as a negative rate return no rows.
- Changing the bundle id (`com.calculateanything.swift`) means Alfred imports this fork next to, not over, the upstream workflow; delete the old one.
- Rate sources are free services with no guarantee; if all are down you get cached rates labelled as stale, or an error if nothing was ever cached.
- Dates beyond about year 200,000 return "not a valid date".
- Month arithmetic clamps to the last day of the month (`2025-01-31 + 1 month` is Feb 28; upstream gives Mar 3).
- Bare 10- or 13-digit numbers are read as timestamps, as upstream does.
- Unit conversions show at least 8 decimals regardless of `decimals`, so small results keep their precision.
- Lab and lch print two decimals, so converting them back may differ by one in the last digit.

## License

MIT, as upstream. Original work copyright biati digital; see [LICENSE](LICENSE).
