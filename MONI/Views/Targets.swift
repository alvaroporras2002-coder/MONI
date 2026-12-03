import SwiftUI
import MoniCore

struct GoalsView: View {
    @EnvironmentObject private var store: MoniStore
    @State private var creating = false

    var body: some View {
        Page {
            if store.ledger.goals.isEmpty {
                EmptyState(title: "Tu primera meta", detail: "Poné un monto y elegí cuánto querés apartar con cada pago.", icon: "flag")
            }
            ForEach(store.ledger.goals) { goal in
                NavigationLink { GoalDetailView(id: goal.id) } label: {
                    GoalCard(goal: goal)
                }.buttonStyle(.plain)
            }
            PrimaryButton("Crear meta", icon: "plus") { creating = true }
        }
        .navigationTitle("Tus metas")
        .sheet(isPresented: $creating) {
            NavigationStack { GoalEditor(goal: nil) }
        }
    }
}

private struct GoalCard: View {
    @EnvironmentObject private var store: MoniStore
    let goal: Goal
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filled = false
    private var motion: Bool { !reduceMotion && store.profile.reduceMotion != true }
    private var fraction: Double { min(1,Double(total)/Double(max(1,goal.target))) }
    private var total: MinorUnits { store.ledger.goalTotal(goal) }

    var body: some View {
        Panel(tint: Moni.elevated, highlighted: true) {
            HStack {
                IconTile(icon: "flag")
                Text(goal.title).font(.headline)
                Spacer()
                if goal.paused {
                    Label("En pausa", systemImage: "pause").font(.caption).foregroundStyle(Moni.muted)
                } else {
                    Image(systemName: "chevron.right").foregroundStyle(Moni.muted).accessibilityHidden(true)
                }
            }
            AmountText(value: total, currency: goal.currency)
                .font(.largeTitle.weight(.semibold))
            HStack {
                Text("de")
                AmountText(value: goal.target, currency: goal.currency)
                Spacer(minLength: 8)
                if total >= goal.target { Image(systemName: "checkmark.seal.fill").foregroundStyle(Moni.accent) }
            }.font(.subheadline).foregroundStyle(Moni.muted)
            HStack(spacing: 12) {
                GeometryReader { proxy in
                    Capsule().fill(Moni.edge)
                    Capsule().fill(Moni.accent)
                        .frame(width: proxy.size.width * (!motion || filled ? fraction : 0))
                }.frame(height: 12)
                Text("\(Int(fraction*100))%").font(.caption.bold()).monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Progreso de la meta")
            .accessibilityValue("\(Int(fraction*100)) por ciento")
            .onAppear { withAnimation(motion ? .easeOut(duration: 0.55) : nil) { filled=true } }
            .animation(motion ? .easeOut(duration: 0.38) : nil,value: fraction)
            if let date = goal.deadline {
                Label(date.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                    .font(.caption).foregroundStyle(Moni.muted)
            }
        }
    }
}

struct GoalDetailView: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: TargetAction?
    @State private var confirmDelete = false
    let id: UUID

    var body: some View {
        Group {
            if let goal = store.ledger.goals.first(where: { $0.id == id }) {
                detail(goal)
            } else {
                ContentUnavailableView("Meta no disponible", systemImage: "flag.slash")
            }
        }.navigationBarTitleDisplayMode(.inline)
    }

    private func detail(_ goal: Goal) -> some View {
        let total = store.ledger.goalTotal(goal)
        return Page {
            GoalCard(goal: goal)
            if let deadline = goal.deadline, total < goal.target, !goal.paused {
                let weeks = max(1, Calendar.current.dateComponents([.weekOfYear], from: .now, to: deadline).weekOfYear ?? 0)
                Panel {
                    LabeledContent {
                        AmountText(value: (goal.target-total+Int64(weeks)-1)/Int64(weeks), currency: goal.currency)
                    } label: { Text("Aporte semanal orientativo") }
                }
            }
            PrimaryButton("Registrar aporte", icon: "plus") { sheet = .deposit }.disabled(goal.paused)
            Button { sheet = .withdraw } label: { Label("Registrar retiro", systemImage: "arrow.uturn.backward") }
                .buttonStyle(.bordered).disabled(total <= 0)
            Panel {
                Text("Historial de la meta").font(.headline)
                let history = store.ledger.goalFundingHistory(goal)
                if history.isEmpty { Text("Tus aportes aparecerán aquí.").foregroundStyle(Moni.muted) }
                ForEach(history) { movement in
                    let value = movement.kind.isGoalTransfer ? movement.amount :
                        movement.allocations.filter { $0.destination == Destination(.goal,goal.id) }.reduce(0) { $0 + $1.reserved }
                    LabeledContent {
                        AmountText(value: value, currency: goal.currency, prefix: movement.kind == .goalWithdrawal ? "−" : "+")
                    } label: {
                        VStack(alignment: .leading) {
                            Text(movement.title)
                            Text(movement.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(Moni.muted)
                        }
                    }
                }
            }
        }
        .navigationTitle(goal.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Editar meta", systemImage: "pencil") { sheet = .edit }
                    Button(goal.paused ? "Reanudar meta" : "Pausar meta", systemImage: goal.paused ? "play" : "pause") {
                        store.change { ledger in
                            if let index = ledger.goals.firstIndex(where: { $0.id == id }) { ledger.goals[index].paused.toggle() }
                        }
                    }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Eliminar meta", systemImage: "trash") }
                } label: { Label("Opciones de meta", systemImage: "ellipsis.circle") }
            }
        }
        .sheet(item: $sheet) { value in
            NavigationStack {
                switch value {
                case .edit: GoalEditor(goal: goal)
                case .deposit:
                    EntryEditor(kind: .goalDeposit, currency: goal.currency, destination: Destination(.goal,goal.id), defaultTitle: goal.title)
                case .withdraw:
                    EntryEditor(kind: .goalWithdrawal, currency: goal.currency, destination: Destination(.goal,goal.id), defaultTitle: goal.title)
                }
            }
        }
        .confirmationDialog("¿Eliminar esta meta?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar meta", role: .destructive) {
                if store.change({ ledger in
                    ledger.goals.removeAll { $0.id == id }
                    ledger.rules.removeAll { $0.destination == Destination(.goal,id) }
                }) { dismiss() }
            }
        } message: { Text("Los movimientos registrados seguirán en tu historial.") }
    }
}

