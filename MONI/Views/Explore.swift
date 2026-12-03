import Foundation
import SwiftUI
import MoniCore

struct ExploreView: View {
    @EnvironmentObject private var store: MoniStore

    var body: some View {
        Page {
            Panel(tint: Moni.mintWash) {
                Text("Tu próximo paso").font(.title2.bold())
                if let latest = store.ledger.movements.filter({ $0.kind == .income }).max(by: { $0.date < $1.date }),
                   let shortfall = latest.allocations.first(where: { $0.shortfall > 0 }) {
                    Text("Revisá el faltante de \(shortfall.title) antes de tu próximo cobro.")
                    NavigationLink("Ver ese reparto") { MovementDetailView(id: latest.id) }
                } else if store.ledger.movements.isEmpty {
                    Text("Registrá tu primer pago para ver consejos a partir de tus propios datos.")
                } else {
                    Text("Revisá en qué cambió tu presupuesto con respecto al período anterior.")
                }
                NavigationLink("Ver resumen del período") { ReportsView(initialCurrency: store.profile.currency) }
            }
            Text("Simuladores").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            NavigationLink {
                FlowSimulator(initialCurrency: store.profile.currency)
            } label: {
                linkCard("Proyectar tu flujo", "Probá un presupuesto de 3, 6 o 12 meses.", "calendar")
            }.buttonStyle(.plain)
            NavigationLink {
                InvestmentSimulator(initialCurrency: store.profile.currency)
            } label: {
                linkCard("Simular aportes", "Compará tus aportes y un escenario hipotético.", "chart.line.uptrend.xyaxis")
            }.buttonStyle(.plain)

            Text("Antes de invertir").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140),spacing: 12)],alignment: .leading,spacing: 12) {
                NavigationLink {
                    InvestmentTopics(initialCurrency: store.profile.currency)
                } label: {
                    learningCard("Opciones para investigar", "Plazo y tolerancia al riesgo", "line.3.horizontal.decrease.circle", Moni.mintWash)
                }.buttonStyle(.plain)
                ForEach(Array(InvestmentGuide.allCases.enumerated()),id: \.element.id) { index,item in
                    NavigationLink { GuideView(guide: item) } label: {
                        learningCard(item.rawValue,item.subtitle,item.icon,index%2==0 ? Moni.elevated : Moni.mintWash)
                    }.buttonStyle(.plain)
                    .modifier(LedgerReveal(index: index))
                }
            }
            NavigationLink { HelpView() } label: { Label("Ayuda de MONI", systemImage: "questionmark.circle") }
        }
        .navigationTitle("Explorar")
    }

    private func learningCard(_ title: String,_ subtitle: String,_ icon: String,_ tint: Color) -> some View {
        VStack(alignment: .leading,spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 37,weight: .light))
                .foregroundStyle(Moni.accent)
                .frame(maxWidth: .infinity,minHeight: 80)
                .background(tint)
                .accessibilityHidden(true)
            Text(title).font(.subheadline.bold()).padding(.horizontal,10)
            Text(subtitle).font(.caption).foregroundStyle(Moni.muted).padding(.horizontal,10)
        }
        .frame(maxWidth: .infinity,alignment: .leading)
        .padding(.bottom,10)
        .background(Moni.card,in: RoundedRectangle(cornerRadius: 15))
        .clipShape(RoundedRectangle(cornerRadius: 15))
    }

    private func linkCard(_ title: String, _ subtitle: String, _ icon: String) -> some View {
        Panel {
            HStack(alignment: .top, spacing: 12) {
                IconTile(icon: icon)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.subheadline).foregroundStyle(Moni.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Moni.muted)
            }
        }
    }
}

