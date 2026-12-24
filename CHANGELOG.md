# Changelog

### 5.0.6

- New: a spaced `x` multiplies (`2 x 3`), digits grouped by spaces are one number in arithmetic (`1 000 + 1`), `√16` works (with a `√` keyword), a lone `0x1F`, `0b1010` or `0o17` shows its decimal value, and `what percent is 5 of 20` is answered. Text shaped like a phone number or date (`555 123-4567`) is not joined
- Fixed: `1 000/4` is 250, not the mixed number 1 and 000/4
- Changed: the workflow diagram reads left to right, in labelled columns with one copy step each

### 5.0.5

- Changed: Apple silicon only, which roughly halves the download; 5.0.4 is the last release for Intel Macs
- Fixed: the `-` keyword (`-2+3`) failed with a shell syntax error
- Fixed: stacked discounts report the combined percentage from the discounts themselves, so `20% then 10% off 0` says 28% instead of 100%, and halfway values such as `1% then 6.5%` round up to 7.44% at every price
- Fixed: a failed packaging build keeps the previous package
- Fixed: `_caclear` and its notification report a failure when the cache cannot be removed
- Changed: faster response per keystroke, by skipping tools that cannot match a query
- Changed: CI also lists the packaged archive and verifies the signature of its `calc`, and can be run manually
- Changed: corrected the README and issue templates; removed the old fork plan

### 5.0.4

- Changed: the workflow diagram is grouped and colored by category, and the author is lightningdocfd
- Fixed: a `%` modulus that only rounds to a whole number is no longer treated as that number (`2^100 % (7 + 1/3e16)` is 1.76), and the square root of a long perfect square is exact (`sqrt(2^200) - 2^100` is 0)
- Fixed: `est`, `cst`, `mst` and `pst` follow daylight saving like `edt` and `ET`, including the `timezone` setting; in the repeated autumn hour they mean the standard-time occurrence
- Fixed: tiny and huge values give answers where one exists (`2^(1e-400)` is 1, `5 % 10^400` is 5, `1e-400 + 1` is 1, `(1e308+1e308) - 1e308` is 1e+308, `sin(1e-320)` is 1e-320), very small typed numbers keep their digits, and otherwise the row says the value is too large or too small
- Fixed: values outside the Double range keep about 37 digits and an error bound (`ln(exp(1234567.5))` is 1,234,567.5, `((1e400+1.23e388)-1e400)/1e386` is 123, `3001!/3000!` is 3,001, `5 % sqrt(9^9^9)` is 5, `1e400 - 1e400` is 0); a result whose digits would be lost is reported as out of range instead of a wrong number, also for `%` (`1e300 % pi`) and for sums that drop a term (`(1e300+pi)-1e300`)
- Fixed: whole numbers combined with `+`, `-`, `*`, `^` and `!` stay exact up to about 20,000 digits for `%` and differences (`2^130 % 1000003` is 12,104, `100! % 7` is 0, `(1e300+7)-1e300` is 7)
- Fixed: `sin`, `cos` and `tan` of a large number use its exact digits (`sin(1e15/3)` is 0.34) or say the result is too large (`sin(116!)`) instead of showing a made-up value
- Fixed: a remainder or difference whose digits are unknown is no longer shown as 0 (`sqrt(2) % 1e-40`), and long sums of factorials respond quickly
- Fixed: with a standard abbreviation as the `timezone` setting, date arithmetic lands on the standard-time occurrence too (`time 2026-10-31 01:30 + 1 day`), and such expressions convert (`time 2026-10-31 01:30 + 1 day to utc`)
- Fixed: a spaced division in another term leaves fractions whole (`6 / 3 + 1 1/2 % 2/3` is 2.17); a discount a hair above 100% is invalid; `frac 1e19 / 1/100` says the result is too large
- Fixed: `100% off 1e-330` is 0; `1 1/2 x 2 / 3` is 1; `frac 1e00001` is 10; a space after `%` keeps modulo (`5% 1 1/2`)
- Changed: `(a) (b) 0` forms such as `(2) (3) 0` show "Invalid input" instead of nothing
- Changed: faster response per keystroke and a smaller download (built with `-Osize`)
- Changed: CI tests the packaged binary and runs SwiftLint; tests are grouped by topic
- Fixed: the package compiles with Swift toolchains older than 6.4, which lack the async `Result` initializer
- Changed: the packaged binary is stripped of symbols before signing, for a smaller download
- Changed: `Kib`, `Mib`, `Gib`, `Tib`, `Pib` and `Eib` in exactly that case are bits even with `size_b_unit=bytes` (`1 Gib to MiB` is 128 MiB, `1 Gib to Mib` is 1,024 Mibit); other spellings such as `gib` and `Gb` are unchanged
- Fixed: a sum of fractions with a decimal or scientific-notation operand shows the plain number instead of a fraction, with its fractions still grouped (`1e5 + 1/2 + 1/3` is 100,000.83, `1/2 / 1/4 + 0.5` is 2.5)
- Fixed: fractions stay grouped next to anything the exact fraction parser cannot take: very large, small or long terms, thousands separators, suffixes, functions, powers and percents (`1/2 / 1/4 + 1e-20` is 2, `1/2 / 1/4 + 1,000` is 1,002, `1/2 / 1/4 + sqrt(4)` is 4)
- Fixed: ` x ` multiplies next to a single fraction too (`1/2 x 3 + 1` is 2.5), and `3/4 of 1,000` is 750
- Fixed: typed decimals below 1e13 keep digits a Double cannot hold (`9999999999999 + 0.0001` with `decimals=4` is 9,999,999,999,999.0001), and the raw copy keeps every such digit
- Fixed: a negative overflow to a fractional power is plain "Invalid input" (`(-1e308 - 1e308)^0.5`)
- Fixed: typed digits stay exact through `+`, `-`, `*`, whole-number powers and terminating whole-number division, up to 38 significant digits (`3 * 9007199254740993 % 2` is 1, `99999999999999.99 + 0` is 99,999,999,999,999.99); `floor`, `ceil` and `round` use them too, and the raw copy keeps digits a Double cannot hold (`9007199254740993 + 0`)
- Fixed: products, quotients and powers may leave the Double range part way through (`2 * 1e400 * 0` is 0, `1e-400 * 1e300` is 1e-100, `10^400 / 10^399` is 10); a final result outside it is still "Result is too large" or "too small"
- Fixed: incomplete or unsupported input after an out-of-range number gives no result, as with ordinary numbers (`1e300 * (1e-400) 2`)
- Fixed: an out-of-range operand outside a function's domain is plain "Invalid input" (`sqrt(-1e308 - 1e308)`, `(-1e400)!`), and `0^-1e400` is "Cannot divide by zero"

