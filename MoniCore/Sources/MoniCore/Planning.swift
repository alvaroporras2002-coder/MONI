import Foundation

public struct Distribution: Equatable {
    public let amount: MinorUnits
    public var lines: [Allocation]
    public var assigned: MinorUnits { lines.reduce(0) { $0 + $1.reserved } }
    public var remaining: MinorUnits { amount - assigned }
    public var shortfall: MinorUnits { lines.reduce(0) { $0 + $1.shortfall } }
}

public enum BudgetEngine {
    public static func plan(amount: MinorUnits, currency: Currency, ledger: Ledger) -> Distribution {
        let rules = ledger.rules.filter {
            guard $0.currency == currency, $0.mode != .unused else { return false }
            if let destination = $0.destination, destination.kind == .goal {
                return ledger.goals.contains { $0.id == destination.id && !$0.paused && ledger.goalTotal($0) < $0.target }
            }
            if let destination = $0.destination, destination.kind == .debt {
                return ledger.debts.contains { $0.id == destination.id && $0.paused != true && ledger.debtBalance($0) > 0 }
            }
            return true
        }
        var remaining = max(0, amount)
        var assigned: [UUID: Allocation] = [:]
        for rule in rules where rule.mode == .fixed {
            let reserve = min(remaining, rule.value)
            assigned[rule.id] = line(rule, reserved: reserve, requested: rule.value)
            remaining -= reserve
        }

        let flexible = rules.filter { $0.mode == .percentage }
        var awarded: MinorUnits = 0
        let maximum = remaining * flexible.reduce(0) { $0 + $1.value } / 10_000
        let portions = flexible.enumerated().map { index, rule in
            let scaled = remaining * rule.value
            awarded += scaled / 10_000
            return (index: index, units: scaled / 10_000, fractional: scaled % 10_000)
        }
        let priority = portions.sorted { left, right in
            left.fractional == right.fractional ? left.index < right.index : left.fractional > right.fractional
        }
        let rounding = Set(priority.prefix(Int(max(0, maximum - awarded))).map(\.index))
        for part in portions {
            let rule = flexible[part.index]
            let reserve = part.units + (rounding.contains(part.index) ? 1 : 0)
            assigned[rule.id] = line(rule, reserved: reserve, requested: reserve)
        }
        let weighted = rules.filter { $0.mode == .weight && (1...10_000).contains($0.value) }
        let totalWeight = weighted.reduce(0) { $0 + $1.value }
        let pool = remaining - maximum
        var weight: MinorUnits = 0
        var distributed: MinorUnits = 0
        for rule in weighted {
            weight += rule.value
            let cumulative = (pool * weight + totalWeight / 2) / totalWeight
            let portion = cumulative - distributed
            assigned[rule.id] = line(rule,reserved: portion,requested: portion)
            distributed = cumulative
        }
        return Distribution(amount: amount, lines: rules.compactMap { assigned[$0.id] })
    }

    private static func line(_ rule: BudgetRule, reserved: MinorUnits, requested: MinorUnits) -> Allocation {
        var allocation = Allocation(title: rule.title, category: rule.category, destination: rule.destination ?? Destination(.rule,rule.id), reserved: reserved, requested: requested)
        allocation.ruleID = rule.id
        allocation.emoji = rule.emoji
        return allocation
    }
}

public enum ExtraStrategy: String, CaseIterable, Identifiable {
    case debt = "Reducir deuda", goal = "Acelerar una meta", split = "Repartirlo"
    case smart = "Inteligente", wealth = "Patrimonio (70/30)", paydown = "Priorizar deuda (75/25)"
    public var id: String { rawValue }
    public var icon: String {
        switch self {
        case .debt: return "creditcard"
        case .goal: return "flag"
        case .split: return "arrow.branch"
        case .smart: return "sparkles"
        case .wealth: return "chart.line.uptrend.xyaxis"
        case .paydown: return "creditcard"
        }
    }
}

public extension BudgetEngine {
    static func pendingPayment(currency: Currency,ledger: Ledger) -> Movement? {
        ledger.movements.reversed().filter { $0.kind == .income && $0.currency == currency }
            .max { $0.date < $1.date }
    }