private enum TargetAction: String, Identifiable {
    case edit, deposit, withdraw
    var id: String { rawValue }
}

private struct GoalEditor: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.dismiss) private var dismiss
    let goal: Goal?
    @State private var title: String
    @State private var amount: String
    @State private var currency: Currency?
    @State private var hasDeadline: Bool
    @State private var deadline: Date

    init(goal: Goal?) {
        self.goal = goal
        _title = State(initialValue: goal?.title ?? "")
        _amount = State(initialValue: goal.map { MoneyInput.string($0.target) } ?? "")
        _currency = State(initialValue: goal?.currency)
        _hasDeadline = State(initialValue: goal?.deadline != nil)
        _deadline = State(initialValue: goal?.deadline ?? .now)
    }

    private var selected: Currency { currency ?? store.profile.currency }

    var body: some View {
        Form {
            TextField("Nombre de la meta", text: $title)
            MoneyField(title: "Monto objetivo", value: $amount, currency: selected)
            if goal == nil {
                Picker("Moneda", selection: Binding(get: { selected }, set: { currency = $0 })) {
                    ForEach(Currency.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            Toggle("Agregar fecha objetivo", isOn: $hasDeadline)
            if hasDeadline { DatePicker("Fecha", selection: $deadline, displayedComponents: .date) }
            PrimaryButton("Guardar meta", icon: "checkmark") {
                let name = cleanText(title)
                guard !name.isEmpty, let value = MoneyInput.parse(amount), value > 0 else {
                    store.message = "Ingresá un nombre y un monto mayor a cero."
                    return
                }
                var next = Goal(title: String(name.prefix(120)), target: value, currency: selected, deadline: hasDeadline ? deadline : nil)
                if let goal { next.id = goal.id; next.paused = goal.paused }
                if store.change({ ledger in
                    if let index = ledger.goals.firstIndex(where: { $0.id == next.id }) { ledger.goals[index] = next }
                    else { ledger.goals.append(next) }
                }) { dismiss() }
            }
            .listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .background(Moni.paper)
        .navigationTitle(goal == nil ? "Nueva meta" : "Editar meta")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
    }
}

struct DebtsView: View {
    @EnvironmentObject private var store: MoniStore
    @State private var creating = false
    @State private var currency: Currency?
    private var selected: Currency { currency ?? store.profile.currency }
    private var debts: [Debt] { store.ledger.debts.filter { $0.currency == selected } }

    var body: some View {
        Page {
            if debts.isEmpty {
                EmptyState(title: "Organizá tus deudas", detail: "Anotá el saldo y la cuota de cada deuda para seguir tus abonos.", icon: "creditcard")
            } else {
                Panel(tint: Moni.debtSurface) {
                    Text("Saldo registrado").font(.subheadline).foregroundStyle(Moni.snow.opacity(0.85))
                    AmountText(value: debts.reduce(0) { $0 + store.ledger.debtBalance($1) }, currency: selected)
                        .font(.largeTitle.weight(.heavy))
                    HStack {
                        Text("Cuota mínima mensual")
                        AmountText(value: debts.filter { store.ledger.debtBalance($0) > 0 }.reduce(0) { $0 + $1.minimum },
                                   currency: selected)
                    }.font(.caption).foregroundStyle(Moni.snow.opacity(0.85))
                }
                .foregroundStyle(Moni.snow)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "creditcard").font(.system(size: 48,weight: .thin))
                        .foregroundStyle(Moni.snow.opacity(0.2)).padding(14).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(debts) { debt in
                        NavigationLink { DebtDetailView(id: debt.id) } label: {
                            HStack {
                                IconTile(icon: "creditcard", color: Moni.category(.debt))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(debt.title).font(.subheadline.weight(.semibold))
                                    Text(store.ledger.debtBalance(debt) > 0 ? "Saldo pendiente" : "Cubierta")
                                        .font(.caption).foregroundStyle(Moni.muted)
                                }
                                Spacer(minLength: 5)
                                AmountText(value: store.ledger.debtBalance(debt), currency: debt.currency)
                                    .font(.subheadline.weight(.semibold))
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Moni.muted)
                            }
                            .frame(minHeight: 50)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider()
                    }
                }
            }
            NavigationLink("Comparar avalancha y bola de nieve") { PortfolioView(currency: selected) }.buttonStyle(.bordered)
            PrimaryButton("Agregar deuda", icon: "plus") { creating = true }
            CurrencyPicker(currency: Binding(get: { selected }, set: { currency = $0 }))
        }
        .navigationTitle("Tus deudas")
        .sheet(isPresented: $creating) { NavigationStack { DebtEditor(debt: nil) } }
    }
}

