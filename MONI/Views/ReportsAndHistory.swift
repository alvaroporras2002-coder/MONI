import SwiftUI
import Charts
import UniformTypeIdentifiers
import MoniCore

struct HistoryView: View {
    @EnvironmentObject private var store: MoniStore
    @State private var query = ""
    @State private var currency: Currency?
    @State private var type: RecordKind?
    @State private var onlyThisMonth = false
    @State private var adding: RecordKind?
    private var selected: Currency { currency ?? store.profile.currency }

    private var groups: [(Date, [Movement])] {
        let calendar = Calendar.current
        let month = calendar.dateInterval(of: .month, for: .now)
        let text = cleanText(query)
        let filtered = store.ledger.movements.filter { row in
            row.currency == selected && (type == nil || row.kind == type)
                && (!onlyThisMonth || month.map { $0.contains(row.date) } == true)
                && (text.isEmpty || [row.title,row.note,row.kind.rawValue,row.category.rawValue].contains { $0.localizedStandardContains(text) })
        }
        return Dictionary(grouping: filtered, by: { calendar.startOfDay(for: $0.date) })
            .sorted { $0.key > $1.key }.map { ($0.key,$0.value.sorted { $0.date > $1.date }) }
    }

    var body: some View {
        List {
            Section {
                CurrencyPicker(currency: Binding(get: { selected }, set: { currency = $0 }))
                Picker("Tipo", selection: $type) {
                    Text("Todos").tag(nil as RecordKind?)
                    ForEach(RecordKind.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }
                Toggle("Solo este mes", isOn: $onlyThisMonth)
            }
            if groups.isEmpty {
                ContentUnavailableView("Sin movimientos", systemImage: "list.bullet.rectangle", description: Text("Probá otro filtro o registrá un movimiento."))
                    .listRowBackground(Color.clear)
            }
            ForEach(groups, id: \.0) { group in
                Section(group.0.formatted(date: .abbreviated, time: .omitted)) {
                    ForEach(group.1) { item in
                        NavigationLink { MovementDetailView(id: item.id) } label: {
                            MovementRow(movement: item)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Moni.paper)
        .navigationTitle("Movimientos")
        .searchable(text: $query, prompt: "Buscar por concepto o categoría")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach([RecordKind.income,.extra,.expense]) { kind in
                        Button(kind.rawValue, systemImage: kind.icon) { adding = kind }
                    }
                    NavigationLink { ReportsView(initialCurrency: selected) } label: {
                        Label("Reportes", systemImage: "chart.bar")
                    }
                } label: { Label("Nuevo movimiento", systemImage: "plus.circle") }
            }
        }
        .sheet(item: $adding) { kind in
            NavigationStack { EntryEditor(kind: kind, currency: selected) }
        }
    }
}

private struct MovementRow: View {
    let movement: Movement

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            IconTile(icon: movement.kind.icon, color: Moni.category(movement.category))
            VStack(alignment: .leading, spacing: 3) {
                Text(movement.title).font(.subheadline.weight(.semibold))
                Text(movement.kind.rawValue).font(.caption).foregroundStyle(Moni.muted)
            }
            Spacer(minLength: 6)
            AmountText(value: movement.amount, currency: movement.currency,
                       prefix: movement.kind.isIncome ? "+" : movement.kind == .expense || movement.kind == .debtPayment ? "−" : "")
                .font(.subheadline.weight(.semibold))
        }
        .padding(.vertical, 4)
    }
}

struct MovementDetailView: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var deleting = false
    let id: UUID

    var body: some View {
        Group {
            if let movement = store.ledger.movements.first(where: { $0.id == id }) { detail(movement) }
            else { ContentUnavailableView("Movimiento no disponible", systemImage: "tray") }
        }.navigationBarTitleDisplayMode(.inline)
    }

    private func detail(_ movement: Movement) -> some View {
        Page {
            Panel(tint: Moni.elevated) {
                Text(movement.kind.rawValue).foregroundStyle(Moni.muted)
                AmountText(value: movement.amount, currency: movement.currency).font(.largeTitle.bold())
                Label(movement.date.formatted(date: .long, time: .omitted), systemImage: "calendar")
                if !movement.note.isEmpty { Text(movement.note).foregroundStyle(Moni.muted) }
            }
            if movement.kind.isIncome {
                Panel {
                    Text("Reparto guardado").font(.headline)
                    AllocationBar(movement: movement)
                    ForEach(movement.allocations) { item in
                        AllocationRow(item: item, currency: movement.currency)
                    }
                    LabeledContent {
                        AmountText(value: movement.unassigned, currency: movement.currency)
                    } label: { Text("Disponible para repartir") }
                }
                if !movement.allocations.isEmpty {
                    NavigationLink("Ajustar reparto") { RepartitionEditor(paymentID: movement.id) }
                }
            }
            if let adjustments = movement.adjustments, !adjustments.isEmpty {
                Panel {
                    DisclosureGroup("Historial de ajustes") {
                        ForEach(adjustments.indices.reversed(), id: \.self) { index in
                            let item = adjustments[index]
                            Text(item.reason).font(.headline)
                            Text(item.date.formatted(date: .abbreviated,time: .shortened)).font(.caption)
                        }
                    }
                }
            }
            PrimaryButton("Editar movimiento", icon: "pencil") { editing = true }
            Button("Eliminar movimiento", role: .destructive) { deleting = true }
                .buttonStyle(.bordered)
        }
        .navigationTitle(movement.title)
        .sheet(isPresented: $editing) {
            NavigationStack {
                EntryEditor(kind: movement.kind, currency: movement.currency, destination: movement.destination, existing: movement)
            }
        }
        .confirmationDialog("¿Eliminar este movimiento?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Eliminar movimiento", role: .destructive) { if store.removeMovement(id) { dismiss() } }
        } message: {
            Text("Se recalcularán los saldos, metas y reportes relacionados.")
        }
    }
}