private enum InvestmentGuide: String, CaseIterable, Identifiable {
    case cr = "Invertir en Costa Rica", outside = "Invertir en el exterior", fundamentals = "Riesgo, plazo y costos"
    var id: String { rawValue }
    var subtitle: String {
        switch self {
        case .cr: return "Entendé qué revisar en un producto local."
        case .outside: return "Comisiones, moneda y protección al inversionista."
        case .fundamentals: return "Preguntas para comparar antes de decidir."
        }
    }
    var icon: String {
        switch self {
        case .cr: return "building.columns"
        case .outside: return "globe.americas"
        case .fundamentals: return "scale.3d"
        }
    }
    var sections: [(String,String)] {
        switch self {
        case .cr: return [
            ("1. Definí el plazo y tu objetivo","Escribí para qué querés usar ese dinero y en qué fecha podrías necesitarlo."),
            ("2. Revisá la entidad y el producto","Consultá el Registro Nacional de Valores e Intermediarios de SUGEVAL y revisá cuáles productos supervisa."),
            ("3. Pedí los documentos","Compará la moneda, los cargos, el monto mínimo, los requisitos y las condiciones de retiro antes de comprometerte.")
        ]
        case .outside: return [
            ("1. Confirmá si admite personas residentes en Costa Rica","Consultá sus requisitos, jurisdicción y cómo supervisan al proveedor en su país."),
            ("2. Revisá moneda y costos totales","Incluí conversiones, transferencias, comisiones de compra y costos de retiro."),
            ("3. Entendé cómo recuperás el dinero","Consultá el proceso de retiro y verificá tus obligaciones tributarias con fuentes oficiales o asesoría local.")
        ]
        case .fundamentals: return [
            ("Plazo y liquidez","¿Cuándo podés retirar tu dinero y cuánto te cuesta hacerlo?"),
            ("Riesgo","¿Cuánto puede variar el valor? ¿Podés sostener ese cambio hasta tu fecha objetivo?"),
            ("Diversificación y comisiones","Revisá dónde se concentra el riesgo y cuánto pagás por administrar, comprar o retirar.")
        ]
        }
    }
}