struct DebtDetailView: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.dismiss) private var dismiss
    @State private var paying = false
    @State private var showingSimulator = false
    @State private var editing = false
    @State private var confirmDelete = false
    let id: UUID

    var body: some View {
        Group {
            if let debt = store.ledger.debts.first(where: { $0.id == id }) { detail(debt) }
            else { ContentUnavailableView("Deuda no disponible", systemImage: "creditcard") }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detail(_ debt: Debt) -> some View {
        let balance = store.ledger.debtBalance(debt)
        return Page {
            Panel(tint: Moni.elevated) {
                Text("Principal pendiente").font(.subheadline).foregroundStyle(Moni.muted)
                AmountText(value: balance, currency: debt.currency).font(.largeTitle.bold())
                LabeledContent {
                    AmountText(value: debt.minimum, currency: debt.currency)
                } label: { Text("Cuota mensual") }
                if let day = debt.dueDay { Label("Vence el día \(day) de cada mes", systemImage: "calendar") }
            }
            if balance == 0 { StatusNote(title: "Registraste el último abono. ¡Deuda cubierta!", icon: "checkmark.seal") }
            PrimaryButton("Registrar abono", icon: "plus") { paying = true }.disabled(balance == 0)
            Button { showingSimulator=true } label: {
                Label("Simular aportes", systemImage: "chart.line.uptrend.xyaxis")
            }.buttonStyle(.bordered).disabled(balance == 0)
            Panel {
                Text("Abonos registrados").font(.headline)
                let history = store.ledger.movements.filter { $0.kind == .debtPayment && $0.destination == Destination(.debt,id) }
                    .sorted { $0.date > $1.date }
                if history.isEmpty { Text("Todavía no hay abonos.").foregroundStyle(Moni.muted) }
                ForEach(history) { item in
                    LabeledContent {
                        AmountText(value: item.amount, currency: debt.currency)
                    } label: { Text(item.date.formatted(date: .abbreviated, time: .omitted)) }
                }
            }
        }
        .navigationTitle(debt.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Editar deuda", systemImage: "pencil") { editing = true }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Eliminar deuda", systemImage: "trash") }
                } label: { Label("Opciones de deuda", systemImage: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $showingSimulator) {
            NavigationStack { DebtSimulator(debt: debt) }
                .presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $editing) { NavigationStack { DebtEditor(debt: debt) } }
        .sheet(isPresented: $paying) {
            NavigationStack {
                EntryEditor(kind: .debtPayment, currency: debt.currency, destination: Destination(.debt,id),
                            defaultTitle: debt.title, defaultAmount: min(debt.minimum,balance))
            }
        }
        .confirmationDialog("¿Eliminar esta deuda?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar deuda", role: .destructive) {
                if store.change({ ledger in
                    ledger.debts.removeAll { $0.id == id }
                    ledger.rules.removeAll { $0.destination == Destination(.debt,id) }
                }) { dismiss() }
            }
        } message: { Text("Los abonos seguirán en tu historial.") }
    }
}