### 5.0.3

- Fixed: a postfix `%` after an out-of-range literal scales its exponent (`1e300 * 1e-400%` is 1e-102, `1e-300 / 1e-400%` is 1e+102), an implicit `(2)` may follow it (`1e300 * (1e-400)(2)` is 2e-100), and a large mantissa folds into the exponent first (`1e300 * 10000000000e-400` is 1e-90)
- Fixed: `%` on an integer typed past 2^53 uses its typed digits (`9007199254740993 % 2` is 1); `1e-323% of 1e308 + 0` keeps 9.88e-18 instead of 0
- Fixed: converting a typed ISO date and time keeps the clock-change note (`2026-03-08T02:30:00 in tokyo` says 02:30 does not exist); `time tomorrow in bogussville` says "Unknown time zone" as a typed date does; date validation uses the parser's ISO grammar, so `2026-02-29T12:00.5Z` is "Enter a valid date"
- Fixed: tip, interest and pricing queries accept the `a$`, `c$` and `ca$` dollar prefixes in any case (`a$100 plus 8% tax` is Total 108, `tip C$100 at 15%` is Total 115)
- Fixed: VAT checks only the rows it shows (`vat 1e308 - 100%` is 5e+307 instead of invalid input); inclusive VAT is amount × rate / (100 + rate), so `vat 1e15 incl 1e-15%` contains 0.01 instead of 0; `vat -0+vat 21%` is the same as `vat 0+vat 21%`
- Fixed: `N% of M` multiplies before dividing by 100, so a tiny percent of a huge amount keeps its value (`1e-323% of 1e308` is about 9.88e-18 instead of 0)
- Fixed: fraction exponents cancel trailing zeros first (`frac 10e-19` and `frac 1.0e-18` are 1/1000000000000000000, `frac 0e-30` is 0) instead of invalid input
- Fixed: a signed fraction or mixed number in a spaced division is a fraction query (`1/2 / -1/4` is -2 instead of -0.125, `10 / -2 1/2` is -4 instead of nothing)
- Fixed: an implicit product that underflows or overflows reports "Result is too small" or "too large" (`1e-200(1e-200)`) instead of 0
- Fixed: multiplying or dividing by a typed number outside the Double range gives the in-range result (`1e-300 / 1e-400` is 1e+100, `1e300 * 1e-400` is 1e-100) and otherwise labels the result's own range; an out-of-range left operand (`1e-400 * 1e300`) is still too small
- Fixed: modulo reads each operand on its own, typed digits for a typed number and the exact value for a long computed one (`1e23 % 1000000000000001` is 999,999,900,000,001, `2^64 % 0.7` is 0.6)
- Fixed: a subnormal result or setting no longer crashes the workflow (`1e-320 m to m`, `vat 100` with `vat_percentage=1e-323`)
- Changed: the math parser caps recursion at 62 usable nesting levels (limit 64), counting parentheses, function calls, `^` chains, and unary signs, to keep debug builds within the stack limit
- Added: a relative day converts to time zones as a typed date does (`tomorrow in tokyo` is this time tomorrow, `monday in tokyo` is Monday's midnight in your zone, shown in Tokyo)
- Fixed: an ISO date that does not exist shows "Enter a valid date" with fractional seconds or an offset too (`2026-02-29T12:00:00Z`, `2026-02-29T12:00:00.5+02:00`)
- Fixed: interest, tip and pricing queries accept the newer currency signs (`₽1000 at 5% for 10 years`, `1000 ₽ plus 8% tax`, `₹`, `₩`, `₺`, `₪`, `₦`, `₴`, `₱`, `₡`) and `rub`
- Changed: for `vat 121 incl 21%` (and `inc`, `incl.`) the middle row is the VAT the amount contains (`VAT of 121 = 21`) instead of VAT added on top (25.41); `excl` is unchanged
- Fixed: `inc.` reads as inclusive (`vat 100 inc. 21%`, `100 inc. vat 21%`); `vat -0` is the same as `vat 0` instead of invalid input
- Fixed: a mixed number on either side of a spaced division is a fraction query (`1 1/2 / 2` is 3/4, `10 / 2 1/2` is 4, `(1 1/2) / (1/2)` is 3); `frac 1e-99999` and other exponents past four digits are invalid input instead of nothing
- Fixed: large results no longer show decimal places finer than Double precision (`1e15/7` shows 142,857,142,857,142.8 instead of a made-up .84)
- Fixed: modulo of whole numbers whose digits run past 15 significant figures uses the exact value (`2^64 % 10` is 6, `2^60 % 7` is 1); typed values such as `1e23 % 3` still use their decimal digits
- Fixed: a result that underflows to 0 is "Invalid input" with "Result is too small" (`10^-400`, `exp(-1000)`, `1e-200 * 1e-200`, `1 + 2^-2000`, `1e-1000 + 1`), and dividing by one is "Result is too large" (`1 / 1e-1000`, `1/0.1^400`) instead of "Cannot divide by zero"; a sum that overflows is "Result is too large" (`1e308+1e308`, so `1 / (1e308+1e308)` is too small instead of 0), and a NaN result is plain "Invalid input"
- Added: CI runs `Tests/golden/compare.sh` against the release binary and `Packaging/build.sh`; `compare.sh` takes an already built binary in `CALC_BIN`
- Fixed: a spaced division of mixed numbers is a fraction query (`2 1/2 / 1 1/4` is 2); fractions accept scientific notation (`frac 1e-5` is 1/100000) and one too large for exact 64-bit fractions (`frac 1e-20`, `frac 1e20`) is invalid input instead of nothing
- Fixed: amounts from 1e13 up keep their cents (`123456789012345.67 + 0` shows 123,456,789,012,345.67 instead of 123,456,789,012,346; `99999999999999.99 + 0` shows the nearest double, 99,999,999,999,999.98, instead of 100,000,000,000,000)
- Fixed: a provider or cached rate too small to invert (such as 1e-320) is dropped instead of making conversions return nothing; a huge, infinite or NaN rates deadline passed to `RatesService` no longer traps
- Fixed: a date that does not exist shows "Enter a valid date" in arithmetic and zone conversions too (`2026-02-30 + 1 day`, `feb 30 + 1 day`, `2026-02-30 02:30 to utc`, `3pm on 2026-02-30 est to tokyo`, `what day is 2026-02-29 3pm`); a day outside 1 to 31 next to a month word (`40 oct`, `32 dec`, `may 0`) is no longer claimed as a date; `hours until tomorrow` and `since yesterday` count from or to midnight, as a typed date does
- Added: `time 2026-03-01 in tokyo` converts midnight of that date in your zone to the target zones
- Changed: in data sizes a bare `b` is bytes by default (`8 Mb to MB` is 8 MB, `8 b to B` is 8 B); the new `size_b_unit` setting set to `bits` reads a lower-case `b` as bits and `B` as bytes (`8 Mb to MB` is 1 MB). Rates such as `Mb/s` stay bits
- Changed: `cal`, `calorie` and `calories` are the kilocalorie (4184 J) by default, as `kcal` and `Cal` are; the new `calorie_unit` setting set to `small` makes them 4.184 J
- Changed: `c$` is the Canadian dollar (was the Nicaraguan córdoba, still `nio`); `ca$` (CAD), `a$` (AUD) and `₽` (RUB) are recognised
- Changed: an overflow in arithmetic is still "Invalid input" but its subtitle says "Result is too large" (`10^400`, `1e308*10`, `171!`, `1e1000 + 1`) or "Result is too small" when dividing by such a number (`1/10^400`, `1 + 17/(45^256)`), in English, Spanish and Swedish
- Fixed: modulo of whole numbers above 2^53 uses the typed decimal digits (`1e23 % 3` is 1, `1e23 % 7` is 5); the math depth-cap test no longer crashes when run on its own
- Changed: `vat 121 incl 21%` and `121 incl vat` (also `inc`, `incl.`) show all three rows led by "minus VAT", since the amount already includes VAT, as `108 incl 8% tax` does; `excl`, `exc`, `excl.` and `ex` show all three rows led by "plus VAT"; a spaced sign, `with` or `without` still shows one row
- Fixed: a sign glued to a VAT rate is kept (`vat 100 -10%` is a rate of -10%, as `vat 100 at -10%` is); `vat -100` is invalid input
- Fixed: `hours until today`, `minutes until today` and `hours until christmas` on Christmas keep "ago" for the hours already gone (a date-only today is still `0 days`); `days since 2027-01-01` and other since-a-future-date counts read "in 13 days"; `start of next minute`, `end of last minute` and `start of this second` bound the minute or second instead of the whole day
- Fixed: a date that does not exist (`2026-02-30`, `feb 30`, `what day is feb 29 2026`, `days until 2026-02-30`, `days between 2026-02-29 and 2026-03-01`, `business days until 2026-04-31`) shows "Enter a valid date" instead of a math result or nothing
- Fixed: `vat 100 - 21%` and `vat 100 + 21%` show only the minus or plus row; `1 + 17/(45^256)` is invalid input instead of 1; `2rem to px base -1px` and `tip 50 at 15% for 99999999999999999999 people` show invalid input instead of nothing; `200% off 50` and `-10% off 50` are invalid input, as stacked discounts are; zero-width spaces, byte order marks and direction marks are ignored and an en dash (`2 – 1`) is a minus sign
- Fixed: a bare `tomorrow` or `yesterday` against a date with no clock time is a whole day (`days between tomorrow and christmas` is 4 days on 20 December, `hours between 2026-12-20 and tomorrow` is 24 hours); a year-less `feb 29` is the next leap day in every time query (`time feb 29`, `what day is feb 29`, week number, `+ 1 day`); `what day is 2026-02-29` shows "Enter a valid date"
- Fixed: `vat 100 + vat 5%` and `vat 100 - vat` honour the sign and rate (one row, as `100 + vat 5%` does); `cost 0 markup 50%` and `price 100 margin 100%` give results instead of invalid input; the effective-rate row copies the 4 decimals it shows; `1em to px base 0` and `tip 85 at -10%` show invalid input; `tan(pi/2)` is invalid input instead of 1.6e16; `5 Mb/s to MB/s`, `kb/s`, `Gb/s`, `Tb/s` convert (small `b` bits, capital `B` bytes); `50% % 3` and `15% of 80 + 1` evaluate
- Changed: the package now builds in Swift 6 language mode with strict concurrency; building from source needs the Swift 6.0 toolchain (Xcode 16 or later). The workflow itself still runs on macOS 12 and later
- Changed: internal cleanups (shared currency-stripping helper, removed unused code and force-unwraps)
- Fixed: crashes on non-ASCII digits and fullwidth hex; business-day hang in skipped-day zones; ISO offset validation; fractional-second timestamps
- Fixed: SI prefix case (mPa vs MPa, Mm vs mm), bit vs byte case (Mb, Mib), calorie factor, exact modulo, fraction overflow, composite unit carry (`kg lb`, `ft in`), overflow shown as scientific notation or invalid input
- Fixed: rates cache races (per-symbol timestamps, file lock, bounded wait), validation of provider values, per-pair stale labels
- Added: stale-while-revalidate background refresh, until/since months and years, start/end of named periods, multi-hop zone conversion, holidays, implicit multiplication, hex literals, inverse trig, data rates, byte rates
- Added: CI workflow, golden-corpus XCTest with an approved-differences list, optional notarization in `Packaging/build.sh`
- Fixed: upper-case unit spellings (`10 KM to MI`, `5 MM to IN`, `1 MS to S`) convert again; symbols whose case makes the SI prefix unclear (`Ms`, `pA`, `Nm`) show an "Ambiguous unit" row instead of nothing; `ML`/`Ml` read as megalitre; `1 Gm 1 Mm to m` and `-5 ft 3 in to cm` compounds work; bare `5 MJ` shows conversions
- Fixed: time amounts with a decimal comma (`time +1,5 days`), chained offsets (`time +1 week 2 days`), `end of <day>` when midnight is skipped by DST, a note on a date the zone skipped, `3pm on <date> <zone> to <zone>`, and business days that count today, `feb 29` and skipped days correctly
- Fixed: typing `--refresh` into a calc keyword no longer runs a refresh and prints plain text; script filters call `./calc -- "$1"` and `calc` stops reading flags after `--`
- Fixed: scientific results follow the decimal-comma setting; `sin(pi)`-style float noise shows 0; `1e30 % 0.1` and other modulo with a huge quotient are exact; hex sums stay exact through Int64 overflow; `20%^2`; `1e-8 lakh`; the largest finite value no longer formats as `inf`; tiny crypto amounts show in scientific form instead of 0; `kr` works for coins and an offline `kr` query shows one error
- Fixed: fraction sums whose reduced denominator fits no longer fail (`frac 1/4000000000000000000 + 1/6000000000000000000`); compound interest at tiny rates keeps its interest; huge LCH hues wrap; negative data sizes (`-5 GB to MB`) convert; `Box` requires a `Sendable` value
- Fixed: `Tests/golden/compare.sh` build path and exit status; issue templates no longer ask for API keys; README quarantine step is scoped to this workflow
- Fixed: `100 + 20% * 50` is 110 (a percent followed by `*` or `/` is a plain fraction); `sin`/`cos` of arguments of 1e9 and above are no longer zeroed; `0x20000000000000 + 0x1` copies the exact sum; `1e308 + 10%` and `1e308 EUR to GBP` no longer overflow; the largest finite value copies as a finite number; the raw copy keeps up to 12 decimals when `decimals` is 12; `0.000000000000001 to fraction` works
- Fixed: `1 mWh to Wh`, `1 meV to eV` and `1 Mbar to bar` read the case-sensitive SI prefix (also `keV`, `GWh`); `1 PS to kW` is metric horsepower again; whole-and-remainder rows use the unrounded value (`5 ft 10 in` shows `5 ft, 10 in`); spaced symbols such as `m m` are no longer merged into `mm`; tiny unit results show 9 significant digits instead of 4
- Fixed: tiny amounts survive the lakh/crore and compound-unit rewrites (`1e-20 lakh`, `0.000000000000001 km 0.000000000000001 m to pm`); `10 lakh to crore, lakh` works
- Fixed: a bare holiday that has passed this year (`new year` in December) means the next one; accented city names (`zürich`, `são paulo`) and `Etc/UTC`, `Etc/GMT+5` resolve; `today - -1 days` is no longer read as a difference between two dates; `start of hour` respects half-hour clock changes (Lord Howe); the `v` and `u` format letters show fractional seconds
- Fixed: `calc --refresh --check` fails when fiat is unavailable but crypto succeeded, and when the cache cannot be written; a coin price too small to invert no longer blocks caching the others; the fiat fetch returns by its deadline even if a request ignores cancellation; a slower request no longer overwrites a newer fiat quote another request just cached; `1 BTC to USD, ETH` shows the USD row when ETH has no price; repeated currency targets show once
- Fixed: optional notarization submits the workflow zip itself rather than a zip wrapping it
- Changed: a percent followed by `*` or `/` after `+` or `-` is now a plain fraction of the term, not a percent of the left side: `100 - 20% * 2` is 99.6 (was 60) and `100 + 20% / 2` is 100.1 (was 110)
- Fixed: spaced compound symbols `1 ft lb to j`, `1 kg f to n` and `1 kW h to J` convert again (a lone SI prefix letter spaced off a base symbol, `m m`, `k m`, is still not merged); `kbar` converts; results show `Wh`, `kWh`, `MWh`, `eV`, `MeV`, `kJ`, `MJ`, `kW` instead of internal ids (`2 kWh` shows `7.2 MJ`)
- Fixed: `vat 1e308` and `1e308 f to c` no longer overflow; an overflowing literal such as `1e1000 + 1` shows "Invalid input"; `0xFFFFFFFFFFFFFFFF - 0xFFFFFFFFFFFFFFFE` titles the exact sum it copies; raw copies of results below 0.1 keep ten significant digits (`1/7*1e-5` copies 0.000001428571429); `1 VND to BTC` shows the tiny rate in scientific form instead of 0; the feet-and-inches row of huge values is exact (`1e15 in to ft` shows `4 in`) and is left out when the amount is too large to have one
- Fixed: `today - -1 days` and `today + -1 days` give the shifted date; two year-less days more than half a year backwards mean the later one's next occurrence (`christmas to new year` on 26 December is 7 days); `days until <date> <time>` counts whole elapsed days, as the `until` Total days row does
- Fixed: `calc --refresh --check` fails when a cache file could not actually be written (a directory in its place, an unusable data directory, or a cache lock held past its wait); a read-only cache file that is replaced successfully no longer reports a failure
- Fixed: `32 f to c` is exactly `0 c` (Celsius and Fahrenheit convert directly); `5 MM To IN` reads the mixed-case stop word; `10 N m` shows "Ambiguous unit" as `10 Nm` does instead of reading nanometres; `MB/s`, `kB/s`, `GB/s` and `TB/s` are byte rates; bare `kbar` and `mbar` show default conversions; the typographic minus `−` (U+2212) subtracts
- Fixed: `today - - 1 days` accepts a space after the amount's minus sign; two year-less days are put in the same year before the half-year rule, so `new year to christmas` and `jan 1 to christmas` both give 358 days; `days until <time>` under an hour away shows minutes instead of `0 hours`; `hours between <date> and <date>` works and lists total hours first
- Fixed: a long run of spelled date offsets followed by unknown text (`time today - 1 day 1 day ... zz`) no longer hangs; `10 N m` and `10 N m to in` now really show "Ambiguous unit N m"; all-caps byte rates (`5 MB/S TO MBPS`) convert; no-break, narrow no-break and thin spaces read as spaces
- Fixed: a percent glued to its number before a parenthesis multiplies (`20% (5)` is 1, `100 + 20%(2)` is 100.4) while spaced `20 % (5)` stays modulo; `100 % 20%` is modulo by 0.2; `vat 100 at -10%` uses the negative rate (`-100%` is invalid input); `cost 60 price 0` has no margin row
- Fixed: two year-less days go into the earlier of their years, so a holiday rolled to next year comes back (`halloween to christmas` on 20 December shows this year's dates; `new year to christmas` shows 1 January to 25 December of this year) and a typed Feb 29 is never moved to Feb 28; `days between feb 29 and mar 1` in a common year uses the next leap year; `start of minute` and `start of second` work; `today` and `tomorrow` on both sides of a difference are whole days (`hours between today and tomorrow` is 24 hours)
- Changed: `Tests/golden/approved_diffs.txt` stores each approved query with its approved Swift output, so a changed output for an approved query fails the golden checks

### v4.0.7

- Fixed: Removed old file from process

### v4.0.6

- Improved: Percentages matcher
- Improved: Added RMB alias of CNY
- Fixed: Updated currency conversion error output
- Fixed: Updated cryptocurrency conversion error output
- Fixed: Updated API Key description in config window

### v4.0.5

- Fixed: rerun was returning false to Alfred and caused an issue in some cases

### v4.0.4

- Improved: Display error message if no API key is set
- Improved: Minor bug fixes

### v4.0.3

- Improved: exchangeratehost now requires an API key so it has been removed in favor of Fixer.io, there's no point in maintaining two different services if both require user registration to get an API key
  
### v4.0.2

- Fixed: Missing normalizer_normalize on certain PHP installations

### v4.0.1

- Improved: Workflow description now includes more examples
- Fixed: Not able to convert to multiple default currencies if the first default currency is the same as the input currency
- Fixed: Some users were not able to use currency conversion, depending on their PHP installation
- Fixed: Time keyword not working in PHP 8.2+
- Fixed: Time keyword not grabbing the new config value for Alfred 5

### v4.0.0

- New: Now the workflow uses the new Alfred 5 Configuration window
- New: Now you can convert from fiat currency to crypto currency
- New: Now you can convert from crypto currency to fiat currency
- New: Now you can use negative numbers for example `-25F to C`
- New: Now you can use numbers starting with dot for example `.250km to meters`
- New: Added new language: Swedish
- New: Added new option to configure the decimals separator to support multiple inputs
- New: Added new option to configure the number of decimals in currency conversions
- New: Added new option to configure the number of decimals in cryptocurrency conversions
- New: Added new option to configure the output format of numbers
- New: Added keyword _clear to clear all workflow cache
- Improved: Unit conversion works a lot better and the code was reduced a lot
- Fixed: Time keyword not working with certain PHP versions
- Fixed: Binary mode not working for data storage conversions
- Removed: Auto updater was removed as Alfred 5 will handle future updates
- Removed: The old key `ca` to configure the workflow is removed
- Removed: Convertor library was removed
- Many fixes and improvements to list them all.
  
### v3.5.0

- Changed: Currency conversion is prioritized over cryptocurrencies, there`s thousands of useless cryptocurrencies and some use the same code, for example British Pound and Crypto Good Boy Points both use the code GBP, now if you try to convert 100 GBP it will default to British Pound, you can still configure it to use the crypto if you prefer it that way
- Fixed: Crytocurrency to currency noy working correctly when the currency cache was expired

### 3.4.0

- New: You can now provide a workflow variable to define the duration of the currencies cache
- New: Support for more cryptocurrencies, up to 5,000
- New: You can also define custom cryptocurrencies
- Updated: Fixer.io API now uses API Layer, the workflow will check your API key to make sure the correct endpoint is used.
- Improved: Now the workflow shows a message when it's updating currency and cryptocurrencies rates
- Improved: Replaced file_get_contents with curl for some operations
- Fixed: datastorage_force_binary was not working as expected
- Fixed: No output in cryptocurrencies when "from" and "to" were the same
- Fixed: Error on updater not working correctly with some PHP versions

### 3.3.0

- Updated dependencies

### 3.2.0

- New: Added Power units w, kw, ps, and hp.
- New: Added knot
- Improved: Fixer API error handling
- Fixed: Time errors caused by workflow missing user configuration
- Fixed: Currency format error

### 3.1.1

- Improved: Mac OS Monterey support
- Fixed: Support vat percentage with decimals
- Fixed: Spelling error

### 3.0.2

- Changed: Time keyword changed to "argument required" to not display results when not required
- Improved: Configuration menu, when entering to a submenu now you can go back to the main menu instead of closing Alfred
- Improved: Updates message in results
- Improved: Previous settings migration
- Fixed: Round units conversion

### 3.0.1

- New: Quart now defaults to US Quart (0.946353 Liters) to mimic the same results as other converters. You can sill type `1 uk quart in liter` or `1 ukqt in liter` or `1 us quart in liter`
- Improved: Decimals formatting
- Improved: Added eurs keyword
- Fixed: Temperature conversion not working
- Fixed: Cache folder not created for new installations
- Fixed: Forgot to change the name of a env variable after a PR in time conversions

### 3.0.0

- New: Now the Workflow settings are saved in the workflow variables, if you configure alfred to use Dropbox now the settings of the workflow will also be synced. Existing config will be converted automatically on update.
- New: Added support for data storage: Byte, Kilobyte, Megabyte, Gigabyte, Terabyte, Petabyte, Exabyte, Zettabyte, Yottabyte, bit, Kibibyte, Mebibyte, Gibibyte, Tebibyte, Pebibyte, Exbibyte, Zebibyte, Yobibyte.
- New: Added US Gallon in Volume conversions
- New: Added Fluid Ounces in Volume conversions
- New: Gallon now defaults to US Gallon (3.78541 Liters) to mimic the same results as other converters. You can sill type `1 uk gal in liter` or `1 ukgal in liter` `1 uk gallon in liter` or `1 us gal in liter`
- New: Pint now defaults to US Pint (0.473176 Liters) to mimic the same results as other converters. You can sill type `1 uk pint in liter` or `1 uk pint in liter` `1 uk pt in liter` or `1 us pint in liter`
- New: Added stopword `as` so you can type `1 kilometer as meters` or `1km as m`, etc.
- New: Added stopword `en` (spanish) so you can type `1 kilometro en metros` or `1km en m`, etc.
- New: When downloading rates the workflow will rerun it's query to update the results
- New: The workflow was restructured and some parts were rewritten
- New: Added millas, milla, miles, mile, keywords so you can type `4 miles in feet`
- New: Updated documentation and examples
- Improved: Updater, now displays notifications using alfred and will also notify you in the results
- Improved: Updated translations
- Improved: Added space between number and unit/currency for better readability
- Improved: Removed some dependencies
- Fixed: Subtitle not formatted according the currency locale in crypto conversions
- Fixed: Error in subtitle for time conversions (milliseconds)
- Fixed: Incorrect Time Unit Conversion
- Fixed: Incorrect crypto conversion when downloading updated currency rates
- Fixed: crypto currencies result now displays default workflow icon instead of an empty space

### 2.1.0

- New: Removed exchangeratesapi as it now requires an API Key
- New: Added exchangerate.host
- New: Improved configuration. Now displays a list of time zones to choose from
- New: Improved configuration. Now displays a list of currencies to choose from
- New: Improved configuration. Now displays a list of languages to choose from
- Fixed: Unable to run/save configuration on certain cases

### 2.0.4

- New: Improved natural language for percentages 40 as a % of 50 = 80%, 20 is what % of 50 = 40%
- Fixed: Modifier keys for units (command key to copy value without format)
- Fixed: Modifier keys for percentages (command key to copy value without format)
- Fixed: Percentages now working even if there are no spaces in the query (6000-10%)
- Fixed: An error in vat calculation that when pressing enter the wrong value was copied to clipboard

### 2.0.3

- New: Improved currency conversion speed.
- New: You can use quick calculations for VAT.
- New: Added calculate clear to easily clear the workflow cache, settings or both.
- Changed: Vat action modifiers to be the same as currency, etc.
- Fixed: months to year calculation
- Fixed: updater error causing the workflow to not work

### 2.0.2

- Changed: standard output for percentage calculations
- Fixed: Error that prevented the conversion of some units
- Fixed: unit conversion displaying null in Alfred
- Fixed: vat calculations not able to use natural language
- Improved: Detection of units
- Improved: Detection of percentages
- Improved: Language translations

### 2.0.1

- New: Improved actions modifiers, more info in the docs.
- Fixed: Error when saving base currencies

### 2.0.0

- New: Complete rewrite to be more maintainable and extendable
- New: Added cryptocurrencies support
- New: Actions mofidiers, you can press CMD or option to copy the value in different formats
- New: Display exchange rate conversions in multiple currencies at once
- New: Added new workflow updater

### 1.0.7

- Fixed a bug where some configuration was saves in lowercase causing some problems with dates and currency formatting

### 1.0.6

- New: pixels, em, rem, pt calculations example: 12px or 12px to em or 12px to rem or 12px to pt
- New: Added today + X workdays
- Updated translations
- Fixed currency now works correctly with decimals and commas
- Fixed some units conversion not working

### 1.0.5

- New: Added new way to configure the workflow
- New: Added OneUpdated for automatic updates
- Fixed percentage calculation error
- Improved decimal places to ignore last 0 for example 17.50 becomes 17.5
- Improved the workflow, cleaning and removing nodes and code

### 1.0.4

- Fixed speed calculations not working

### 1.0.3

- Changed currency cache expiration to 2 hours for fixer.io and 12 hours for exchangerates

### 1.0.2

- Added support for fixer.io
- Some cleanup

### 1.0.1

- FIXED Decimal pints to display values correcly from currencies
- FIXED currency conversions to base currency always displayed the $ symbol
- FIXED currency conversions from base currency eur to EUR triggered error

### 1.0.0

- Initial release

## License

This project is licensed under the MIT License. See [LICENSE.md](LICENSE.md) for details.
