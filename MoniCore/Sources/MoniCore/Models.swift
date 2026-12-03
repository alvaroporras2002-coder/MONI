import Foundation

public typealias MinorUnits = Int64

public enum Currency: String, Codable, CaseIterable, Identifiable {
    case crc = "CRC", usd = "USD"
    public var id: String { rawValue }
    public var name: String { self == .crc ? "Colones" : "Dólares" }
    public var symbol: String { self == .crc ? "₡" : "$" }

    public func format(_ units: MinorUnits) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_CR")
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        formatter.decimalSeparator = ","
        formatter.minimumFractionDigits = self == .usd ? 2 : 0
        formatter.maximumFractionDigits = 2
        let value = NSDecimalNumber(decimal: Decimal(units) / 100)
        return symbol + (formatter.string(from: value) ?? value.stringValue)
    }
}

public enum MoneyInput {
    public static let maximum: MinorUnits = 999_999_999_999

    public static func parse(_ raw: String) -> MinorUnits? {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, input.count <= 24 else { return nil }
        // The editor uses an ungrouped decimal keypad. Accept either decimal separator.
        let pieces = input.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "." || $0 == "," })
        guard (1...2).contains(pieces.count), (1...10).contains(pieces[0].count),
              let whole = Int64(pieces[0]), whole >= 0,
              pieces[0].utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        let fraction: Int64
        if pieces.count == 2 {
            let cents = pieces[1]
            guard (1...2).contains(cents.count), cents.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = Int64(cents) else { return nil }
            fraction = cents.count == 1 ? value * 10 : value
        } else { fraction = 0 }
        let result = whole * 100 + fraction
        return result <= maximum ? result : nil
    }

    public static func string(_ value: MinorUnits) -> String {
        let whole = value / 100
        let fraction = value % 100
        return fraction == 0 ? String(whole) : String(format: "%lld,%02lld", whole, fraction)
    }
}

public enum PayFrequency: String, Codable, CaseIterable, Identifiable {
    case weekly = "Semanal", biweekly = "Quincenal", monthly = "Mensual", flexible = "Fechas variables"
    public var id: String { rawValue }
    public var homeTitle: String {
        switch self {
        case .weekly: return "Tu semana"
        case .biweekly: return "Tu quincena"
        case .monthly: return "Tu mes"
        case .flexible: return "Tu último cobro"
        }
    }
}

public enum Appearance: String, Codable, CaseIterable, Identifiable {
    case system = "Según el sistema", light = "Claro", dark = "Oscuro"
    public var id: String { rawValue }
}

public enum AllocationBehavior: String, Codable, CaseIterable, Identifiable {
    case review = "Revisar antes de aplicar", automatic = "Aplicar al registrar"
    public var id: String { rawValue }
}

public struct Profile: Codable, Equatable {
    public var name = ""
    public var currency: Currency = .crc
    public var frequency: PayFrequency = .biweekly
    public var appearance: Appearance = .system
    public var allocationBehavior: AllocationBehavior = .review
    public var goal = "Organizar mis pagos"
    public var haptics = true
    public var celebrations = true
    public var showStreak = false
    public var lock = false
    public var hideAmounts = false
    public var reminders = false
    public var nextPayDate: Date?
    public var onboarded = false
    public var surplus: [String: SurplusOptions]?
    public var reduceMotion: Bool?
    public var paySchedule: PaySchedule?
    public var exchangeRate: MinorUnits?
    public var lowerPersonalWeight: Bool?
    public var autoDebtQuotas: Bool?
    public var age: Int?
    public var risk: String?

    public init() {}
}

public enum BudgetCategory: String, Codable, CaseIterable, Identifiable {
    case housing = "Vivienda", utilities = "Servicios", food = "Comida", transport = "Transporte"
    case debt = "Deuda", savings = "Ahorro", personal = "Personal", investment = "Inversión", other = "Otro"
    public var id: String { rawValue }
    public var icon: String {
        switch self {
        case .housing: return "house"
        case .utilities: return "bolt"
        case .food: return "fork.knife"
        case .transport: return "bus"
        case .debt: return "creditcard"
        case .savings: return "flag"
        case .personal: return "person"
        case .investment: return "chart.line.uptrend.xyaxis"
        case .other: return "tray"
        }
    }
}

public enum RecordKind: String, Codable, CaseIterable, Identifiable {
    case income = "Pago", extra = "Ingreso extra", expense = "Gasto", debtPayment = "Abono a deuda"
    case goalDeposit = "Aporte a meta", goalWithdrawal = "Retiro de meta"
    public var id: String { rawValue }
    public var isIncome: Bool { self == .income || self == .extra }
    public var isGoalTransfer: Bool { self == .goalDeposit || self == .goalWithdrawal }
    public var icon: String {
        switch self {
        case .income: return "arrow.down.left"
        case .extra: return "plus.circle"
        case .expense: return "arrow.up.right"
        case .debtPayment: return "creditcard"
        case .goalDeposit: return "flag"
        case .goalWithdrawal: return "arrow.uturn.backward"
        }
    }
}

public enum DestinationKind: String, Codable {
    case rule, debt, goal
}

public struct Destination: Codable, Hashable, Identifiable {
    public var kind: DestinationKind
    public var id: UUID
    public init(_ kind: DestinationKind, _ id: UUID) {
        self.kind = kind
        self.id = id
    }
}

public enum RuleMode: String, Codable, CaseIterable, Identifiable {
    case fixed = "Monto fijo", percentage = "Porcentaje automático", weight = "Peso relativo", unused = "En desuso"
    public var id: String { rawValue }
}

