import SwiftUI
import UIKit
import MoniCore

struct WelcomeView: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var profile = Profile()
    @State private var rules: [BudgetRule] = []
    @State private var step = 0
    @State private var editingRule = false

    private let objectives = ["Organizar mis pagos", "Reducir mis deudas", "Crear una reserva", "Ahorrar para una meta"]

    var body: some View {
        NavigationStack {
            Page {
                if step == 0 {
                    VStack(alignment: .leading, spacing: 18) {
                        BrandMark(width: 148)
                        ZStack {
                            RoundedRectangle(cornerRadius: 24).fill(Moni.elevated)
                            GeometryReader { proxy in
                                BrandMark(width: 300)
                                    .frame(width: 102, alignment: .leading)
                                    .clipped()
                                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                            }
                        }
                        .frame(height: 158)
                        .accessibilityHidden(true)
                        Text("Dale un plan\na tu pago.").font(.largeTitle.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        Text("Contanos cómo recibís tu dinero. MONI te ayuda a organizarlo con tus propias prioridades.")
                            .foregroundStyle(Moni.muted)
                        PrimaryButton("Empezar", icon: "arrow.right") { go(1) }
                    }.padding(.top, 16)
                } else {
                    Label("Paso \(step) de 4", systemImage: "circle.dotted")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Moni.accent)
                    ProgressView(value: Double(step), total: 4).tint(Moni.accent)
                    switch step {
                    case 1:
                        heading("¿Cómo recibís tu dinero?", "Podés ingresar un monto distinto en cada cobro.")
                        Panel {
                            TextField("Tu nombre (opcional)", text: $profile.name)
                                .textContentType(.givenName)
                            Divider()
                            Picker("Frecuencia", selection: $profile.frequency) {
                                ForEach(PayFrequency.allCases) { value in Text(value.rawValue).tag(value) }
                            }
                            CurrencyPicker(currency: $profile.currency)
                        }
                    case 2:
                        heading("¿Qué cubrís primero?", "Agregá los gastos que querés apartar de cada pago. Podés completar esta lista después.")
                        ForEach(rules) { rule in
                            Panel {
                                HStack {
                                    Label(rule.title, systemImage: rule.category.icon)
                                    Spacer(minLength: 8)
                                    Text(rule.currency.format(rule.value)).monospacedDigit()
                                }
                            }
                        }
                        Button { editingRule = true } label: {
                            Label("Agregar un gasto fijo", systemImage: "plus.circle")
                        }.buttonStyle(.bordered)
                    case 3:
                        heading("¿Qué querés lograr?", "Podés cambiar tu objetivo desde Configuración.")
                        ForEach(objectives, id: \.self) { value in
                            Button {
                                profile.goal = value
                            } label: {
                                HStack {
                                    Text(value)
                                    Spacer()
                                    Image(systemName: value == profile.goal ? "checkmark.circle.fill" : "circle")
                                }
                                .padding(15)
                                .frame(minHeight: 48)
                                .background(profile.goal == value ? Moni.mintWash : Moni.card, in: RoundedRectangle(cornerRadius: 15))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(value == profile.goal ? .isSelected : [])
                        }
                    default:
                        heading(profile.name.isEmpty ? "Tu plan está listo" : "\(profile.name), tu plan está listo", "Registrá tu próximo ingreso para ver el reparto con tu propio dinero.")
                        Panel {
                            Label(profile.frequency.rawValue + " · " + profile.currency.rawValue, systemImage: "calendar")
                            Label(profile.goal, systemImage: "flag")
                            Label(rules.isEmpty ? "Podés agregar gastos fijos cuando querás" : "\(rules.count) gastos fijos en tu reparto", systemImage: "checklist")
                        }
                    }
                    PrimaryButton(step == 4 ? "Ir a Inicio" : "Continuar", icon: "arrow.right") {
                        if step == 4 {
                            profile.name = String(cleanText(profile.name).prefix(40))
                            profile.onboarded = true
                            _ = store.change { $0.profile = profile; $0.rules = rules }
                        } else { go(step + 1) }
                    }
                }
            }
            .toolbar {
                if step > 0 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { go(step-1) } label: { Label("Atrás", systemImage: "chevron.left") }
                    }
                }
            }
            .sheet(isPresented: $editingRule) {
                NavigationStack {
                    RuleEditor(rule: nil, defaultCurrency: profile.currency, fixedOnly: true) { value in
                        rules.append(value)
                        return true
                    }
                }
            }
        }
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(Moni.muted)
        }
    }

    private func go(_ value: Int) {
        withAnimation(reduceMotion || store.profile.reduceMotion == true ? nil : .easeInOut(duration: 0.22)) { step = value }
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: MoniStore
    @State private var currency: Currency?
    @State private var sheet: HomeSheet?
    private var selected: Currency { currency ?? store.profile.currency }
    private var latest: Movement? {
        store.ledger.movements.filter { $0.kind == .income && $0.currency == selected }.max { $0.date < $1.date }
    }

    var body: some View {
        Page {
            header
            if let latest { budget(latest) }
            PrimaryButton("Registrar pago", icon: "plus") { sheet = .income }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 11) { extraButton; expenseButton }
                VStack(alignment: .leading, spacing: 11) { extraButton; expenseButton }
            }
            NavigationLink("Planear próximos cobros") {
                ForecastView(currency: selected).toolbar(.visible,for: .navigationBar)
            }.buttonStyle(.bordered)
            NavigationLink("Sobrante y ahorro") { SurplusOverview(currency: selected).toolbar(.visible, for: .navigationBar) }
                .buttonStyle(.bordered)
            NavigationLink("Próximos vencimientos") { DueOverview(currency: selected).toolbar(.visible, for: .navigationBar) }
                .buttonStyle(.bordered)
            CurrencyPicker(currency: Binding(get: { selected }, set: { currency = $0 }))
            if store.ledger.rules.isEmpty {
                EmptyState(title: "Prepará tus prioridades", detail: "Agregá tus gastos fijos y los porcentajes para repartir el sobrante.", icon: "checklist")
                NavigationLink {
                    BudgetRulesView().toolbar(.visible, for: .navigationBar)
                } label: {
                    Label("Configurar reparto", systemImage: "slider.horizontal.3")
                }.buttonStyle(.bordered)
            }
            Panel {
                Text("Tu siguiente paso").font(.headline)
                if store.profile.showStreak, store.streak > 0 {
                    Label("\(store.streak) semanas con actividad", systemImage: "flame").foregroundStyle(Moni.accent)
                        .font(.subheadline.weight(.semibold))
                }
                if let goal = store.ledger.goals.first(where: { $0.currency == selected && !$0.paused }) {
                    NavigationLink {
                        GoalDetailView(id: goal.id).toolbar(.visible, for: .navigationBar)
                    } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            Label(goal.title, systemImage: "flag").foregroundStyle(Moni.ink)
                            ProgressView(value: Double(min(goal.target, store.ledger.goalTotal(goal))), total: Double(goal.target))
                                .tint(Moni.accent)
                        }
                    }
                } else {
                    Text(store.profile.goal).foregroundStyle(Moni.muted)
                }
                NavigationLink {
                    ReportsView(initialCurrency: selected).toolbar(.visible, for: .navigationBar)
                } label: {
                    Label("Ver resumen y reportes", systemImage: "chart.bar")
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $sheet) { item in
            NavigationStack {
                switch item {
                case .income: EntryEditor(kind: .income, currency: selected)
                case .extra: EntryEditor(kind: .extra, currency: selected)
                case .expense: EntryEditor(kind: .expense, currency: selected)
                case .settings: SettingsView()
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(store.profile.frequency.homeTitle)
                    .font(.title.bold()).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button { sheet = .settings } label: {
                    Image(systemName: "slider.horizontal.3")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Configuración")
            }
            if let latest {
                Panel(tint: Moni.elevated, highlighted: true) {
                    Text("Pago registrado").font(.subheadline).foregroundStyle(Moni.muted)
                    AmountText(value: latest.amount, currency: selected)
                        .font(.largeTitle.weight(.heavy))
                        .minimumScaleFactor(0.68)
                    Text(latest.date.formatted(date: .abbreviated, time: .omitted) + " · " + selected.rawValue)
                        .font(.caption).foregroundStyle(Moni.muted)
                    AllocationBar(movement: latest)
                }
            } else {
                EmptyState(title: "Tu primer pago", detail: "Anotá cuánto recibiste para ver cómo queda tu reparto en \(selected.name.lowercased()).", icon: "wallet.bifold")
            }
        }
    }

    private var extraButton: some View {
        Button { sheet = .extra } label: {
            Label("Ingreso extra", systemImage: "bolt").frame(maxWidth: .infinity, minHeight: 36)
        }.buttonStyle(.bordered)
    }

    private var expenseButton: some View {
        Button { sheet = .expense } label: {
            Label("Registrar gasto", systemImage: "arrow.up.right").frame(maxWidth: .infinity, minHeight: 36)
        }.buttonStyle(.bordered)
    }

    private func budget(_ movement: Movement) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(store.profile.frequency == .biweekly ? "Reparto de la quincena" : "Reparto del pago")
                .font(.headline).accessibilityAddTraits(.isHeader)
                .padding(.bottom, 7)
            if movement.allocations.isEmpty {
                Text("Este pago quedó disponible para repartir. Podés editarlo desde Movimientos.")
                    .font(.subheadline).foregroundStyle(Moni.muted)
            }
            ForEach(Array(movement.allocations.enumerated()),id: \.element.id) { index,item in
                NavigationLink {
                    AllocationDetailView(item: item, movement: movement)
                } label: {
                    HStack(spacing: 8) {
                        AllocationRow(item: item, currency: selected,
                                      paid: store.ledger.paid(for: movement,allocation: item))
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Moni.muted)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .modifier(LedgerReveal(index: index))
                Divider()
            }
            HStack {
                Text("Disponible para repartir").foregroundStyle(Moni.muted)
                Spacer(minLength: 5)
                AmountText(value: store.ledger.freeBalance(of: movement), currency: selected).fontWeight(.semibold)
            }.font(.subheadline).padding(.top, 10)
            LabeledContent("Apartado") { AmountText(value: movement.amount-movement.unassigned,currency: selected) }
                .padding(.vertical, 5)
            LabeledContent("Pagado desde este ingreso") {
                AmountText(value: movement.allocations.reduce(0) { $0 + store.ledger.paid(for: movement,allocation: $1) },currency: selected)
            }.padding(.vertical, 5)
            if !movement.allocations.isEmpty {
                NavigationLink("Ajustar reparto") { RepartitionEditor(paymentID: movement.id).toolbar(.visible, for: .navigationBar) }
                    .buttonStyle(.bordered).frame(minHeight: 44)
            }
        }
    }
}

