import Foundation

public enum SurplusPreset: String, Codable, CaseIterable, Identifiable {
    case emergency = "Más para Emergencias", balanced = "Equilibrado", investment = "Más para Inversión"

    public var id: String { rawValue }
    var emergencyShare: MinorUnits {
        switch self {
        case .emergency: 8_000
        case .balanced: 6_000
        case .investment: 3_000
        }
    }
}

public struct SurplusOptions: Codable, Equatable {
    public var preset: SurplusPreset = .balanced
    public var personalShare: MinorUnits = 2_000
    public var personalCap: MinorUnits = 0
    public var free: MinorUnits = 0
    public var emergencyTarget: MinorUnits = 0
    public var pauseInvestment = false

    public init() {}

    var valid: Bool {
        (0...10_000).contains(personalShare) && [personalCap, free, emergencyTarget].allSatisfy {
            (0...MoneyInput.maximum).contains($0)
        }
    }
}

public enum SurplusBucket: String, CaseIterable, Identifiable {
    case personal = "Gastos personales", emergency = "Emergencias", investment = "Inversión"
    public var id: String { rawValue }
    public var category: BudgetCategory {
        switch self {
        case .personal: .personal
        case .emergency: .savings
        case .investment: .investment
        }
    }
    public var destination: Destination {
        let digit = self == .personal ? 1 : self == .emergency ? 2 : 3
        return Destination(.rule, UUID(uuid: (0,0,0,0,0,0,64,0,128,0,0,0,0,0,99,UInt8(digit))))
    }
}

public struct RepartitionChange: Codable, Equatable {
    public var reason: String
    public var date: Date
    public var before: MinorUnits
    public var after: MinorUnits

    public init(reason: String, date: Date = .now, before: MinorUnits, after: MinorUnits) {
        self.reason = reason
        self.date = date
        self.before = before
        self.after = after
    }
}

public extension Ledger {
    func surplusOptions(currency: Currency) -> SurplusOptions {
        profile.surplus?[currency.rawValue] ?? SurplusOptions()
    }

    func surplusBalance(_ bucket: SurplusBucket, currency: Currency, excluding: UUID? = nil) -> MinorUnits {
        movements.filter { $0.currency == currency && $0.id != excluding }.reduce(0) { total, movement in
            let contribution = movement.allocations.filter { $0.destination == bucket.destination }.reduce(0) { $0 + $1.reserved }
            return total + contribution - (movement.kind == .expense && movement.destination == bucket.destination ? movement.amount : 0)
        }
    }

    func paid(for movement: Movement, allocation: Allocation) -> MinorUnits {
        movements.reduce(0) { total, actual in
            guard actual.sourcePayment == movement.id, actual.sourceAllocation == allocation.id,
                  actual.currency == movement.currency, actual.kind == .expense || actual.kind == .debtPayment else { return total }
            return total + actual.amount
        }
    }

    func freeBalance(of movement: Movement) -> MinorUnits {
        movement.amount - movement.allocations.reduce(0) { $0 + max($1.reserved, paid(for: movement, allocation: $1)) }
    }
}

public extension BudgetEngine {
    static func coordinatedPlan(for payment: Movement, ledger: Ledger) -> Distribution {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .month, for: payment.date)?.start ?? payment.date
        let preceding = ledger.movements.reversed().filter {
            $0.kind == .income && $0.currency == payment.currency && $0.id != payment.id && $0.date <= payment.date
        }.sorted { $0.date > $1.date }
        var adjusted = ledger
        adjusted.rules = adjusted.rules.filter { $0.currency == payment.currency }
        var obligations: [UUID: MinorUnits] = [:]
        for index in adjusted.rules.indices {
            let rule = adjusted.rules[index]
            guard rule.mode == .fixed else { continue }
            let history = preceding.flatMap { previous in
                previous.allocations.filter {
                    $0.ruleID == rule.id || ($0.ruleID == nil && $0.destination == Destination(.rule,rule.id))
                }.map { (previous, $0) }
            }
            let monthly = rule.monthly == true
            let same = monthly ? history.filter { $0.0.date >= start && $0.1.monthlyObligation != nil } : []
            let prior = history.first { !monthly || $0.0.date < start }
            let carry: MinorUnits
            if let (previous, allocation) = prior {
                carry = max(0, allocation.requested - max(allocation.reserved,ledger.paid(for: previous, allocation: allocation)))
            } else { carry = 0 }
            let target = same.first?.1.monthlyObligation ?? min(MoneyInput.maximum, rule.value + carry)
            let funded = same.reduce(0) { $0 + max($1.1.reserved,ledger.paid(for: $1.0, allocation: $1.1)) }
            adjusted.rules[index].value = max(0,target-funded)
            if monthly { obligations[rule.id] = target }
        }
        var plan = plan(amount: payment.amount,currency: payment.currency,ledger: adjusted)
        for index in plan.lines.indices {
            if let ruleID = plan.lines[index].ruleID {
                plan.lines[index].monthlyObligation = obligations[ruleID]
            }
        }
        plan.lines = splitSurplus(for: payment, base: plan.lines, ledger: ledger)
        return plan
    }

    static func splitSurplus(for payment: Movement, base: [Allocation], ledger: Ledger, preset: SurplusPreset? = nil, existingPersonal: MinorUnits = 0) -> [Allocation] {
        let base = base.filter { line in !SurplusBucket.allCases.contains { $0.destination == line.destination } }
        let options = ledger.surplusOptions(currency: payment.currency)
        guard options.valid else { return base }
        let available = payment.amount - base.reduce(0) { $0 + $1.reserved } - options.free
        guard available > 0 else { return base }
        let personal = min(available * options.personalShare / 10_000, options.personalCap == 0 ? available : max(0,options.personalCap-existingPersonal))
        let saving = available-personal
        let balance = ledger.surplusBalance(.emergency,currency: payment.currency,excluding: payment.id)
        let gap = max(0,options.emergencyTarget-balance)
        let share = options.emergencyTarget > 0 && gap == 0 ? 1_000 : (preset ?? options.preset).emergencyShare
        let suggestion = saving * share / 10_000
        let emergency = options.pauseInvestment ? saving : options.emergencyTarget > 0 && gap > 0 ? min(gap,suggestion) : suggestion
        return base + zip(SurplusBucket.allCases,[personal,emergency,saving-emergency]).map { bucket, amount in
            Allocation(title: bucket.rawValue,category: bucket.category,destination: bucket.destination,reserved: amount,requested: 0)
        }
    }
}
