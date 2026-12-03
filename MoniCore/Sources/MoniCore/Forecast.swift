import Foundation

public enum FortnightSchedule: String, CaseIterable, Codable, Identifiable {
    case semimonthly = "15 y último día del mes", every14 = "Cada 14 días", every15 = "Cada 15 días"
    public var id: String { rawValue }
}

public struct PaySchedule: Codable, Equatable {
    public var fortnight: FortnightSchedule = .semimonthly
    public var weeklyAnchor: Date = .now
    public var fortnightAnchor: Date = .now
    public var monthlyDay = 31

    public init() {}

    public func dates(in month: Date, frequency: PayFrequency, calendar: Calendar = .current) -> [Date] {
        guard let interval=calendar.dateInterval(of: .month,for: month),
              let range=calendar.range(of: .day,in: .month,for: month) else { return [] }
        let start=interval.start
        func at(_ day: Int) -> Date { calendar.date(byAdding: .day,value: day-1,to: start) ?? start }
        if frequency == .monthly { return [at(max(1,min(monthlyDay,range.count)))] }
        if frequency != .weekly && fortnight == .semimonthly { return [at(15),at(range.count)] }
        let step=frequency == .weekly ? 7 : fortnight == .every14 ? 14 : 15
        let anchor=calendar.startOfDay(for: frequency == .weekly ? weeklyAnchor : fortnightAnchor)
        let distance=calendar.dateComponents([.day],from: anchor,to: start).day ?? 0
        let first=1+(step-distance%step)%step
        return stride(from: first,through: range.count,by: step).map(at)
    }

    public func period(reference: Date, frequency: PayFrequency, calendar: Calendar = .current) -> PayWindow? {
        let day=calendar.startOfDay(for: reference)
        guard let current=calendar.dateInterval(of: .month,for: day)?.start,
              let previous=calendar.date(byAdding: .month,value: -1,to: current),
              let next=calendar.date(byAdding: .month,value: 1,to: current) else { return nil }
        let candidates=dates(in: previous,frequency: frequency,calendar: calendar)+dates(in: current,frequency: frequency,calendar: calendar)+dates(in: next,frequency: frequency,calendar: calendar)
        guard let start=candidates.last(where: { $0 <= day }),let after=candidates.first(where: { $0 > day }),
              let before=calendar.date(byAdding: .day,value: -1,to: start),
              let end=calendar.date(byAdding: .day,value: -1,to: after) else { return nil }
        return PayWindow(start: start,end: end,previous: before,next: after)
    }
}

public struct PayWindow {
    public let start: Date
    public let end: Date
    public let previous: Date
    public let next: Date

    public func key(currency: Currency,frequency: PayFrequency,calendar: Calendar = .current) -> String {
        let parts=calendar.dateComponents([.year,.month,.day],from: start)
        return "\(currency.rawValue):\(frequency.rawValue):\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}

public struct ForecastDraft: Codable, Equatable {
    public var salary: MinorUnits
    public var extra: MinorUnits
    public var marked: [UUID]
    public var amount: MinorUnits { salary+extra }
    public init(salary: MinorUnits = 0,extra: MinorUnits = 0,marked: [UUID] = []) {
        self.salary=salary
        self.extra=extra
        self.marked=marked
    }
    var valid: Bool {
        (0...MoneyInput.maximum).contains(salary) && (0...MoneyInput.maximum).contains(extra) && amount <= MoneyInput.maximum
    }
}

public struct PortfolioDebt {
    public let name: String
    public var balance: MinorUnits
    public let rate: Int64
    public let minimum: MinorUnits
    public init(name: String,balance: MinorUnits,rate: Int64,minimum: MinorUnits) {
        self.name=name
        self.balance=balance
        self.rate=rate
        self.minimum=minimum
    }
}

public struct PortfolioEstimate {
    public let months: Int
    public let interest: MinorUnits
    public let order: [String]

    public static func project(accounts: [PortfolioDebt],extra: MinorUnits,snowball: Bool) -> PortfolioEstimate? {
        guard !accounts.isEmpty, accounts.allSatisfy({ $0.minimum>0 && $0.balance>0 && (0...100_000).contains($0.rate) }),
              extra>=0 else { return nil }
        var debts=accounts.sorted {
            if snowball { return $0.balance == $1.balance ? $0.rate > $1.rate : $0.balance < $1.balance }
            return $0.rate == $1.rate ? $0.balance < $1.balance : $0.rate > $1.rate
        }
        let budget=debts.reduce(extra) { $0+$1.minimum }
        var interest: MinorUnits=0
        for month in 1...600 {
            var available=budget
            for index in debts.indices {
                let balance=debts[index].balance
                guard balance<=Int64.max/100_001 else { return nil }
                let cost=(balance*debts[index].rate+60_000)/120_000
                guard interest<=Int64.max-cost else { return nil }
                interest+=cost
                debts[index].balance+=cost
                let amount=min(debts[index].balance,debts[index].minimum)
                debts[index].balance-=amount
                available-=amount
            }
            for index in debts.indices {
                let amount=min(available,debts[index].balance)
                debts[index].balance-=amount
                available-=amount
            }
            if debts.allSatisfy({ $0.balance==0 }) { return PortfolioEstimate(months: month,interest: interest,order: debts.map(\.name)) }
        }
        return nil
    }
}