private struct GuideView: View {
    let guide: InvestmentGuide
    var body: some View {
        Page {
            ForEach(guide.sections.indices, id: \.self) { index in
                Panel {
                    Text(guide.sections[index].0).font(.headline)
                    Text(guide.sections[index].1).foregroundStyle(Moni.muted)
                }
            }
            if let url = URL(string: guide == .cr ? "https://serviciosexternos.sugeval.fi.cr/RNVIWeb/" : "https://www.investor.gov/introduction-investing/investing-basics/investment-products") {
                Link(destination: url) {
                    Label(guide == .cr ? "Consultar SUGEVAL" : "Consultar Investor.gov", systemImage: "arrow.up.right")
                }.buttonStyle(.bordered)
            }
            Text("Contenido educativo. Usá tus propios supuestos al simular.").font(.footnote).foregroundStyle(Moni.muted)
        }
        .navigationTitle(guide.rawValue)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct InvestmentTopics: View {
    @State private var currency: Currency
    @State private var budget = ""
    @State private var horizon = 0
    @State private var tolerance = 0

    init(initialCurrency: Currency) { _currency = State(initialValue: initialCurrency) }

    var body: some View {
        Page {
            Panel {
                CurrencyPicker(currency: $currency)
                MoneyField(title: "Monto disponible", value: $budget, currency: currency)
                Picker("¿Cuándo podrías necesitarlo?", selection: $horizon) {
                    Text("Menos de un año").tag(0)
                    Text("De uno a tres años").tag(1)
                    Text("Más de tres años").tag(2)
                }
                Picker("Tolerancia a cambios de valor", selection: $tolerance) {
                    Text("Baja").tag(0)
                    Text("Media").tag(1)
                    Text("Alta").tag(2)
                }
            }
            if let available = MoneyInput.parse(budget), available > 0 {
                Panel {
                    Text("Qué revisar con tu monto").font(.headline)
                    AmountText(value: available, currency: currency).font(.title2.bold())
                    Text("Compará el mínimo de entrada y las comisiones con el monto que ingresaste.")
                        .foregroundStyle(Moni.muted)
                }
            }
            Panel {
                Text(horizon == 0 ? "Disponibilidad y vencimiento" : horizon == 1 ? "Plazos y condiciones de salida" : "Costos a largo plazo").font(.headline)
                Text(horizon == 0 ? "Investigá cuentas de ahorro y depósitos con un plazo que coincida con tu fecha. Verificá las condiciones de retiro." :
                     horizon == 1 ? "Investigá depósitos a plazo y fondos de renta fija. Compará el plazo, el valor que puede variar y las condiciones de salida." :
                     "Investigá cómo cambian los costos y el riesgo de distintas clases de activos a lo largo del tiempo.")
            }
            Panel {
                Text(tolerance == 0 ? "Estabilidad y liquidez" : tolerance == 1 ? "Diversificación" : "Volatilidad y concentración").font(.headline)
                Text(tolerance == 0 ? "Buscá en los documentos qué sucede con el capital y cuándo se puede retirar." :
                     tolerance == 1 ? "Preguntá cómo se reparte la cartera entre activos y qué costos tiene ajustar ese reparto." :
                     "Revisá cuánto puede variar el valor y qué parte se concentra en un sector, mercado o moneda.")
            }
            Text("Estas son categorías y preguntas para investigar. Confirmá mínimos, comisiones y condiciones en el producto que estés revisando.").font(.footnote).foregroundStyle(Moni.muted)
        }
        .navigationTitle("Opciones para investigar")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct InvestmentSimulator: View {
    @EnvironmentObject private var store: MoniStore
    @State private var currency: Currency
    @State private var input = "0"
    @State private var initial = "0"
    @State private var scenario = "custom"
    @State private var rate = ""
    @State private var months = 24

    init(initialCurrency: Currency) { _currency = State(initialValue: initialCurrency) }

    var body: some View {
        Page {
            Panel {
                CurrencyPicker(currency: $currency)
                MoneyField(title: "Capital inicial",value: $initial,currency: currency)
                Picker("Escenario",selection: $scenario) {
                    Text("Mi tasa").tag("custom")
                    Text("Ejemplo conservador").tag("conservative")
                    Text("Ejemplo equilibrado").tag("balanced")
                    Text("Ejemplo de crecimiento").tag("growth")
                }
                MoneyField(title: "Aporte mensual", value: $input, currency: currency)
                Stepper("Plazo: \(months) meses", value: $months, in: 1...360)
                if scenario=="custom" { TextField("Rendimiento anual supuesto %", text: $rate)
                    .keyboardType(.decimalPad).textFieldStyle(.roundedBorder) }
            }
            if let amount = MoneyInput.parse(input), let capital=MoneyInput.parse(initial), amount>0 || capital>0 {
                Panel(tint: Moni.elevated) {
                    Text("Solo tus aportes").font(.headline)
                    AmountText(value: capital + amount * Int64(months), currency: currency).font(.title2.bold())
                }
                let examples: [String:MinorUnits]=["conservative":500,"balanced":800,"growth":1100]
                if let rate = examples[scenario] ?? MoneyInput.parse(rate), rate <= 10_000 {
                    let monthlyRate = Double(rate) / 120_000
                    let factor = monthlyRate == 0 ? Double(months) : (pow(1 + monthlyRate, Double(months)) - 1) / monthlyRate
                    let result = Double(capital) * pow(1+monthlyRate,Double(months)) + Double(amount) * factor
                    if result.isFinite && result < Double(Int64.max) {
                        Panel {
                            Text("Con el rendimiento supuesto").font(.headline)
                            AmountText(value: Int64(result.rounded()), currency: currency).font(.title2.bold())
                        }
                    } else {
                        StatusNote(title: "Ese escenario supera el rango del simulador.", warning: true)
                    }
                } else if !cleanText(rate).isEmpty {
                    StatusNote(title: "Usá un supuesto anual de 0 a 100 %.", warning: true)
                }
            }
            Text("Supone un aporte al final de cada mes. El rendimiento es hipotético y el cálculo no incluye comisiones, impuestos ni cambios de moneda.")
                .font(.footnote).foregroundStyle(Moni.muted)
        }
        .navigationTitle("Simular aportes")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FlowSimulator: View {
    @State private var currency: Currency
    @State private var opening = ""
    @State private var income = ""
    @State private var costs = ""
    @State private var commitments = ""
    @State private var months = 3

    init(initialCurrency: Currency) { _currency = State(initialValue: initialCurrency) }

    var body: some View {
        Page {
            Panel {
                CurrencyPicker(currency: $currency)
                MoneyField(title: "Saldo de partida", value: $opening, currency: currency)
                MoneyField(title: "Ingresos mensuales", value: $income, currency: currency)
                MoneyField(title: "Gastos y cuotas mensuales", value: $costs, currency: currency)
                MoneyField(title: "Ahorro e inversión mensual", value: $commitments, currency: currency)
                Picker("Horizonte", selection: $months) {
                    ForEach([3,6,12], id: \.self) { Text("\($0) meses").tag($0) }
                }.pickerStyle(.segmented)
            }
            if let start = amount(opening), let pay = MoneyInput.parse(income), let spend = amount(costs), let savings = amount(commitments) {
                let change = pay - spend - savings
                Panel(tint: Moni.elevated) {
                    Text("Saldo estimado al cierre").font(.headline)
                    ForEach(1...months, id: \.self) { month in
                        let total = start + Int64(month) * change
                        LabeledContent {
                            AmountText(value: total, currency: currency)
                                .foregroundStyle(total < 0 ? Moni.warn : Moni.ink)
                        } label: { Text(total < 0 ? "Mes \(month) · Faltante" : "Mes \(month)") }
                    }
                }
            }
            Text("Usa el mismo importe mensual durante todo el período. Modificá los supuestos para probar otro presupuesto.")
                .font(.footnote).foregroundStyle(Moni.muted)
        }
        .navigationTitle("Proyectar tu flujo")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func amount(_ input: String) -> MinorUnits? {
        MoneyInput.parse(cleanText(input).isEmpty ? "0" : input)
    }
}

struct HelpView: View {
    @State private var search = ""
    private let articles = [
        ("¿Qué significa reservado?","El monto quedó apartado en tu reparto. Registrá el gasto o abono cuando salga de tu cuenta."),
        ("¿Cómo cambio mis prioridades?","Entrá a Configuración, abrí Gastos y prioridades y tocá Editar para mover los destinos."),
        ("¿Cómo registro en dólares?","Elegí USD en el formulario. MONI mantiene los montos separados por moneda."),
        ("¿Cómo respaldo mis datos?","Desde Configuración podés guardar un respaldo JSON y restaurarlo en otro iPhone."),
        ("¿Qué hago si un porcentaje no se guarda?","Los porcentajes automáticos de una misma moneda pueden sumar hasta 100 %. Se aplican después de los montos fijos."),
        ("¿Dónde se guardan mis movimientos?","Se guardan en este iPhone. MONI usa los datos que registrás manualmente.")
    ]

    var body: some View {
        Page {
            let filtered = articles.filter { search.isEmpty || ($0.0 + $0.1).localizedStandardContains(search) }
            if filtered.isEmpty {
                EmptyState(title: "Sin resultados", detail: "Probá otra palabra o limpiá la búsqueda.", icon: "magnifyingglass")
            }
            ForEach(filtered, id: \.0) { item in
                Panel {
                    Text(item.0).font(.headline)
                    Text(item.1).foregroundStyle(Moni.muted)
                }
            }
        }
        .navigationTitle("Ayuda")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "¿Qué querés resolver?")
    }
}