private enum HomeSheet: String, Identifiable {
    case income, extra, expense, settings
    var id: String { rawValue }
}

struct AllocationDetailView: View {
    @EnvironmentObject private var store: MoniStore
    @State private var record = false
    let item: Allocation
    let movement: Movement

    private var paid: MinorUnits { store.ledger.paid(for: movement,allocation: item) }
    private var suggested: MinorUnits { store.ledger.availableReservation(for: movement,allocation: item) }

    var body: some View {
        Page {
            Panel(tint: Moni.elevated) {
                Text("Monto reservado").font(.subheadline).foregroundStyle(Moni.muted)
                AmountText(value: item.reserved, currency: movement.currency).font(.largeTitle.bold())
                AllocationRow(item: item, currency: movement.currency, paid: paid)
            }
            if item.destination.kind != .goal {
                Panel {
                    Text("Pagos registrados desde este cobro").font(.headline)
                    AmountText(value: paid, currency: movement.currency)
                    if item.destination.kind == .rule,
                       let day = store.ledger.rules.first(where: { $0.id == item.destination.id })?.dueDay {
                        Label("Vence el día \(day) de cada mes", systemImage: "calendar")
                    }
                    Text("La reserva aparta el dinero dentro de MONI. El pago real se registra por separado.").font(.subheadline).foregroundStyle(Moni.muted)
                }
            }
            if item.destination.kind == .goal {
                NavigationLink("Ir a la meta") { GoalDetailView(id: item.destination.id) }.buttonStyle(.borderedProminent)
            } else if item.destination.kind == .debt {
                PrimaryButton("Registrar abono", icon: "checkmark") { record = true }
                NavigationLink("Ver deuda") { DebtDetailView(id: item.destination.id) }.buttonStyle(.bordered)
            } else {
                PrimaryButton("Registrar pago", icon: "checkmark") { record = true }
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $record) {
            NavigationStack {
                EntryEditor(kind: item.destination.kind == .debt ? .debtPayment : .expense,
                            currency: movement.currency, destination: item.destination,
                            defaultTitle: item.title, defaultAmount: suggested, defaultCategory: item.category,
                            sourcePayment: movement.id, sourceAllocation: item.id)
            }
        }
    }
}

private struct SurplusOverview: View {
    @EnvironmentObject private var store: MoniStore
    let currency: Currency

