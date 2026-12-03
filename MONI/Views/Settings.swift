import SwiftUI
import UniformTypeIdentifiers
import MoniCore

struct SettingsView: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.dismiss) private var dismiss
    @State private var exporting = false
    @State private var importing = false
    @State private var pendingRestore: Ledger?
    @State private var confirmRestore = false
    @State private var confirmReset = false
    @State private var backup: ExportDocument?

    var body: some View {
        Form {
            Section("Tu perfil") {
                TextField("Tu nombre", text: profile(\.name))
                TextField("Edad (opcional)",text: Binding(
                    get: { store.profile.age.map { String($0) } ?? "" },
                    set: { value in
                        if value.isEmpty { store.change { $0.profile.age=nil } }
                        else if let age=Int(value), (1...120).contains(age) { store.change { $0.profile.age=age } }
                    }
                )).keyboardType(.numberPad)
                Picker("Tolerancia al riesgo",selection: Binding(
                    get: { store.profile.risk ?? "balanced" },
                    set: { risk in store.change { $0.profile.risk=risk } }
                )) {
                    Text("Conservadora").tag("conservative")
                    Text("Equilibrada").tag("balanced")
                    Text("Crecimiento").tag("growth")
                }
                Toggle("Reducir ocio en ingresos bajos",isOn: Binding(
                    get: { store.profile.lowerPersonalWeight == true },
                    set: { value in store.change { $0.profile.lowerPersonalWeight=value } }
                ))
                Picker("Moneda principal", selection: profile(\.currency)) {
                    ForEach(Currency.allCases) { value in Text(value.rawValue).tag(value) }
                }
                Picker("Frecuencia de pago", selection: profile(\.frequency)) {
                    ForEach(PayFrequency.allCases) { value in Text(value.rawValue).tag(value) }
                }
                Picker("Tu objetivo", selection: profile(\.goal)) {
                    ForEach(["Organizar mis pagos","Reducir mis deudas","Crear una reserva","Ahorrar para una meta"], id: \.self) {
                        Text($0).tag($0)
                    }
                }
            }
            Section("Reparto") {
                NavigationLink("Calendario de cobros") { PayScheduleEditor(schedule: store.profile.paySchedule ?? PaySchedule(),frequency: store.profile.frequency) }
                NavigationLink("Conversión de moneda") { ForecastConversion(currency: store.profile.currency,rate: store.profile.exchangeRate ?? 51_000) }
                NavigationLink("Gastos y prioridades") { BudgetRulesView() }
                NavigationLink("Reglas del sobrante") { SurplusSettingsView(currency: store.profile.currency, options: store.ledger.surplusOptions(currency: store.profile.currency)) }
                Picker("Modo de reparto", selection: profile(\.allocationBehavior)) {
                    ForEach(AllocationBehavior.allCases) { value in Text(value.rawValue).tag(value) }
                }
                Text("El ingreso extra siempre se revisa antes de guardarlo.")
                    .font(.footnote).foregroundStyle(Moni.muted)
            }
            Section("Apariencia") {
                Picker("Tema", selection: profile(\.appearance)) {
                    ForEach(Appearance.allCases) { value in Text(value.rawValue).tag(value) }
                }
                Toggle("Reducir movimiento en MONI", isOn: Binding(get: { store.profile.reduceMotion == true },
                    set: { value in store.change { $0.profile.reduceMotion = value } }))
                Toggle("Vibración al confirmar", isOn: profile(\.haptics))
                Toggle("Celebrar hitos", isOn: profile(\.celebrations))
                Toggle("Mostrar mi racha semanal", isOn: profile(\.showStreak))
            }
            Section("Recordatorios") {
                Toggle("Notificaciones", isOn: Binding(get: { store.profile.reminders }, set: { value in
                    Task { await store.setReminders(value) }
                }))
                Toggle("Indicar próximo cobro", isOn: Binding(
                    get: { store.profile.nextPayDate != nil },
                    set: { enabled in store.change { $0.profile.nextPayDate = enabled ? .now : nil } }
                ))
                if store.profile.nextPayDate != nil {
                    DatePicker("Próximo cobro", selection: Binding(
                        get: { store.profile.nextPayDate ?? .now },
                        set: { date in store.change { $0.profile.nextPayDate = date } }
                    ), displayedComponents: .date)
                }
            }
            Section("Privacidad") {
                Toggle("Bloquear con Face ID o código", isOn: Binding(get: { store.profile.lock }, set: { value in
                    Task { await store.setLock(value) }
                })).disabled(store.authenticating)
                Toggle("Ocultar montos en las vistas", isOn: profile(\.hideAmounts))
            }
            Section("Datos") {
                NavigationLink("Reportes y exportación") { ReportsView(initialCurrency: store.profile.currency) }
                Button("Guardar respaldo local", systemImage: "square.and.arrow.up") { exportBackup() }
                Button("Restaurar un respaldo", systemImage: "square.and.arrow.down") { importing = true }
                Button("Empezar de cero",role: .destructive) { confirmReset=true }
                Text("MONI guarda tus datos en este iPhone. Guardá el respaldo en un lugar privado si querés restaurarlo en otro equipo.")
                    .font(.footnote).foregroundStyle(Moni.muted)
            }
            Section {
                NavigationLink("Ayuda") { HelpView() }
                LabeledContent("Versión", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Moni.paper)
        .navigationTitle("Configuración")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        .fileExporter(isPresented: $exporting, document: backup, contentType: .json, defaultFilename: "MONI-respaldo") { result in
            if case .failure(let error) = result { store.message = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                pendingRestore = try store.prepareRestore(result.get())
                confirmRestore = true
            } catch {
                store.message = "El archivo no se pudo leer como un respaldo de MONI."
            }
        }
        .confirmationDialog("¿Empezar de cero?",isPresented: $confirmReset,titleVisibility: .visible) {
            Button("Borrar datos",role: .destructive) {
                if store.change({ $0=Ledger() }) { dismiss() }
            }
            Button("Cancelar",role: .cancel) {}
        } message: {
            Text("Se eliminarán los registros y borradores de este iPhone. Podés guardar un respaldo antes.")
        }
        .confirmationDialog("¿Restaurar estos datos?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Restaurar respaldo", role: .destructive) {
                if let pendingRestore { store.restore(pendingRestore) }
                pendingRestore = nil
            }
            Button("Cancelar", role: .cancel) { pendingRestore = nil }
        } message: { Text("El respaldo sustituirá tus movimientos, metas y configuración actuales.") }
    }

    private func profile<Value>(_ path: WritableKeyPath<Profile,Value>) -> Binding<Value> {
        Binding(get: { store.profile[keyPath: path] }, set: { value in
            store.change { $0.profile[keyPath: path] = value }
        })
    }

    private func exportBackup() {
        do {
            backup = try ExportDocument(data: store.makeBackup())
            exporting = true
        } catch {
            store.message = "No se pudo preparar el respaldo."
        }
    }
}

