import SwiftUI
import MoniCore

struct EntryEditor: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.dismiss) private var dismiss
    let kind: RecordKind
    let destination: Destination?
    let existing: Movement?
    let sourcePayment: UUID?
    let sourceAllocation: UUID?
    let forecastKey: String?
    @State private var currency: Currency
    @State private var title: String
    @State private var amount: String
    @State private var date: Date
    @State private var category: BudgetCategory
    @State private var note: String
    @State private var interest: String
    @State private var expenseDestination: Destination?
    @State private var stage: EntryStage?
    @State private var saving = false
    @State private var showDetails = false

    init(kind: RecordKind, currency: Currency, destination: Destination? = nil, defaultTitle: String = "",
         defaultAmount: MinorUnits = 0, defaultCategory: BudgetCategory = .other, existing: Movement? = nil,
         sourcePayment: UUID? = nil, sourceAllocation: UUID? = nil,
         forecastKey: String? = nil, defaultDate: Date = .now) {
        self.kind = kind
        self.destination = destination
        self.existing = existing
        self.sourcePayment = existing?.sourcePayment ?? sourcePayment
        self.sourceAllocation = existing?.sourceAllocation ?? sourceAllocation
        self.forecastKey = existing?.forecastKey ?? forecastKey
        _currency = State(initialValue: existing?.currency ?? currency)
        _title = State(initialValue: existing?.title ?? defaultTitle)
        _amount = State(initialValue: existing.map { MoneyInput.string($0.amount) } ?? (defaultAmount > 0 ? MoneyInput.string(defaultAmount) : ""))
        _date = State(initialValue: existing?.date ?? defaultDate)
        _category = State(initialValue: existing?.category ?? defaultCategory)
        _note = State(initialValue: existing?.note ?? "")
        _interest = State(initialValue: existing.map { MoneyInput.string($0.interest) } ?? "")
        _expenseDestination = State(initialValue: existing?.destination ?? destination)
    }

    private var primaryTitle: String {
        existing != nil ? "Editar movimiento" : "Registrar \(kind.rawValue.lowercased())"
    }

    private var ruleChoices: [NamedDestination] {
        store.namedDestinations(currency: currency).filter { $0.destination.kind == .rule }
    }

    var body: some View {
        Form {
            Section("Datos del movimiento") {
                MoneyField(title: "Monto", value: $amount, currency: currency)
                if kind == .expense {
                    Picker("Categoría", selection: $category) {
                        ForEach(BudgetCategory.allCases) { item in Text(item.rawValue).tag(item) }
                    }
                }
                DisclosureGroup("Más detalles", isExpanded: $showDetails) {
                    TextField(kind.isIncome ? "Origen (opcional)" : "Concepto", text: $title)
                    if destination == nil && existing == nil && forecastKey == nil {
                        Picker("Moneda", selection: $currency) {
                            ForEach(Currency.allCases) { item in Text(item.rawValue).tag(item) }
                        }
                        .onChange(of: currency) { _, _ in expenseDestination = nil }
                    } else {
                        LabeledContent("Moneda", value: currency.rawValue)
                    }
                    DatePicker("Fecha", selection: $date, in: ...Date.now, displayedComponents: .date)
                    if kind == .expense {
                        if destination == nil && !ruleChoices.isEmpty {
                            Picker("Vincular con un gasto fijo", selection: $expenseDestination) {
                                Text("Sin vincular").tag(nil as Destination?)
                                ForEach(ruleChoices) { item in Text(item.title).tag(Optional(item.destination)) }
                            }
                        }
                    }
                    TextField("Nota (opcional)", text: $note, axis: .vertical).lineLimit(1...3)
                }
                if kind == .debtPayment {
                    MoneyField(title: "Interés incluido", value: $interest, currency: currency)
                }
            }
            if kind == .debtPayment {
                Section {
                    Text("Ingresá el interés que te cobró el acreedor, si lo conocés. El resto se descuenta del principal.")
                        .foregroundStyle(Moni.muted)
                }
            }
            if kind.isIncome && existing == nil {
                Section {
                    Text(kind == .extra || store.profile.allocationBehavior == .review
                         ? "Podés revisar y editar el reparto antes de confirmarlo."
                         : "MONI guardará el reparto con tus reglas actuales. Si falta cubrir un monto fijo, te pedirá revisarlo.")
                        .foregroundStyle(Moni.muted)
                }
            }
            Section {
                PrimaryButton(kind.isIncome && (existing != nil || kind == .extra || store.profile.allocationBehavior == .review) ? "Continuar al reparto" : "Guardar", icon: "arrow.right") {
                    submit()
                }.disabled(saving)
            }.listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .background(Moni.paper)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(primaryTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
        }
        .navigationDestination(isPresented: Binding(get: { stage != nil }, set: { if !$0 { stage = nil } })) {
            if let stage {
                if stage.chooseExtra {
                    ExtraPicker(movement: stage.movement, onCommit: save, onClose: { dismiss() })
                } else {
                    PlanReview(movement: stage.movement, existingID: existing?.id, onCommit: save, onClose: { dismiss() })
                }
            }
        }
    }

    private func submit() {
        guard let units = MoneyInput.parse(amount), units > 0 else {
            store.message = "Ingresá un monto mayor a 0, con hasta dos decimales."
            return
        }
        let cleanedTitle = cleanText(title)
        let interestValue: MinorUnits
        if cleanText(interest).isEmpty { interestValue = 0 }
        else if let parsed = MoneyInput.parse(interest), parsed <= units { interestValue = parsed }
        else {
            store.message = "El interés debe estar entre cero y el monto del abono."
            return
        }
        let label = cleanedTitle.isEmpty ? kind.rawValue : String(cleanedTitle.prefix(120))
        let selectedCategory = kind.isGoalTransfer ? .savings : kind == .debtPayment ? .debt : category
        let target = kind == .expense ? expenseDestination : destination ?? existing?.destination
        var movement = Movement(title: label, kind: kind, amount: units, currency: currency, date: date,
                                category: selectedCategory, destination: target, interest: interestValue,
                                note: String(cleanText(note).prefix(500)))
        movement.forecastKey = forecastKey
        movement.payFrequency = existing?.payFrequency ?? store.profile.frequency
        movement.sourcePayment = sourcePayment
        movement.sourceAllocation = sourceAllocation
        if let existing {
            movement.pendingSource = existing.pendingSource
            movement.adjustments = existing.adjustments
            movement.coordinated = existing.coordinated
            movement.id = existing.id
            movement.allocations = existing.allocations
        }
        if movement.sourcePayment != nil {
            guard let funding = store.ledger.funding(for: movement) else {
                store.message = "El pago supera las reservas y el saldo libre de este compromiso."
                return
            }
            movement.funding = funding
        }
        if kind == .extra && existing == nil {
            stage = EntryStage(movement: movement, chooseExtra: true)
        } else if kind.isIncome {
            if existing == nil {
                movement.coordinated = true
                movement.allocations = BudgetEngine.coordinatedPlan(for: movement, ledger: store.ledger).lines
            }
            if existing == nil && forecastKey == nil && store.profile.allocationBehavior == .automatic && !movement.allocations.contains(where: { $0.shortfall > 0 }) {
                _ = finish(movement)
            } else {
                stage = EntryStage(movement: movement, chooseExtra: false)
            }
        } else { _ = finish(movement) }
    }

    @discardableResult
    private func finish(_ movement: Movement) -> Bool {
        let saved = save(movement)
        if saved { dismiss() }
        return saved
    }

    private func save(_ movement: Movement) -> Bool {
        guard !saving else { return false }
        saving = true
        let saved = existing == nil ? store.add(movement) : store.edit(movement)
        if !saved { saving = false }
        return saved
    }
}