    static func extra(_ strategy: ExtraStrategy, amount: MinorUnits, currency: Currency, ledger: Ledger, debtShare: Int = 60, debtShareBasisPoints: Int? = nil) -> Distribution {
        let debts = ledger.debts.filter { $0.currency == currency && $0.paused != true && ledger.debtBalance($0) > 0 }
        let goals = ledger.goals.filter { $0.currency == currency && !$0.paused && ledger.goalTotal($0) < $0.target }
        let preferred = ledger.rules.compactMap(\.destination)
        let debt = preferred.lazy.filter { $0.kind == .debt }.compactMap { target in debts.first { $0.id == target.id } }.first
            ?? debts.first
        let goal = preferred.lazy.filter { $0.kind == .goal }.compactMap { target in goals.first { $0.id == target.id } }.first
            ?? goals.first
        if strategy == .smart || strategy == .wealth || strategy == .paydown {
            var rest = amount
            var lines: [Allocation] = []
            if strategy == .smart, let latest = pendingPayment(currency: currency,ledger: ledger) {
                for allocation in latest.allocations {
                    let already = ledger.movements.filter { $0.pendingSource == latest.id }.flatMap(\.allocations)
                        .filter { $0.ruleID != nil && $0.ruleID == allocation.ruleID }.reduce(0) { $0+$1.reserved }
                    let missing = max(0,allocation.requested-max(allocation.reserved,ledger.paid(for: latest,allocation: allocation))-already)
                    let reserved = min(rest,missing)
                    if reserved>0 {
                        var line=allocation
                        line.id=UUID()
                        line.requested=missing
                        line.reserved=reserved
                        lines.append(line)
                        rest-=reserved
                    }
                }
            }
            let share: MinorUnits = strategy == .paydown ? 75 : strategy == .smart ? 30 : 0
            var debtAmount: MinorUnits = 0
            if let debt, share>0 {
                debtAmount=min(ledger.debtBalance(debt),rest*share/100)
                if debtAmount>0 {
                    lines.append(Allocation(title: debt.title,category: .debt,destination: Destination(.debt,debt.id),reserved: debtAmount,requested: 0))
                }
            }
            let personalShare: MinorUnits = strategy == .wealth ? 30 : strategy == .smart ? (debt == nil ? 40 : 30) : 0
            let personal=rest*personalShare/100
            let saving=rest-debtAmount-personal
            var scenario=ledger
            var options=scenario.surplusOptions(currency: currency)
            options.personalShare=0
            options.free=0
            scenario.profile.surplus=[currency.rawValue:options]
            let payment=Movement(title: "Extra",kind: .extra,amount: saving,currency: currency)
            lines += splitSurplus(for: payment,base: [],ledger: scenario).filter { $0.reserved>0 }
            if personal>0 {
                lines.append(Allocation(title: SurplusBucket.personal.rawValue,category: .personal,destination: SurplusBucket.personal.destination,reserved: personal,requested: 0))
            }
            return Distribution(amount: amount,lines: lines)
        }
        let boundedPercent = min(100, max(0, debtShare))
        let share = Int64(min(10_000, max(0, debtShareBasisPoints ?? boundedPercent * 100)))
        let debtTarget = strategy == .debt ? amount : strategy == .split ? amount * share / 10_000 : 0
        let goalTarget = strategy == .goal ? amount : strategy == .split ? amount - debtTarget : 0
        var lines: [Allocation] = []
        if let debt, debtTarget > 0 {
            let amount = min(debtTarget, ledger.debtBalance(debt))
            lines.append(Allocation(title: debt.title, category: .debt, destination: Destination(.debt,debt.id), reserved: amount, requested: amount))
        }
        if let goal, goalTarget > 0 {
            let amount = min(goalTarget, goal.target - ledger.goalTotal(goal))
            lines.append(Allocation(title: goal.title, category: .savings, destination: Destination(.goal,goal.id), reserved: amount, requested: amount))
        }
        return Distribution(amount: amount, lines: lines)
    }
}