struct BudgetRulesView: View {
    @EnvironmentObject private var store: MoniStore
    @State private var edit: RuleSheet?

    var body: some View {
        List {
            Section {
                ForEach(store.ledger.rules) { rule in
                    Button {
                        edit = RuleSheet(rule: rule)
                    } label: {
                        HStack(alignment: .top) {
                            IconTile(icon: rule.category.icon, color: Moni.category(rule.category))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.title).fontWeight(.semibold)
                                Text(rule.mode.rawValue + " · " + rule.currency.rawValue)
                                    .font(.caption).foregroundStyle(Moni.muted)
                            }
                            Spacer(minLength: 8)
                            if rule.mode == .fixed { AmountText(value: rule.value, currency: rule.currency) }
                            else if rule.mode != .unused { Text(MoneyInput.string(rule.value) + (rule.mode == .percentage ? " %" : "")).monospacedDigit() }
                        }.foregroundStyle(Moni.ink)
                    }.frame(minHeight: 44)
                }
                .onMove { indices, offset in store.change { $0.rules.move(fromOffsets: indices, toOffset: offset) } }
                .onDelete { indices in store.change { $0.rules.remove(atOffsets: indices) } }
            } header: { Text("Orden de prioridad") } footer: {
                Text("MONI cubre primero los montos fijos en el orden que definiste. Los porcentajes se calculan sobre el remanente. Tocá Editar para cambiar el orden.")
            }
            Button {
                edit = RuleSheet(rule: nil)
            } label: {
                Label("Agregar destino", systemImage: "plus.circle")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Moni.paper)
        .navigationTitle("Gastos y prioridades")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
        .sheet(item: $edit) { sheet in
            NavigationStack {
                RuleEditor(rule: sheet.rule, defaultCurrency: store.profile.currency) { value in
                    store.change { ledger in
                        if let index = ledger.rules.firstIndex(where: { $0.id == value.id }) { ledger.rules[index] = value }
                        else { ledger.rules.append(value) }
                    }
                }
            }
        }
    }
}