private struct EntryStage {
    let movement: Movement
    let chooseExtra: Bool
}

struct ExtraPicker: View {
    @EnvironmentObject private var store: MoniStore
    let movement: Movement
    let onCommit: (Movement) -> Bool
    let onClose: () -> Void
    @State private var strategy: ExtraStrategy = .split
    @State private var share = 6250
    @State private var next: Movement?
    @State private var confirmConnect = false

    var body: some View {
        Page {
            Panel(tint: Moni.elevated) {
                Text("Monto para repartir").foregroundStyle(Moni.muted).font(.subheadline)
                AmountText(value: movement.amount, currency: movement.currency).font(.largeTitle.bold())
            }
            Button("Conectar al borrador del período") { confirmConnect=true }
                .buttonStyle(.bordered)
            ForEach(ExtraStrategy.allCases) { item in
                let plan = BudgetEngine.extra(item, amount: movement.amount, currency: movement.currency, ledger: store.ledger, debtShareBasisPoints: share)
                Button {
                    strategy = item
                } label: {
                    Panel(tint: strategy == item ? Moni.mintWash : Moni.card) {
                        HStack {
                            Label(item.rawValue, systemImage: item == .split ? "arrow.triangle.branch" : item.icon)
                                .font(.headline)
                            Spacer()
                            Image(systemName: strategy == item ? "checkmark.circle.fill" : "circle").foregroundStyle(Moni.accent)
                        }
                        if plan.lines.isEmpty {
                            Text("Creá una deuda o una meta en esta moneda para recibir una sugerencia aquí.")
                                .font(.caption).foregroundStyle(Moni.muted)
                        } else {
                            ForEach(plan.lines) { allocation in
                                HStack {
                                    Text(allocation.title)
                                    Spacer(minLength: 6)
                                    AmountText(value: allocation.reserved, currency: movement.currency)
                                }.font(.subheadline)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == strategy ? .isSelected : [])
            }
            if strategy == .split {
                Panel {
                    Stepper(value: $share, in: 0...10_000, step: 250) {
                        Text("Deuda \(MoneyInput.string(Int64(share))) % · Meta \(MoneyInput.string(Int64(10_000 - share))) %")
                    }
                }
            }
            if store.ledger.debts.allSatisfy({ $0.currency != movement.currency }) && store.ledger.goals.allSatisfy({ $0.currency != movement.currency }) {
                StatusNote(title: "Podés elegir otro destino o dejar el dinero disponible en la revisión.", icon: "info.circle")
            }
            PrimaryButton("Revisar y confirmar", icon: "arrow.right") {
                var draft = movement
                if strategy == .smart { draft.pendingSource = BudgetEngine.pendingPayment(currency: movement.currency,ledger: store.ledger)?.id }
                draft.allocations = BudgetEngine.extra(strategy, amount: movement.amount, currency: movement.currency, ledger: store.ledger, debtShareBasisPoints: share).lines
                next = draft
            }
        }
        .confirmationDialog("¿Conectar este extra?",isPresented: $confirmConnect,titleVisibility: .visible) {
            Button("Usar como extra del borrador") { connectExtra() }
            Button("Cancelar",role: .cancel) {}
        } message: {
            Text("El extra sustituye el importe extra del borrador del cobro y se registra cuando confirmés ese cobro.")
        }
        .navigationTitle("Tu ingreso extra")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: Binding(get: { next != nil }, set: { if !$0 { next = nil } })) {
            if let next { PlanReview(movement: next, existingID: nil, onCommit: onCommit, onClose: onClose) }
        }
    }
    private func connectExtra() {
        let frequency=store.profile.frequency == .flexible ? .biweekly : store.profile.frequency
        let schedule=store.profile.paySchedule ?? PaySchedule()
        guard let window=schedule.period(reference: movement.date,frequency: frequency) else { return }
        let key=window.key(currency: movement.currency,frequency: frequency)
        if store.ledger.movements.contains(where: { $0.forecastKey==key }) {
            store.message="Ese borrador ya se confirmó. Registrá el extra por separado."
            return
        }
        var draft=store.ledger.forecasts?[key] ?? ForecastDraft()
        draft.extra=movement.amount
        guard draft.amount<=MoneyInput.maximum else { store.message="El borrador supera el monto máximo."; return }
        if store.change({ ledger in
            if ledger.profile.paySchedule == nil { ledger.profile.paySchedule=schedule }
            var drafts=ledger.forecasts ?? [:]
            drafts[key]=draft
            ledger.forecasts=drafts
        }) { onClose() }
    }
}

struct PlanReview: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let movement: Movement
    let existingID: UUID?
    let onCommit: (Movement) -> Bool
    let onClose: () -> Void
    @State private var allocations: [Allocation]
    @State private var inputs: [UUID: String]
    @State private var editing = false
    @State private var confirmation: Movement?

    init(movement: Movement, existingID: UUID?, onCommit: @escaping (Movement) -> Bool, onClose: @escaping () -> Void) {
        self.movement = movement
        self.existingID = existingID
        self.onCommit = onCommit
        self.onClose = onClose
        _allocations = State(initialValue: movement.allocations)
        _inputs = State(initialValue: Dictionary(uniqueKeysWithValues: movement.allocations.map { ($0.id, MoneyInput.string($0.reserved)) }))
    }

    private var draft: Movement? {
        var next = movement
        var edited: [Allocation] = []
        for var item in allocations {
            guard let value = MoneyInput.parse(inputs[item.id, default: "0"]) else { return nil }
            item.reserved = value
            edited.append(item)
        }
        next.allocations = edited
        return next
    }

    var body: some View {
        Page {
            if let confirmation {
                confirmed(confirmation)
            } else {
                review
            }
        }
        .navigationTitle(confirmation == nil ? "Revisá el reparto" : "Reparto confirmado")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(confirmation != nil)
    }

    @ViewBuilder
    private var review: some View {
        Panel(tint: Moni.elevated) {
            Text(movement.kind == .extra ? "Tu ingreso extra" : "Tu pago").font(.subheadline).foregroundStyle(Moni.muted)
            AmountText(value: movement.amount, currency: movement.currency).font(.largeTitle.bold())
            if let draft, draft.unassigned >= 0 { AllocationBar(movement: draft) }
        }
        if let draft {
            if draft.allocations.contains(where: { line in SurplusBucket.allCases.contains { $0.destination == line.destination } }), !editing {
                DisclosureGroup("¿Por qué este reparto?") {
                    Text("El sobrante se divide entre personales y ahorro de acuerdo con tu meta de Emergencias.")
                    ForEach(SurplusPreset.allCases) { preset in
                        Button(preset.rawValue) {
                            allocations = BudgetEngine.splitSurplus(for: movement, base: draft.allocations, ledger: store.ledger, preset: preset)
                            inputs = Dictionary(uniqueKeysWithValues: allocations.map { ($0.id, MoneyInput.string($0.reserved)) })
                        }
                    }
                }
            }
            if draft.unassigned < 0 {
                StatusNote(title: "El reparto supera el monto registrado.", icon: "exclamationmark.triangle", warning: true)
            } else {
                Panel {
                    LabeledContent {
                        AmountText(value: draft.unassigned, currency: movement.currency).fontWeight(.semibold)
                    } label: { Text("Disponible para repartir") }
                    if draft.allocations.contains(where: { $0.shortfall > 0 }) {
                        StatusNote(title: "Algunas prioridades quedan pendientes. Podés ver los faltantes abajo.", icon: "exclamationmark.triangle", warning: true)
                    }
                }
            }
        } else {
            StatusNote(title: "Revisá el formato de los montos.", warning: true)
        }
        Panel {
            if allocations.isEmpty { Text("Aún no hay destinos asignados.").foregroundStyle(Moni.muted) }
            ForEach(allocations) { item in
                if editing {
                    MoneyField(title: item.title, value: Binding(
                        get: { inputs[item.id, default: "0"] },
                        set: { inputs[item.id] = $0 }
                    ), currency: movement.currency)
                    if item.requested == 0 {
                        Button("Quitar \(item.title)", role: .destructive) { allocations.removeAll { $0.id == item.id } }
                            .font(.subheadline)
                    }
                } else {
                    AllocationRow(item: draft?.allocations.first(where: { $0.id == item.id }) ?? item, currency: movement.currency)
                }
                Divider()
            }
            Button(editing ? "Terminar edición" : "Editar montos") {
                withAnimation((reduceMotion || store.profile.reduceMotion == true) ? nil : .easeInOut(duration: 0.18)) { editing.toggle() }
            }
            let choices = store.namedDestinations(currency: movement.currency).filter { choice in
                !allocations.contains { $0.destination == choice.destination }
            }
            if !choices.isEmpty {
                Menu {
                    ForEach(choices) { choice in
                        Button(choice.title) {
                            let added = Allocation(title: choice.title, category: choice.category, destination: choice.destination, reserved: 0, requested: 0)
                            inputs[added.id] = "0"
                            allocations.append(added)
                            editing = true
                        }
                    }
                } label: { Label("Agregar destino", systemImage: "plus.circle") }
            }
            if existingID != nil && movement.kind == .income {
                Button("Recalcular con mis reglas actuales") { recalculate() }
            }
        }
        PrimaryButton("Confirmar reparto", icon: "checkmark") {
            guard let draft, draft.unassigned >= 0, onCommit(draft) else { return }
            withAnimation(reduceMotion || store.profile.reduceMotion == true || !store.profile.celebrations ? nil : .easeOut(duration: 0.24)) {
                confirmation = draft
            }
        }.disabled(draft == nil || (draft?.unassigned ?? -1) < 0)
    }

    private func confirmed(_ saved: Movement) -> some View {
        let housing = saved.allocations.first { $0.category == .housing && $0.requested > 0 && $0.shortfall == 0 }
        let pending = saved.allocations.first { $0.shortfall > 0 }
        return VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(Moni.accent)
                .frame(width: 98, height: 98)
                .background(Moni.mintWash, in: Circle())
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            Text(housing != nil && store.profile.celebrations ? "¡Alquiler cubierto!" : "Tu reparto quedó guardado")
                .font(.title.bold()).accessibilityAddTraits(.isHeader)
            Panel {
                LabeledContent {
                    AmountText(value: saved.unassigned, currency: saved.currency).fontWeight(.semibold)
                } label: { Text("Disponible para repartir") }
                if let pending {
                    StatusNote(title: "Próximo paso · \(pending.title)", icon: "exclamationmark.triangle", warning: true)
                }
            }
            PrimaryButton("Listo", icon: "checkmark", action: onClose)
        }
    }

    private func recalculate() {
        var base = store.ledger
        base.movements.removeAll { $0.id == existingID }
        let fresh = BudgetEngine.coordinatedPlan(for: movement, ledger: base).lines
        allocations = fresh
        inputs = Dictionary(uniqueKeysWithValues: fresh.map { ($0.id, MoneyInput.string($0.reserved)) })
    }
}
