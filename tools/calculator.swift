// calculator.swift: what the calculator takes from Tinycast's engine, compiled together with it:
//   E=<Tinycast>/Packages/CalculatorEngine/Sources/CalculatorEngine
// after `private` is taken from CalcScience.weights and CalcSubstance.gramsPerCup and CalcTimeZone has got
//   static var places: [String: String] { CountryZoneData.zones.merging(cities) { $1 }.merging(aliases) { $1 } }
//   mkdir -p build && cp tools/calculator.swift build/main.swift && swiftc -O -wmo -o build/calculator build/main.swift $(find $E -name '*.swift')
//   build/calculator tables > data/calculator.tsv
//   build/calculator answers < tests/calculator/answers.tsv    # the same queries, answered again
import Foundation

extension Foundation.Bundle { static let module = Bundle.main }

func row(_ fields: [String]) { print(fields.joined(separator: "\t")) }

// The tables both versions read: a line "#name", then its rows.
func tables() {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = .gmt

    print("#units")  // symbol, name, category, factor, offset, how it is written
    var units: [(UnitDef, [String])] = []
    for (name, unit) in CalcUnits.byName.sorted(by: { $0.key < $1.key }) {
        if let at = units.firstIndex(where: { $0.0 === unit }) { units[at].1.append(name) } else { units.append((unit, [name])) }
    }
    for (u, names) in units {
        row([u.symbol, u.name, u.category.rawValue, "\(u.factor)", "\(u.offset)", names.joined(separator: "|")])
    }

    print("#money")  // code, name, how it is written
    var money: [(CurrencyDef, [String])] = []
    for (name, def) in CalcCurrency.byName.sorted(by: { $0.key < $1.key }) {
        if let at = money.firstIndex(where: { $0.0 == def }) { money[at].1.append(name) } else { money.append((def, [name])) }
    }
    for (m, names) in money.sorted(by: { $0.0.code < $1.0.code }) {
        row([m.code, m.name, names.joined(separator: "|")])
    }

    print("#signs")  // sign, how the money is written
    for (sign, name) in CurrencyData.signs.sorted(by: { $0.value < $1.value }) { row([String(sign), name]) }

    print("#zones")  // the zone, the places that have its clock
    var zones: [String: [String]] = [:]
    for (name, zone) in CalcTimeZone.places { zones[zone, default: []].append(name) }
    for (zone, names) in zones.sorted(by: { $0.key < $1.key }) { row([zone, names.sorted().joined(separator: "|")]) }

    print("#cups")  // what is weighed, grams in a cup of it
    for (name, grams) in CalcSubstance.gramsPerCup.sorted(by: { $0.key < $1.key }) { row([name, "\(grams)"]) }

    print("#atoms")  // symbol, weight
    for (symbol, weight) in CalcScience.weights.sorted(by: { $0.key < $1.key }) { row([symbol, "\(weight)"]) }

    // Of each year the day (from 1) of the Chinese new year, the first of Ramadan, its last, Eid al-Fitr, Eid al-Adha, Hanukkah; 0 none.
    print("#moons")
    for year in 1900...2199 {
        let days = ["chinese new year", "ramadan", "ramadan end", "eid al fitr", "eid al adha", "hanukkah"].map { name in
            CalcHolidays.date(name, year: year, calendar: utc).map { utc.ordinality(of: .day, in: .year, for: $0)! } ?? 0
        }
        row([String(year)] + days.map(String.init))
    }
}

// Queries, one on a line. A line that starts with "@" is where the ones after it are asked: the time, the zone, the locale, the
// decimal and the grouping separator, the digits of the first group and of the others.
// Of each: itself, "=" answered, "!" a message, "-" nothing; the expression, what is under it, what is under the answer, the answer, what is
// copied; c it can go on, t it depends on the time; and with other separators the three texts so. What needs exchange rates has no answer.
func answers() {
    var now = Date(), calendar = Calendar(identifier: .gregorian)
    var format = CalcNumberFormat.english
    while let line = readLine() {
        if line.hasPrefix("@") {
            let f = line.dropFirst().split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            now = Date(timeIntervalSince1970: Double(f[0])!)
            calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: f[1])!
            calendar.locale = Locale(identifier: f[2])
            format = CalcNumberFormat(decimalSeparator: f[3], groupingSeparator: f[4].isEmpty ? nil : f[4], primaryGrouping: Int(f[5])!,
                secondaryGrouping: Int(f[6]).flatMap { $0 > 0 ? $0 : nil })!
            // The first day of the week (1 Sunday) and the days its first week of a year has go with the locale.
            row(["@" + f[0]] + f[1...6] + [String(calendar.firstWeekday), String(calendar.minimumDaysInFirstWeek)])
            continue
        }
        let line = String(line.prefix { $0 != "\t" })
        // In a region with money of its own an amount alone needs a rate.
        guard let r = CalcEngine.evaluate(line, now: now, calendar: calendar, rates: CurrencyRates(), region: "USD", format: format), r.rateFeeds.isEmpty else {
            row([line, "-"])
            continue
        }
        var fields = [line]
        func texts(_ p: CalcResult.Payload) -> [String] {
            switch p {
            case .value(let display, let copy): [display, copy]
            case .error(let message): [message, ""]
            }
        }
        fields.append(r.isActionable ? "=" : "!")
        fields += [r.expression, r.sourceBadge ?? "", r.targetBadge ?? ""] + texts(r.payload)
        fields.append((r.canChain ? "c" : "") + (r.usesCalendar ? "t" : ""))
        if format != .english {
            let l = format.localized(r)
            fields += [l.expression] + texts(l.payload)
        }
        row(fields)
    }
}

switch CommandLine.arguments.dropFirst().first {
case "tables": tables()
case "answers": answers()
default: print("calculator tables | answers")
}
