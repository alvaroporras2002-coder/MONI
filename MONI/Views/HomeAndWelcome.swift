import SwiftUI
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
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { step = value }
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
                Panel(tint: Moni.elevated) {
                    Text("Pago registrado").font(.subheadline).foregroundStyle(Moni.muted)
                    AmountText(value: latest.amount, currency: selected)
                        .font(.largeTitle.weight(.semibold))
                        .minimumScaleFactor(0.68)
                    Text(latest.date.formatted(date: .abbreviated, time: .omitted) + " · " + selected.rawValue)
                        .font(.caption).foregroundStyle(Moni.muted)
                }
                AllocationBar(movement: latest)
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
            ForEach(movement.allocations) { item in
                NavigationLink {
                    AllocationDetailView(item: item, movement: movement)
                } label: {
                    HStack(spacing: 8) {
                        AllocationRow(item: item, currency: selected,
                                      paid: store.ledger.amountPaid(toward: item.destination, currency: selected, since: movement.date))
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Moni.muted)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider()
            }
            HStack {
                Text("Disponible para repartir").foregroundStyle(Moni.muted)
                Spacer(minLength: 5)
                AmountText(value: movement.unassigned, currency: selected).fontWeight(.semibold)
            }.font(.subheadline).padding(.top, 10)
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

    private var paid: MinorUnits { store.ledger.amountPaid(toward: item.destination, currency: movement.currency, since: movement.date) }
    private var suggested: MinorUnits { max(0, item.reserved - paid) }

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
                NavigationLink("Ver deuda y registrar abono") { DebtDetailView(id: item.destination.id) }.buttonStyle(.borderedProminent)
            } else {
                PrimaryButton("Registrar pago", icon: "checkmark") { record = true }
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $record) {
            NavigationStack {
                EntryEditor(kind: .expense, currency: movement.currency, destination: item.destination,
                            defaultTitle: item.title, defaultAmount: suggested, defaultCategory: item.category)
            }
        }
    }
}