private struct RuleSheet: Identifiable {
    var id = UUID()
    let rule: BudgetRule?
}

struct RuleEditor: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.dismiss) private var dismiss
    let rule: BudgetRule?
    let fixedOnly: Bool
    let onSave: (BudgetRule) -> Bool
    @State private var title: String
    @State private var currency: Currency
    @State private var mode: RuleMode
    @State private var value: String
    @State private var category: BudgetCategory
    @State private var day: Int
    @State private var related: Destination?
    @State private var monthly: Bool
    @State private var prorate: Bool
    @State private var emoji: String

    init(rule: BudgetRule?, defaultCurrency: Currency, fixedOnly: Bool = false, onSave: @escaping (BudgetRule) -> Bool) {
        self.rule = rule
        self.fixedOnly = fixedOnly
        self.onSave = onSave
        _title = State(initialValue: rule?.title ?? "")
        _currency = State(initialValue: rule?.currency ?? defaultCurrency)
        _mode = State(initialValue: rule?.mode ?? .fixed)
        _value = State(initialValue: rule.map { MoneyInput.string($0.value) } ?? "")
        _category = State(initialValue: rule?.category ?? .housing)
        _day = State(initialValue: rule?.dueDay ?? 0)
        _related = State(initialValue: rule?.destination)
        _monthly = State(initialValue: rule?.monthly == true)
        _prorate = State(initialValue: rule?.prorate == true)
        _emoji = State(initialValue: rule?.emoji ?? "")
    }

    private var targets: [NamedDestination] {
        store.namedDestinations(currency: currency).filter { $0.destination.kind != .rule }
    }

    var body: some View {
        Form {
            Section("Destino") {
                TextField("Nombre (por ejemplo, alquiler)", text: $title)
                TextField("Emoji del sobre (opcional)",text: $emoji)
                Picker("Categoría", selection: $category) {
                    ForEach(BudgetCategory.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Moneda", selection: $currency) {
                    ForEach(Currency.allCases) { Text($0.rawValue).tag($0) }
                }.onChange(of: currency) { _, _ in related = nil }
                if !fixedOnly && !targets.isEmpty {
                    Picker("Meta o deuda vinculada", selection: $related) {
                        Text("Ninguna").tag(nil as Destination?)
                        ForEach(targets) { item in Text(item.title).tag(Optional(item.destination)) }
                    }
                    .onChange(of: related) { _, new in
                        if let match = targets.first(where: { $0.destination == new }) {
                            category = match.category
                            if cleanText(title).isEmpty { title = match.title }
                        }
                    }
                }
                if related == nil { DayPicker(selection: $day) }
            }
            Section("Monto por pago") {
                if !fixedOnly {
                    Picker("Tipo", selection: $mode) {
                        ForEach(RuleMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
                if mode == .fixed {
                    MoneyField(title: "Monto fijo", value: $value, currency: currency)
                    Toggle("Completar este monto una vez por mes", isOn: $monthly)
                    if monthly { Toggle("Prorratear entre los cobros",isOn: $prorate) }
                }
                else if mode != .unused { TextField(mode == .weight ? "Peso relativo" : "Porcentaje del sobrante", text: $value).keyboardType(.decimalPad) }
            }
            PrimaryButton("Guardar destino", icon: "checkmark") { save() }.listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .background(Moni.paper)
        .navigationTitle(rule == nil ? "Nuevo destino" : "Editar destino")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
    }

    private func save() {
        let name = cleanText(title)
        let amount = mode == .unused ? 0 : MoneyInput.parse(value) ?? 0
        guard !name.isEmpty, mode == .unused || amount > 0 else {
            store.message = "Ingresá un nombre y un valor mayor a cero."
            return
        }
        if (mode == .percentage || mode == .weight) && amount > 10_000 {
            store.message = "Ingresá un porcentaje de hasta 100 %."
            return
        }
        var next = BudgetRule(title: String(name.prefix(120)), currency: currency, category: category, mode: mode, value: amount,
                              dueDay: day > 0 && related == nil ? day : nil, destination: related)
        next.monthly = mode == .fixed && monthly
        next.prorate = mode == .fixed && monthly && prorate
        next.emoji=String(cleanText(emoji).prefix(2))
        if let rule { next.id = rule.id }
        if onSave(next) { dismiss() }
    }
}

struct DayPicker: View {
    @Binding var selection: Int
    var body: some View {
        Picker("Día de vencimiento", selection: $selection) {
            Text("Sin vencimiento").tag(0)
            ForEach(1...31, id: \.self) { Text("Día \($0)").tag($0) }
        }
    }
}

struct SurplusSettingsView: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.dismiss) private var dismiss
    let currency: Currency
    @State private var preset: SurplusPreset
    @State private var personal: String
    @State private var cap: String
    @State private var free: String
    @State private var target: String
    @State private var paused: Bool

    init(currency: Currency, options: SurplusOptions) {
        self.currency = currency
        _preset = State(initialValue: options.preset)
        _personal = State(initialValue: MoneyInput.string(options.personalShare))
        _cap = State(initialValue: MoneyInput.string(options.personalCap))
        _free = State(initialValue: MoneyInput.string(options.free))
        _target = State(initialValue: MoneyInput.string(options.emergencyTarget))
        _paused = State(initialValue: options.pauseInvestment)
    }

    var body: some View {
        Form {
            Picker("Propuesta preferida",selection: $preset) {
                ForEach(SurplusPreset.allCases) { Text($0.rawValue).tag($0) }
            }
            TextField("Porcentaje para personales",text: $personal).keyboardType(.decimalPad)
            MoneyField(title: "Tope personal (0 = sin tope)", value: $cap, currency: currency)
            MoneyField(title: "Monto que queda libre", value: $free, currency: currency)
            MoneyField(title: "Meta de Emergencias", value: $target, currency: currency)
            Toggle("Pausar aportes a Inversión",isOn: $paused)
            Text("Se aplica después de cubrir las prioridades. Los cambios se usan en tus próximos pagos.")
                .font(.footnote)
            PrimaryButton("Guardar reglas", icon: "checkmark") { save() }
        }
        .scrollContentBackground(.hidden)
        .background(Moni.paper)
        .navigationTitle("Reglas del sobrante · "+currency.rawValue)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func save() {
        guard let share = MoneyInput.parse(personal), share <= 10_000,
              let cap = MoneyInput.parse(cap), let free = MoneyInput.parse(free),
              let target = MoneyInput.parse(target) else {
            store.message = "Revisá los montos y el porcentaje."
            return
        }
        var options = SurplusOptions()
        options.preset = preset
        options.personalShare = share
        options.personalCap = cap
        options.free = free
        options.emergencyTarget = target
        options.pauseInvestment = paused
        if store.change({ $0.profile.surplus = ($0.profile.surplus ?? [:]).merging([currency.rawValue:options]) { _, new in new } }) {
            dismiss()
        }
    }
}

struct PayScheduleEditor: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.dismiss) private var dismiss
    @State var schedule: PaySchedule
    @State var frequency: PayFrequency

    var body: some View {
        Form {
            Picker("Frecuencia",selection: $frequency) {
                ForEach(PayFrequency.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Calendario quincenal",selection: $schedule.fortnight) {
                ForEach(FortnightSchedule.allCases) { Text($0.rawValue).tag($0) }
            }
            DatePicker("Referencia semanal",selection: $schedule.weeklyAnchor,displayedComponents: .date)
            DatePicker("Referencia quincenal",selection: $schedule.fortnightAnchor,displayedComponents: .date)
            Toggle("Incluir las cuotas mensuales de deudas activas",isOn: Binding(
                get: { store.profile.autoDebtQuotas == true },
                set: { value in store.change { $0.profile.autoDebtQuotas=value } }
            ))
            Stepper("Día de cobro mensual: \(schedule.monthlyDay)",value: $schedule.monthlyDay,in: 1...31)
            PrimaryButton("Guardar calendario") {
                if store.change({ $0.profile.paySchedule=schedule; $0.profile.frequency=frequency }) { dismiss() }
            }
        }.navigationTitle("Calendario de cobros")
    }
}

struct ForecastConversion: View {
    @EnvironmentObject private var store: MoniStore
    let currency: Currency
    @State private var rateInput: String
    @State private var amount = ""
    @State private var equivalent: MinorUnits?
    private var destination: Currency { currency == .crc ? .usd : .crc }

    init(currency: Currency,rate: MinorUnits) {
        self.currency=currency
        _rateInput=State(initialValue: MoneyInput.string(rate))
    }

    var body: some View {
        Form {
            MoneyField(title: "Importe",value: $amount,currency: currency)
            TextField("Colones por dólar",text: $rateInput).keyboardType(.decimalPad)
            PrimaryButton("Calcular") { calculate() }
            if let equivalent {
                LabeledContent("Equivalente") { AmountText(value: equivalent,currency: destination) }
                Button("Guardar como salario estimado") { save(equivalent) }
            }
        }.navigationTitle("Conversión de moneda")
    }

    private func calculate() {
        equivalent=nil
        guard let source=MoneyInput.parse(amount),let rate=MoneyInput.parse(rateInput),rate>0 else {
            store.message="Revisá el importe y el tipo de cambio."
            return
        }
        let factor=Decimal(rate)/100
        let value=currency == .usd ? Decimal(source)*factor : Decimal(source)/factor
        guard value<=Decimal(MoneyInput.maximum) else { store.message="El resultado excede el monto permitido."; return }
        var copy=value
        var rounded=Decimal()
        NSDecimalRound(&rounded,&copy,0,.plain)
        if store.change({ $0.profile.exchangeRate=rate }) { equivalent=NSDecimalNumber(decimal: rounded).int64Value }
    }

    private func save(_ value: MinorUnits) {
        let frequency=store.profile.frequency == .flexible ? .biweekly : store.profile.frequency
        let schedule=store.profile.paySchedule ?? PaySchedule()
        guard let window=schedule.period(reference: .now,frequency: frequency) else { return }
        let key=window.key(currency: destination,frequency: frequency)
        var draft=store.ledger.forecasts?[key] ?? ForecastDraft()
        guard draft.salary==0 else { store.message="Ya existe un salario en el borrador de esa moneda."; return }
        draft.salary=value
        if store.change({ ledger in
            if ledger.profile.paySchedule == nil { ledger.profile.paySchedule=schedule }
            var drafts=ledger.forecasts ?? [:]
            drafts[key]=draft
            ledger.forecasts=drafts
        }) { store.message="Equivalente guardado en el borrador." }
    }
}