public struct BudgetRule: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var title: String
    public var currency: Currency
    public var category: BudgetCategory
    public var mode: RuleMode
    public var value: Int64
    public var dueDay: Int?
    public var monthly: Bool?
    public var prorate: Bool?
    public var emoji: String?
    public var destination: Destination?

    public init(title: String, currency: Currency, category: BudgetCategory, mode: RuleMode, value: Int64, dueDay: Int? = nil, destination: Destination? = nil) {
        self.title = title
        self.currency = currency
        self.category = category
        self.mode = mode
        self.value = value
        self.dueDay = dueDay
        self.destination = destination
    }
}

public struct Allocation: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var title: String
    public var category: BudgetCategory
    public var destination: Destination
    public var reserved: MinorUnits
    public var requested: MinorUnits
    public var ruleID: UUID?
    public var emoji: String?
    public var monthlyObligation: MinorUnits?
    public var shortfall: MinorUnits { max(0, requested - reserved) }

    public init(title: String, category: BudgetCategory, destination: Destination, reserved: MinorUnits, requested: MinorUnits) {
        self.title = title
        self.category = category
        self.destination = destination
        self.reserved = reserved
        self.requested = requested
    }
}

public struct Movement: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var title: String
    public var kind: RecordKind
    public var amount: MinorUnits
    public var currency: Currency
    public var date: Date
    public var category: BudgetCategory
    public var destination: Destination?
    public var interest: MinorUnits
    public var note: String
    public var allocations: [Allocation]
    public var funding: [PaymentSource]?
    public var sourcePayment: UUID?
    public var sourceAllocation: UUID?
    public var adjustments: [RepartitionChange]?
    public var coordinated: Bool?
    public var forecastKey: String?
    public var payFrequency: PayFrequency?
    public var pendingSource: UUID?
    public var unassigned: MinorUnits { amount - allocations.reduce(0) { $0 + $1.reserved } }

    public init(title: String, kind: RecordKind, amount: MinorUnits, currency: Currency, date: Date = .now, category: BudgetCategory = .other, destination: Destination? = nil, interest: MinorUnits = 0, note: String = "", allocations: [Allocation] = []) {
        self.title = title
        self.kind = kind
        self.amount = amount
        self.currency = currency
        self.date = date
        self.category = category
        self.destination = destination
        self.interest = interest
        self.note = note
        self.allocations = allocations
    }
}

public struct Goal: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var title: String
    public var target: MinorUnits
    public var currency: Currency
    public var deadline: Date?
    public var paused = false

    public init(title: String, target: MinorUnits, currency: Currency, deadline: Date? = nil) {
        self.title = title
        self.target = target
        self.currency = currency
        self.deadline = deadline
    }
}

public struct Debt: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var title: String
    public var principal: MinorUnits
    public var currency: Currency
    public var paused: Bool?
    public var minimum: MinorUnits
    public var annualRateBasisPoints: Int64?
    public var dueDay: Int?

    public init(title: String, principal: MinorUnits, currency: Currency, minimum: MinorUnits, annualRateBasisPoints: Int64? = nil, dueDay: Int? = nil) {
        self.title = title
        self.principal = principal
        self.currency = currency
        self.minimum = minimum
        self.annualRateBasisPoints = annualRateBasisPoints
        self.dueDay = dueDay
    }
}

public struct Ledger: Codable, Equatable {
    public var version = 1
    public var profile = Profile()
    public var rules: [BudgetRule] = []
    public var movements: [Movement] = []
    public var goals: [Goal] = []
    public var debts: [Debt] = []
    public var forecasts: [String: ForecastDraft]?

    public init() {}

    public func goalTotal(_ goal: Goal) -> MinorUnits {
        let target = Destination(.goal, goal.id)
        return movements.lazy.filter { $0.currency == goal.currency }.reduce(0) { total, record in
            let assigned = record.allocations.lazy.filter { $0.destination == target }.reduce(0) { $0 + $1.reserved }
            let transfer: MinorUnits
            switch record.kind {
            case .goalDeposit where record.destination == target: transfer = record.amount
            case .goalWithdrawal where record.destination == target: transfer = -record.amount
            default: transfer = 0
            }
            return total + assigned + transfer
        }
    }

    public func debtBalance(_ debt: Debt) -> MinorUnits {
        let paid = movements.lazy.filter { $0.kind == .debtPayment && $0.destination == Destination(.debt, debt.id) && $0.currency == debt.currency }
            .reduce(0) { $0 + $1.amount - $1.interest }
        return max(0, debt.principal - paid)
    }

    public func amountPaid(toward destination: Destination, currency: Currency, since date: Date) -> MinorUnits {
        movements.lazy.filter {
            ($0.kind == .expense || $0.kind == .debtPayment) && $0.destination == destination
                && $0.currency == currency && $0.date >= date
        }.reduce(0) { $0 + $1.amount }
    }

    public func goalFundingHistory(_ goal: Goal) -> [Movement] {
        let destination = Destination(.goal,goal.id)
        return movements.filter { $0.destination == destination || $0.allocations.contains { $0.destination == destination && $0.reserved > 0 } }
            .sorted { $0.date > $1.date }
    }

    public func entries(in interval: DateInterval, currency: Currency) -> [Movement] {
        movements.filter { $0.currency == currency && $0.date >= interval.start && $0.date < interval.end }.sorted { $0.date > $1.date }
    }
}