public struct PeriodSummary: Equatable {
    public var income: MinorUnits = 0
    public var outflow: MinorUnits = 0
    public var savings: MinorUnits = 0
    public var byCategory: [BudgetCategory: MinorUnits] = [:]
    public var net: MinorUnits { income - outflow }

    public init(_ entries: [Movement]) {
        for entry in entries {
            switch entry.kind {
            case .income, .extra:
                income += entry.amount
                savings += entry.allocations.filter { $0.destination.kind == .goal || $0.destination == SurplusBucket.emergency.destination || $0.destination == SurplusBucket.investment.destination }.reduce(0) { $0 + $1.reserved }
            case .expense, .debtPayment:
                outflow += entry.amount
                if entry.destination == SurplusBucket.emergency.destination || entry.destination == SurplusBucket.investment.destination { savings -= entry.amount }
                byCategory[entry.category, default: 0] += entry.amount
            case .goalDeposit: savings += entry.amount
            case .goalWithdrawal: savings -= entry.amount
            }
        }
    }
}

public struct Payoff: Equatable {
    public let months: Int
    public let interest: MinorUnits

    public static func estimate(balance: MinorUnits, annualRateBasisPoints: Int64, monthlyPayment: MinorUnits) -> Payoff? {
        guard balance > 0, balance <= MoneyInput.maximum, monthlyPayment > 0, (0...100_000).contains(annualRateBasisPoints) else { return nil }
        var remaining = balance
        var interestPaid: MinorUnits = 0
        for month in 1...600 {
            let interest = (remaining * annualRateBasisPoints + 60_000) / 120_000
            let principal = monthlyPayment - interest
            guard principal > 0 else { return nil }
            interestPaid += interest
            remaining -= min(principal, remaining)
            if remaining == 0 { return Payoff(months: month, interest: interestPaid) }
        }
        return nil
    }
}

public enum MoniValidationError: LocalizedError {
    case invalidData, overAllocated, invalidPercentage, invalidGoal, invalidDebt, unavailable
    public var errorDescription: String? {
        switch self {
        case .invalidData: return "Revisá los montos y los datos ingresados."
        case .overAllocated: return "El reparto supera el monto del ingreso."
        case .invalidPercentage: return "Los porcentajes de una moneda deben sumar hasta 100 %."
        case .invalidGoal: return "El cambio dejaría una meta con un saldo negativo."
        case .invalidDebt: return "El abono supera el principal pendiente de la deuda."
        case .unavailable: return "Este destino ya no está disponible. Revisá el reparto."
        }
    }
}