private struct DebtEditor: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.dismiss) private var dismiss
    let debt: Debt?
    @State private var title: String
    @State private var principal: String
    @State private var minimum: String
    @State private var rate: String
    @State private var currency: Currency?
    @State private var dueDay: Int
    @State private var paused: Bool

    init(debt: Debt?) {
        self.debt = debt
        _title = State(initialValue: debt?.title ?? "")
        _principal = State(initialValue: debt.map { MoneyInput.string($0.principal) } ?? "")
        _minimum = State(initialValue: debt.map { MoneyInput.string($0.minimum) } ?? "")
        _rate = State(initialValue: debt?.annualRateBasisPoints.map { MoneyInput.string($0) } ?? "")
        _currency = State(initialValue: debt?.currency)
        _dueDay = State(initialValue: debt?.dueDay ?? 0)
        _paused = State(initialValue: debt?.paused == true)
    }

    private var selected: Currency { currency ?? store.profile.currency }

    var body: some View {
        Form {
            Section("Datos de la deuda") {
                TextField("Nombre", text: $title)
                MoneyField(title: debt == nil ? "Saldo inicial" : "Saldo base registrado", value: $principal, currency: selected)
                MoneyField(title: "Cuota mínima mensual", value: $minimum, currency: selected)
                if debt == nil {
                    Picker("Moneda", selection: Binding(get: { selected }, set: { currency = $0 })) {
                        ForEach(Currency.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
                DayPicker(selection: $dueDay)
                Toggle("Pausar en reparto y simulación conjunta",isOn: $paused)
            }
            Section("Para simulaciones") {
                TextField("Tasa anual % (opcional)", text: $rate).keyboardType(.decimalPad)
            }
            PrimaryButton("Guardar deuda", icon: "checkmark") { save() }.listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .background(Moni.paper)
        .navigationTitle(debt == nil ? "Nueva deuda" : "Editar deuda")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
    }

    private func save() {
        let name = cleanText(title)
        guard !name.isEmpty, let total = MoneyInput.parse(principal), total > 0,
              let payment = MoneyInput.parse(minimum), payment > 0 else {
            store.message = "Ingresá el nombre, el saldo y la cuota."
            return
        }
        let apr = MoneyInput.parse(rate)
        if !cleanText(rate).isEmpty && (apr == nil || (apr ?? -1) > 100_000) {
            store.message = "Revisá el porcentaje de interés."
            return
        }
        var next = Debt(title: String(name.prefix(120)), principal: total, currency: selected, minimum: payment, annualRateBasisPoints: apr, dueDay: dueDay > 0 ? dueDay : nil)
        next.paused=paused
        if let debt { next.id = debt.id }
        if store.change({ ledger in
            if let index = ledger.debts.firstIndex(where: { $0.id == next.id }) { ledger.debts[index] = next }
            else { ledger.debts.append(next) }
        }) { dismiss() }
    }
}

private struct DebtSimulator: View {
    @EnvironmentObject private var store: MoniStore
    let debt: Debt
    @State private var extra = ""
    @State private var enteredRate = ""
    @State private var frequency: PayFrequency = .monthly

    private var monthlyExtra: MinorUnits? {
        guard let amount = MoneyInput.parse(cleanText(extra).isEmpty ? "0" : extra) else { return nil }
        switch frequency {
        case .weekly: return amount * 52 / 12
        case .biweekly: return amount * 24 / 12
        default: return amount
        }
    }

    var body: some View {
        Page {
            Panel {
                LabeledContent { AmountText(value: debt.minimum, currency: debt.currency) } label: { Text("Cuota mensual actual") }
                MoneyField(title: "Aporte extra", value: $extra, currency: debt.currency)
                Slider(value: Binding(
                    get: { min(Double(max(100,debt.minimum)),Double(MoneyInput.parse(extra) ?? 0)) },
                    set: { extra=MoneyInput.string(MinorUnits($0.rounded())) }
                ),in: 0...Double(max(100,debt.minimum)),step: 1)
                    .tint(Moni.accent).accessibilityLabel("Ajustar el aporte extra")
                Picker("Frecuencia del aporte", selection: $frequency) {
                    ForEach([PayFrequency.weekly,.biweekly,.monthly]) { Text($0.rawValue).tag($0) }
                }
                if debt.annualRateBasisPoints == nil {
                    TextField("Tasa anual %", text: $enteredRate)
                        .keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                }
            }
            if let apr = debt.annualRateBasisPoints ?? MoneyInput.parse(enteredRate), let monthlyExtra {
                let balance = store.ledger.debtBalance(debt)
                scenario("Plan actual", result: Payoff.estimate(balance: balance, annualRateBasisPoints: apr, monthlyPayment: debt.minimum))
                scenario("Con aportes extra", result: Payoff.estimate(balance: balance, annualRateBasisPoints: apr, monthlyPayment: debt.minimum + monthlyExtra))
            } else {
                StatusNote(title: "Ingresá la tasa anual y revisá el monto para ver la comparación.", icon: "info.circle")
            }
            Text("Estimación con tasa fija, cuotas mensuales y sin cargos adicionales. Los aportes semanales y quincenales se convierten a un promedio mensual.")
                .font(.footnote).foregroundStyle(Moni.muted)
        }
        .navigationTitle("Simular aportes")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func scenario(_ title: String, result: Payoff?) -> some View {
        Panel {
            Text(title).font(.headline)
            if let result {
                Text("\(result.months) meses estimados").font(.title3.weight(.semibold))
                if let end = Calendar.current.date(byAdding: .month, value: result.months, to: .now) {
                    Text(end.formatted(.dateTime.month(.wide).year())).foregroundStyle(Moni.muted)
                }
                LabeledContent {
                    AmountText(value: result.interest, currency: debt.currency)
                } label: { Text("Interés estimado") }
            } else {
                StatusNote(title: "Con estos datos no se puede calcular una fecha de salida en hasta 50 años.", warning: true)
            }
        }
    }
}

private struct PortfolioView: View {
    @EnvironmentObject private var store: MoniStore
    let currency: Currency
    @State private var extra = "0"

    var body: some View {
        let active=store.ledger.debts.filter { $0.currency==currency && $0.paused != true && store.ledger.debtBalance($0)>0 }
        let accounts=active.compactMap { debt in
            debt.annualRateBasisPoints.map {
                PortfolioDebt(name: debt.title,balance: store.ledger.debtBalance(debt),rate: $0,minimum: debt.minimum)
            }
        }
        Page {
            MoneyField(title: "Abono extra por mes",value: $extra,currency: currency)
            if let amount=MoneyInput.parse(extra), !accounts.isEmpty, accounts.count==active.count,
               accounts.allSatisfy({ $0.minimum>0 }) {
                scenario("Avalancha",accounts: accounts,amount: amount,snowball: false)
                scenario("Bola de nieve",accounts: accounts,amount: amount,snowball: true)
            } else { StatusNote(title: "Registrá la tasa y la cuota mínima de cada deuda activa.",warning: true) }
            Text("Estimación con las cuotas registradas y tasa constante. El dinero liberado de una cuota pasa a la siguiente deuda.")
                .font(.footnote).foregroundStyle(Moni.muted)
        }.navigationTitle("Plan conjunto de deudas")
    }

    private func scenario(_ title: String,accounts: [PortfolioDebt],amount: MinorUnits,snowball: Bool) -> some View {
        let baseline=PortfolioEstimate.project(accounts: accounts,extra: 0,snowball: snowball)
        let result=PortfolioEstimate.project(accounts: accounts,extra: amount,snowball: snowball)
        return Panel {
            Text(title).font(.headline)
            if let result {
                Text(result.order.joined(separator: " → ")).font(.subheadline)
                Text("\(result.months) meses estimados")
                LabeledContent("Interés estimado") { AmountText(value: result.interest,currency: currency) }
                if let baseline {
                    Text("\(max(0,baseline.months-result.months)) meses menos")
                    LabeledContent("Interés ahorrado") { AmountText(value: max(0,baseline.interest-result.interest),currency: currency) }
                }
            } else { Text("No se liquida dentro del horizonte de la simulación.") }
        }
    }
}