    var body: some View {
        let options = store.ledger.surplusOptions(currency: currency)
        let emergency = store.ledger.surplusBalance(.emergency,currency: currency)
        let investment = store.ledger.surplusBalance(.investment,currency: currency)
        Page {
            Panel(tint: Moni.elevated) {
                Text("Ahorro apartado").foregroundStyle(Moni.muted)
                AmountText(value: emergency+investment,currency: currency).font(.largeTitle.weight(.semibold))
                if options.emergencyTarget > 0 && !store.profile.hideAmounts {
                    ProgressView(value: Double(min(emergency,options.emergencyTarget)),total: Double(options.emergencyTarget))
                        .accessibilityLabel("Meta de Emergencias")
                }
            }
            ForEach(SurplusBucket.allCases) { bucket in
                let amount = store.ledger.surplusBalance(bucket,currency: currency)
                Panel {
                    LabeledContent(bucket.rawValue) { AmountText(value: amount,currency: currency) }
                    if bucket == .investment && options.pauseInvestment { Text("Aportes en pausa").font(.caption) }
                    if amount > 0 {
                        NavigationLink("Registrar salida") {
                            EntryEditor(kind: .expense,currency: currency,destination: bucket.destination,
                                        defaultTitle: bucket.rawValue,defaultCategory: bucket.category)
                        }
                    }
                }
            }
            NavigationLink("Reglas del sobrante") { SurplusSettingsView(currency: currency,options: options) }.buttonStyle(.bordered)
        }
        .navigationTitle("Sobrante y ahorro")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DueOverview: View {
    @EnvironmentObject private var store: MoniStore
    let currency: Currency
    private var upcoming: [(rule: BudgetRule, date: Date)] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        guard let first = calendar.dateInterval(of: .month, for: today)?.start else { return [] }
        return store.ledger.rules.compactMap { rule -> (BudgetRule, Date)? in
            guard rule.currency == currency, let day = rule.dueDay else { return nil }
            func date(for start: Date) -> Date? {
                let maxDay = calendar.range(of: .day, in: .month, for: start)?.count ?? 28
                return calendar.date(byAdding: .day,value: min(day,maxDay)-1,to: start)
            }
            if let current = date(for: first), current >= today { return (rule,current) }
            guard let next = calendar.date(byAdding: .month,value: 1,to: first), let result = date(for: next) else { return nil }
            return (rule,result)
        }.sorted { $0.1 < $1.1 }
    }

    var body: some View {
        Page {
            if let next = store.profile.nextPayDate {
                Text("Próximo cobro · " + next.formatted(date: .abbreviated,time: .omitted))
            }
            if upcoming.isEmpty { Text("Agregá un día de vencimiento a tus gastos fijos.") }
            ForEach(upcoming.map { $0.rule }) { rule in
                if let date = upcoming.first(where: { $0.rule.id == rule.id })?.date {
                    Panel {
                        Label(rule.title,systemImage: "calendar").font(.headline)
                        Text(date.formatted(date: .abbreviated,time: .omitted))
                        if let next = store.profile.nextPayDate, next >= Calendar.current.startOfDay(for: .now), date <= next {
                            StatusNote(title: "Antes o el día del próximo cobro",warning: true)
                        }
                    }
                }
            }
        }
        .navigationTitle("Vencimientos")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct RepartitionEditor: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let paymentID: UUID
    @State private var operation: AdjustmentOperation = .move
    @State private var from: UUID?
    @State private var to: UUID?
    @State private var amount = ""
    @State private var reason = ""
    @State private var repeatChange = false
    @State private var candidate: Proposal?
    @State private var undo: Undo?

    private var payment: Movement? { store.ledger.movements.first { $0.id == paymentID } }

    var body: some View {
        Page {
            if let payment, let candidate {
                Panel {
                    Text(candidate.reason).font(.headline)
                    LabeledContent("Libre antes") { AmountText(value: candidate.before,currency: payment.currency) }
                    LabeledContent("Libre después") { AmountText(value: candidate.after,currency: payment.currency) }
                    ForEach(candidate.movement.allocations) { line in
                        if let previous = payment.allocations.first(where: { $0.id == line.id }), previous.reserved != line.reserved || previous.requested != line.requested {
                            LabeledContent(line.title) {
                                VStack(alignment: .trailing) {
                                    AmountText(value: previous.reserved,currency: payment.currency)
                                    AmountText(value: line.reserved,currency: payment.currency)
                                }
                            }
                        }
                    }
                }
                PrimaryButton("Aplicar ajuste",icon: "checkmark") { apply(candidate) }
                Button("Volver a editar") { self.candidate = nil }.frame(minHeight: 44)
            } else if let payment {
                Panel {
                    Picker("Operación",selection: $operation) {
                        ForEach(AdjustmentOperation.allCases) { Text($0.rawValue).tag($0) }
                    }
                    if operation != .assign {
                        Picker("Destino de origen",selection: $from) {
                            Text("Seleccioná").tag(nil as UUID?)
                            ForEach(payment.allocations) { Text($0.title).tag(Optional($0.id)) }
                        }
                        if operation == .move {
                            Picker("Destino que recibe",selection: $to) {
                                Text("Seleccioná").tag(nil as UUID?)
                                ForEach(payment.allocations.filter { $0.id != from }) { Text($0.title).tag(Optional($0.id)) }
                            }
                        }
                        MoneyField(title: "Monto",value: $amount,currency: payment.currency)
                    }
                    TextField("Motivo del ajuste",text: $reason)
                    if operation == .charge || operation == .discount {
                        Toggle("Modificar también el monto fijo futuro",isOn: $repeatChange)
                    }
                }
                PrimaryButton("Revisar ajuste",icon: "arrow.right") { preview(payment) }
                if let undo, undo.saved == store.ledger {
                    Button("Deshacer último ajuste",systemImage: "arrow.uturn.backward") {
                        if store.change({ $0 = undo.previous }) { self.undo = nil }
                    }.frame(minHeight: 44)
                }
                if let log = payment.adjustments, !log.isEmpty {
                    Panel {
                        DisclosureGroup("Historial de ajustes") {
                            ForEach(log.indices.reversed(),id: \.self) { index in
                                Text(log[index].reason)
                                Text(log[index].date.formatted(date: .abbreviated,time: .shortened)).font(.caption)
                            }
                        }
                    }
                }
            } else {
                Text("Este pago ya no está disponible.")
            }
        }
        .navigationTitle("Ajustar reparto")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func preview(_ payment: Movement) {
        let note = String(cleanText(reason).prefix(120))
        guard !note.isEmpty else { store.message = "Escribí un motivo para el ajuste."; return }
        var draft = payment
        let before = store.ledger.freeBalance(of: payment)
        var changedRule: BudgetRule?
        if operation == .assign {
            let options = store.ledger.surplusOptions(currency: payment.currency)
            let available = before - options.free
            guard available > 0 else { store.message = "No queda dinero adicional para repartir."; return }
            var freePayment = payment
            freePayment.amount = available + options.free
            let personal = payment.allocations.first { $0.destination == SurplusBucket.personal.destination }?.reserved ?? 0
            let additions = BudgetEngine.splitSurplus(for: freePayment,base: [],ledger: store.ledger,existingPersonal: personal)
            for line in additions {
                if let index = draft.allocations.firstIndex(where: { $0.destination == line.destination }) {
                    draft.allocations[index].reserved += line.reserved
                } else { draft.allocations.append(line) }
            }
        } else {
            guard let from, let index = draft.allocations.firstIndex(where: { $0.id == from }),
                  let units = MoneyInput.parse(amount), units > 0 else {
                store.message = "Elegí un destino y un monto mayor a cero."
                return
            }
            var line = draft.allocations[index]
            let paid = store.ledger.paid(for: draft,allocation: line)
            if operation == .move || operation == .release {
                guard line.reserved-units >= paid else { store.message = "El monto supera lo que podés liberar."; return }
                if operation == .move {
                    guard let to, to != from, let target = draft.allocations.firstIndex(where: { $0.id == to }) else {
                        store.message = "Elegí el destino que recibe el dinero."
                        return
                    }
                    draft.allocations[target].reserved += units
                }
                line.reserved -= units
            } else {
                guard var rule = store.ledger.rules.first(where: {
                    ($0.id == line.ruleID || Destination(.rule,$0.id) == line.destination) && $0.mode == .fixed
                }) else { store.message = "Elegí un gasto fijo para corregir el monto."; return }
                let delta = operation == .charge ? units : -units
                let required = line.requested+delta
                guard required >= paid, required <= MoneyInput.maximum else {
                    store.message = "El ajuste dejaría el gasto por debajo de lo pagado o fuera del rango."
                    return
                }
                line.requested = required
                line.reserved = max(paid,min(required,line.reserved+max(0,before)))
                if let obligation = line.monthlyObligation { line.monthlyObligation = max(0,obligation+delta) }
                if repeatChange {
                    rule.value += delta
                    guard (1...MoneyInput.maximum).contains(rule.value) else {
                        store.message = "Revisá el monto de los pagos futuros."
                        return
                    }
                    changedRule = rule
                }
            }
            draft.allocations[index] = line
        }
        let after = store.ledger.freeBalance(of: draft)
        guard after >= 0 else { store.message = "El ajuste supera el saldo del pago."; return }
        var preview = store.ledger
        guard let index = preview.movements.firstIndex(where: { $0.id == draft.id }) else { return }
        preview.movements[index] = draft
        do { try preview.validate() } catch { store.message = error.localizedDescription; return }
        withAnimation(reduceMotion || store.profile.reduceMotion == true ? nil : .easeInOut(duration: 0.22)) {
            candidate = Proposal(movement: draft,rule: changedRule,reason: note,before: before,after: after,original: payment)
        }
    }

    private func apply(_ proposal: Proposal) {
        guard payment == proposal.original else { candidate = nil; store.message = "El reparto cambió. Revisalo de nuevo."; return }
        var updated = proposal.movement
        updated.adjustments = (updated.adjustments ?? []) + [RepartitionChange(reason: proposal.reason,before: proposal.before,after: proposal.after)]
        let previous = store.ledger
        if store.change({ ledger in
            if let index = ledger.movements.firstIndex(where: { $0.id == self.paymentID }) { ledger.movements[index] = updated }
            if let rule = proposal.rule, let index = ledger.rules.firstIndex(where: { $0.id == rule.id }) { ledger.rules[index] = rule }
        }) {
            undo = Undo(previous: previous,saved: store.ledger)
            candidate = nil
            amount = ""
            reason = ""
        }
    }

    private enum AdjustmentOperation: String, CaseIterable, Identifiable {
        case move = "Mover entre destinos", release = "Liberar reserva", discount = "Descuento", charge = "Cargo adicional", assign = "Repartir disponible"
        var id: String { rawValue }
    }
    private struct Proposal {
        let movement: Movement
        let rule: BudgetRule?
        let reason: String
        let before: MinorUnits
        let after: MinorUnits
        let original: Movement
    }
    private struct Undo { let previous: Ledger; let saved: Ledger }
}

struct ForecastView: View {
    @EnvironmentObject private var store: MoniStore
    let currency: Currency
    @State private var reference = Date.now
    @State private var salary = ""
    @State private var extra = ""
    @State private var marked: Set<UUID> = []
    @State private var showingEntry = false

    private var schedule: PaySchedule { store.profile.paySchedule ?? PaySchedule() }
    private var frequency: PayFrequency { store.profile.frequency == .flexible ? .biweekly : store.profile.frequency }
    private var period: PayWindow? { schedule.period(reference: reference,frequency: frequency) }
    private var key: String { period?.key(currency: currency,frequency: frequency) ?? "" }
    private var saved: ForecastDraft { store.ledger.forecasts?[key] ?? ForecastDraft() }

    var body: some View {
        Page {
            if let period {
                Panel {
                    HStack {
                        Button("Anterior") { reference=period.previous }
                        Spacer()
                        Button("Actual") { reference = .now }
                        Spacer()
                        Button("Siguiente") { reference=period.next }
                    }
                    DatePicker("Ir a una fecha",selection: $reference,displayedComponents: .date)
                    Text(period.start.formatted(date: .abbreviated,time: .omitted)+" – "+period.end.formatted(date: .abbreviated,time: .omitted))
                        .font(.headline)
                    NavigationLink("Configurar calendario") { PayScheduleEditor(schedule: schedule,frequency: frequency) }
                }
                Panel {
                    MoneyField(title: "Salario estimado",value: $salary,currency: currency)
                    MoneyField(title: "Extra conectado al borrador",value: $extra,currency: currency)
                    if saved.extra>0 { Button("Quitar extra") { extra="0"; save() } }
                    PrimaryButton("Guardar y calcular") { save() }
                }
                if saved.amount>0 { summary(period) }
                if store.ledger.movements.contains(where: { $0.forecastKey==key }) {
                    Text("Este borrador ya se confirmó como cobro.")
                } else if saved.amount>0 && period.start<=Date.now {
                    PrimaryButton("Confirmar cobro con el borrador") { showingEntry=true }
                }
            }
        }
        .navigationTitle("Calendario de cobros")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .onChange(of: key) { _,_ in reload() }
        .sheet(isPresented: $showingEntry) {
            if let period {
                NavigationStack {
                    EntryEditor(kind: .income,currency: currency,defaultTitle: "Cobro del período",defaultAmount: saved.amount,
                                forecastKey: key,defaultDate: period.start)
                }
            }
        }
    }

    private func summary(_ period: PayWindow) -> some View {
        var payment=Movement(title: "Proyección",kind: .income,amount: saved.amount,currency: currency,date: period.start)
        payment.payFrequency=frequency
        let forecast=BudgetEngine.coordinatedPlan(for: payment,ledger: store.ledger)
        return Panel(tint: Moni.elevated) {
            Text("Reparto estimado").font(.headline)
            if forecast.shortfall>0 { StatusNote(title: "Falta dinero para cubrir los compromisos.",warning: true) }
            ForEach(forecast.lines.indices,id: \.self) { index in
                let allocation=forecast.lines[index]
                let marker=allocation.ruleID ?? allocation.destination.id
                Toggle(isOn: Binding(get: { marked.contains(marker) },set: { value in
                    if value { marked.insert(marker) } else { marked.remove(marker) }
                    let markers=Array(marked)
                    store.change { $0.forecasts?[key]?.marked=markers }
                })) {
                    AllocationRow(item: allocation,currency: currency)
                }
                .contextMenu {
                    if !store.profile.hideAmounts {
                        Button("Copiar monto") { UIPasteboard.general.string=MoneyInput.string(allocation.reserved) }
                    }
                }
            }
            LabeledContent("Disponible sin asignar") { AmountText(value: forecast.remaining,currency: currency) }
        }
    }

    private func reload() {
        salary=MoneyInput.string(saved.salary)
        extra=MoneyInput.string(saved.extra)
        marked=Set(saved.marked)
    }

    private func save() {
        guard !key.isEmpty,let salary=MoneyInput.parse(salary),let extra=MoneyInput.parse(extra),
              salary+extra<=MoneyInput.maximum else { store.message="Revisá los montos estimados."; return }
        let draft=ForecastDraft(salary: salary,extra: extra,marked: Array(marked))
        store.change { ledger in
            if ledger.profile.paySchedule == nil { ledger.profile.paySchedule=schedule }
            var drafts=ledger.forecasts ?? [:]
            drafts[key]=draft
            ledger.forecasts=drafts
        }
    }
}