enum ReportWindow: String, CaseIterable, Identifiable {
    case week = "Semana", half = "Quincena", month = "Mes"
    var id: String { rawValue }

    func interval(around date: Date, using calendar: Calendar = .current) -> DateInterval {
        let start = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .month, value: 1, to: start) ?? date.addingTimeInterval(30*86_400)
        switch self {
        case .month: return DateInterval(start: start, end: end)
        case .week:
            return calendar.dateInterval(of: .weekOfYear, for: date) ?? DateInterval(start: start, end: end)
        case .half:
            let middle = calendar.date(byAdding: .day, value: 15, to: start) ?? start
            return date < middle ? DateInterval(start: start, end: middle) : DateInterval(start: middle, end: end)
        }
    }
}

struct ReportsView: View {
    @EnvironmentObject private var store: MoniStore
    @State private var currency: Currency
    @State private var date = Date.now
    @State private var window: ReportWindow = .month
    @State private var document: ExportDocument?
    @State private var exportType: UTType = .pdf
    @State private var exporting = false

    init(initialCurrency: Currency) { _currency = State(initialValue: initialCurrency) }

    private var interval: DateInterval { window.interval(around: date) }
    private var entries: [Movement] { store.ledger.entries(in: interval, currency: currency) }
    private var previous: PeriodSummary {
        let prior = window.interval(around: interval.start.addingTimeInterval(-1))
        return PeriodSummary(store.ledger.entries(in: prior, currency: currency))
    }
    private var periodLabel: String {
        let end = interval.end.addingTimeInterval(-1)
        return interval.start.formatted(.dateTime.day().month()) + " – " + end.formatted(.dateTime.day().month().year())
    }

    var body: some View {
        let totals = PeriodSummary(entries)
        Page {
            Panel {
                CurrencyPicker(currency: $currency)
                Picker("Período", selection: $window) {
                    ForEach(ReportWindow.allCases) { unit in Text(unit.rawValue).tag(unit) }
                }.pickerStyle(.segmented)
                DatePicker("Fecha del período", selection: $date, in: ...Date.now, displayedComponents: .date)
                Text(periodLabel).font(.subheadline).foregroundStyle(Moni.muted)
            }
            Panel(tint: Moni.elevated) {
                Text("Resumen de movimientos").font(.headline)
                line("Ingresos", totals.income)
                line("Gastos y abonos", totals.outflow)
                line("Aportes netos a metas", totals.savings)
                Divider()
                line("Ingresos menos gastos y abonos", totals.net)
                Text("Los aportes a metas son dinero apartado y se muestran por separado.").font(.caption).foregroundStyle(Moni.muted)
            }
            Panel {
                DisclosureGroup("Cierre del período") {
                    line("Entró", totals.income)
                    line("Salió", totals.outflow)
                    line("Total apartado", entries.flatMap(\.allocations).reduce(0) { $0 + $1.reserved })
                    if let latest = entries.filter({ $0.kind == .income }).max(by: { $0.date < $1.date }) {
                        ForEach(latest.allocations) { item in
                            let pending = item.requested-max(item.reserved,store.ledger.paid(for: latest,allocation: item))
                            if pending > 0 { line(item.title+" · Pendiente", pending) }
                        }
                    }
                }
            }
            Panel {
                Text("Comparación con el período anterior").font(.headline)
                line("Ingresos anteriores", previous.income)
                line("Variación en ingresos", totals.income - previous.income)
                line("Variación en gastos y abonos", totals.outflow - previous.outflow)
            }
            if !totals.byCategory.isEmpty {
                Panel {
                    Text("Gastos y abonos por categoría").font(.headline)
                    let categories = totals.byCategory.sorted { $0.value > $1.value }
                    if !store.profile.hideAmounts {
                        Chart(categories, id: \.key) { entry in
                            BarMark(x: .value("Monto", Double(entry.value) / 100),
                                    y: .value("Categoría", entry.key.rawValue))
                                .foregroundStyle(Moni.category(entry.key))
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis(.hidden)
                        .frame(height: max(70, CGFloat(categories.count) * 24))
                        .accessibilityHidden(true)
                    }
                    ForEach(categories, id: \.key) { entry in line(entry.key.rawValue, entry.value) }
                }
            }
            Panel {
                Text("Exportar resumen").font(.headline)
                Button("Exportar PDF", systemImage: "doc.richtext") { save(.pdf) }
                Button("Exportar movimientos CSV", systemImage: "tablecells") { save(.commaSeparatedText) }
            }
        }
        .navigationTitle("Reportes")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: document, contentType: exportType, defaultFilename: "MONI-\(currency.rawValue)") { result in
            if case .failure(let error) = result { store.message = error.localizedDescription }
        }
    }

    private func line(_ title: String, _ amount: MinorUnits) -> some View {
        LabeledContent {
            AmountText(value: amount, currency: currency).fontWeight(.semibold)
        } label: { Text(title) }
        .font(.subheadline)
    }

    private func save(_ type: UTType) {
        exportType = type
        document = ExportDocument(data: type == .pdf ? ReportExport.pdf(entries, currency: currency, period: periodLabel) : ReportExport.csv(entries))
        exporting = true
    }
}
