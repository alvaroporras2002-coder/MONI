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

public struct PaymentSource: Codable, Equatable {
    public var paymentID: UUID
    public var allocationID: UUID
    public var amount: MinorUnits
}

extension Movement {
    var paymentParts: [PaymentSource] {
        guard kind == .expense || kind == .debtPayment else { return [] }
        if let funding, !funding.isEmpty { return funding }
        if let sourcePayment, let sourceAllocation {
            return [PaymentSource(paymentID: sourcePayment, allocationID: sourceAllocation, amount: amount)]
        }
        return []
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
        let linked = movements.reduce(0) { total, actual in
            total + actual.paymentParts.filter { $0.paymentID == movement.id && $0.allocationID == allocation.id }
                .reduce(0) { $0 + $1.amount }
        }
        guard movement.coordinated != true else { return linked }
        let next = movements.filter {
            $0.kind.isIncome && $0.currency == movement.currency && $0.date > movement.date &&
                $0.allocations.contains { $0.destination == allocation.destination }
        }.map(\.date).min()
        let legacy = movements.filter { actual in
            (actual.kind == .expense || actual.kind == .debtPayment) && actual.sourcePayment == nil &&
                actual.currency == movement.currency && actual.destination == allocation.destination &&
                actual.date >= movement.date && (next.map { actual.date < $0 } ?? true)
        }.reduce(0) { $0 + $1.amount }
        return linked + legacy
    }

    func availableReservation(for payment: Movement, allocation: Allocation) -> MinorUnits {
        if allocation.monthlyObligation == nil {
            return max(0,allocation.reserved-paid(for: payment,allocation: allocation))
        }
        let calendar = Calendar.current
        return movements.filter { calendar.isDate($0.date,equalTo: payment.date,toGranularity: .month) && $0.currency == payment.currency }
            .reduce(0) { total, source in
                total + source.allocations.filter { $0.monthlyObligation != nil && $0.ruleID == allocation.ruleID }
                    .reduce(0) { $0 + max(0,$1.reserved-paid(for: source,allocation: $1)) }
            }
    }

    func funding(for actual: Movement) -> [PaymentSource]? {
        guard let sourceID = actual.sourcePayment, let allocationID = actual.sourceAllocation else { return [] }
        var history = self
        history.movements.removeAll { $0.id == actual.id }
        guard let source = history.movements.first(where: { $0.id == sourceID }),
              let line = source.allocations.first(where: { $0.id == allocationID }),
              source.currency == actual.currency, source.date <= actual.date else { return nil }
        guard line.monthlyObligation != nil else { return [] }
        let calendar = Calendar.current
        let pool = history.movements.filter {
            $0.kind.isIncome && $0.currency == source.currency && $0.date <= actual.date &&
            calendar.isDate($0.date,equalTo: source.date,toGranularity: .month)
        }.sorted { $0.date < $1.date }
        var remaining = actual.amount
        var funding: [PaymentSource] = []
        for payment in pool {
            for allocation in payment.allocations where allocation.ruleID == line.ruleID && allocation.monthlyObligation != nil {
                let amount = min(remaining,max(0,allocation.reserved-history.paid(for: payment,allocation: allocation)))
                if amount > 0 {
                    funding.append(PaymentSource(paymentID: payment.id,allocationID: allocation.id,amount: amount))
                    remaining -= amount
                }
            }
        }
        if remaining > 0 {
            guard remaining <= history.freeBalance(of: source) else { return nil }
            if let index = funding.firstIndex(where: { $0.paymentID == sourceID && $0.allocationID == allocationID }) {
                funding[index].amount += remaining
            } else { funding.append(PaymentSource(paymentID: sourceID,allocationID: allocationID,amount: remaining)) }
        }
        return funding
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
            ($0.kind == .income || $0.kind == .extra && $0.pendingSource != nil) && $0.currency == payment.currency && $0.id != payment.id && $0.date <= payment.date
        }.sorted { $0.date > $1.date }
        var adjusted = ledger
        adjusted.rules = adjusted.rules.filter { $0.currency == payment.currency }
        if ledger.profile.autoDebtQuotas == true {
            for debt in ledger.debts where debt.currency == payment.currency && debt.paused != true && ledger.debtBalance(debt)>0 {
                let destination=Destination(.debt,debt.id)
                if adjusted.rules.contains(where: { $0.destination == destination || $0.id == debt.id }) { continue }
                var rule=BudgetRule(title: debt.title,currency: debt.currency,category: .debt,mode: .fixed,value: debt.minimum,destination: destination)
                rule.id=debt.id
                rule.monthly=true
                rule.prorate=true
                adjusted.rules.append(rule)
            }
        }
        let threshold: MinorUnits = payment.currency == .crc ? 40_000_000 : 80_000
        let cadence = payment.payFrequency ?? ledger.profile.frequency
        let periods: MinorUnits = cadence == .weekly ? 4 : cadence == .monthly ? 1 : 2
        if ledger.profile.lowerPersonalWeight == true && payment.amount < threshold / periods {
            for index in adjusted.rules.indices where adjusted.rules[index].mode == .weight && adjusted.rules[index].category == .personal {
                adjusted.rules[index].value = max(1,adjusted.rules[index].value*3/10)
            }
        }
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
                if rule.prorate == true, let obligation = allocation.monthlyObligation {
                    let pastFunded = history.filter { calendar.isDate($0.0.date,equalTo: previous.date,toGranularity: .month) }
                        .reduce(0) { $0 + max($1.1.reserved,ledger.paid(for: $1.0,allocation: $1.1)) }
                    carry = max(0,obligation-pastFunded)
                } else {
                    carry = max(0, allocation.requested - max(allocation.reserved,ledger.paid(for: previous, allocation: allocation)))
                }
            } else { carry = 0 }
            let target = same.first?.1.monthlyObligation ?? min(MoneyInput.maximum, rule.value + carry)
            let funded = same.reduce(0) { $0 + max($1.1.reserved,ledger.paid(for: $1.0, allocation: $1.1)) }
            let schedule = ledger.profile.paySchedule ?? PaySchedule()
            let frequency = payment.payFrequency ?? ledger.profile.frequency
            let dates = schedule.dates(in: payment.date,frequency: frequency,calendar: calendar)
            let elapsed = max(1, dates.filter { $0 <= payment.date }.count)
            let due = monthly && rule.prorate == true && !dates.isEmpty
                ? (target * Int64(elapsed) + Int64(dates.count)/2) / Int64(dates.count) : target
            adjusted.rules[index].value = max(0,due-funded)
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