public extension Ledger {
    func validate() throws {
        guard profile.surplus?.values.allSatisfy(\.valid) ?? true,
              forecasts?.values.allSatisfy(\.valid) ?? true,
              Self.unique(movements.compactMap(\.forecastKey)), version == 1, movements.count <= 50_000, rules.count <= 300, goals.count <= 300, debts.count <= 300,
              Self.unique(rules.map(\.id)), Self.unique(movements.map(\.id)), Self.unique(goals.map(\.id)), Self.unique(debts.map(\.id)) else {
            throw MoniValidationError.invalidData
        }
        for currency in Currency.allCases {
            let percent = rules.filter { $0.currency == currency && $0.mode == .percentage }
            guard percent.allSatisfy({ (1...10_000).contains($0.value) }), percent.reduce(0, { $0 + $1.value }) <= 10_000 else {
                throw MoniValidationError.invalidPercentage
            }
        }
        guard rules.allSatisfy({ Self.validTitle($0.title) && ($0.mode == .unused || Self.validMoney($0.value)) && ($0.mode != .weight || (1...10_000).contains($0.value)) && Self.validDay($0.dueDay) }),
              goals.allSatisfy({ Self.validTitle($0.title) && Self.validMoney($0.target) }),
              debts.allSatisfy({ Self.validTitle($0.title) && Self.validMoney($0.principal) && Self.validMoney($0.minimum) && Self.validDay($0.dueDay)
                  && ($0.annualRateBasisPoints.map { (0...100_000).contains($0) } ?? true) }) else {
            throw MoniValidationError.invalidData
        }
        var saved: [Destination: MinorUnits] = [:]
        var debtPaid: [Destination: MinorUnits] = [:]
        let goalCurrencies = Dictionary(uniqueKeysWithValues: goals.map { ($0.id, $0.currency) })
        let debtCurrencies = Dictionary(uniqueKeysWithValues: debts.map { ($0.id, $0.currency) })
        for entry in movements {
            guard Self.validTitle(entry.title), Self.validMoney(entry.amount), (0...entry.amount).contains(entry.interest),
                  entry.allocations.count <= 300, entry.kind.isIncome || entry.allocations.isEmpty else {
                throw MoniValidationError.invalidData
            }
            guard entry.allocations.allSatisfy({ (0...MoneyInput.maximum).contains($0.reserved) && (0...MoneyInput.maximum).contains($0.requested) && Self.validTitle($0.title) }) else {
                throw MoniValidationError.invalidData
            }
            guard entry.unassigned >= 0 else { throw MoniValidationError.overAllocated }
            for allocation in entry.allocations where allocation.destination.kind == .goal && goalCurrencies[allocation.destination.id] == entry.currency {
                saved[allocation.destination, default: 0] += allocation.reserved
            }
            if entry.kind.isGoalTransfer {
                guard let destination = entry.destination, destination.kind == .goal else { throw MoniValidationError.invalidData }
                if goalCurrencies[destination.id] == entry.currency {
                    saved[destination, default: 0] += entry.kind == .goalDeposit ? entry.amount : -entry.amount
                }
            }
            if entry.kind == .debtPayment {
                guard let destination = entry.destination, destination.kind == .debt else { throw MoniValidationError.invalidData }
                if debtCurrencies[destination.id] == entry.currency {
                    debtPaid[destination, default: 0] += entry.amount - entry.interest
                }
            }
        }
        for currency in Currency.allCases {
            guard SurplusBucket.allCases.allSatisfy({ surplusBalance($0,currency: currency) >= 0 }) else { throw MoniValidationError.invalidGoal }
        }
        let byID = Dictionary(uniqueKeysWithValues: movements.map { ($0.id,$0) })
        var linked: [UUID:[UUID:MinorUnits]] = [:]
        for actual in movements where actual.sourcePayment != nil {
            let parts = actual.paymentParts
            guard !parts.isEmpty, parts.count <= 300, parts.allSatisfy({ Self.validMoney($0.amount) }),
                  parts.reduce(0, { $0 + $1.amount }) == actual.amount else { throw MoniValidationError.invalidData }
            for part in parts {
                guard let payment = byID[part.paymentID], payment.kind.isIncome, payment.currency == actual.currency,
                      payment.allocations.contains(where: { $0.id == part.allocationID && $0.destination == actual.destination }) else {
                    throw MoniValidationError.invalidData
                }
                linked[part.paymentID,default: [:]][part.allocationID,default: 0] += part.amount
            }
        }
        for movement in movements where movement.kind.isIncome {
            let payments = linked[movement.id] ?? [:]
            let assigned = movement.allocations.reduce(0) { $0 + max($1.reserved,payments[$1.id,default: 0]) }
            guard assigned <= movement.amount else { throw MoniValidationError.overAllocated }
        }
        guard saved.values.allSatisfy({ $0 >= 0 }) else { throw MoniValidationError.invalidGoal }
        guard debts.allSatisfy({ debtPaid[Destination(.debt,$0.id), default: 0] <= $0.principal }) else { throw MoniValidationError.invalidDebt }
    }

    private static func validTitle(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= 120
    }
    private static func validMoney(_ amount: MinorUnits) -> Bool { (1...MoneyInput.maximum).contains(amount) }
    private static func validDay(_ day: Int?) -> Bool { day.map { (1...31).contains($0) } ?? true }
    private static func unique<Key: Hashable>(_ ids: [Key]) -> Bool { Set(ids).count == ids.count }
}
