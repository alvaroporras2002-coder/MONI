import SwiftUI
import UIKit
import MoniCore

enum Moni {
    private static func ui(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in ui(traits.userInterfaceStyle == .dark ? dark : light) })
    }

    static let paper = color(0xEFF5F6, 0x101A2C)
    static let card = color(0xFFFFFF, 0x1B2A42)
    static let elevated = color(0xE1EBEF, 0x1B2A42)
    static let edge = color(0xD5E2E6, 0x354B6C)
    static let ink = color(0x101A2C, 0xF2F6FA)
    static let muted = color(0x425572, 0xC0D0E6)
    static let accent = color(0x07685B, 0x68E0C0)
    static let heroLight = color(0xF7FBFC, 0x263C58)
    static let debtSurface = color(0x263B4E, 0x253C55)
    static let accentInk = color(0xFFFFFF, 0x101A2C)
    static let mintWash = color(0xDEF5ED, 0x173D39)
    static let warnWash = color(0xFFEBC8, 0x46341F)
    static let warn = color(0x7C4800, 0xFFC364)
    static let navy = Color(red: 16/255.0, green: 26/255.0, blue: 44/255.0)
    static let snow = Color(red: 242/255.0, green: 246/255.0, blue: 250/255.0)
    static let mint = Color(red: 104/255.0, green: 224/255.0, blue: 192/255.0)

    static func category(_ category: BudgetCategory) -> Color {
        switch category {
        case .housing: return accent
        case .utilities: return color(0xA36112, 0xFFC364)
        case .food: return color(0x29836F, 0x55CFB0)
        case .transport: return color(0x655494, 0xC1ADFA)
        case .debt: return color(0x335EAA, 0x90B8FC)
        case .savings: return accent
        case .personal: return color(0x8E4774, 0xF5ABD9)
        case .investment: return color(0x28687E, 0x9BDDFB)
        case .other: return muted
        }
    }
}

struct BrandMark: View {
    let width: CGFloat
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Image(scheme == .dark ? "LogoDark" : "LogoLight")
            .resizable()
            .scaledToFit()
            .frame(width: width)
            .accessibilityLabel("MONI")
    }
}

struct Page<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) { content }
                .frame(maxWidth: 560)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Moni.paper.ignoresSafeArea())
        .foregroundStyle(Moni.ink)
    }
}

struct Panel<Content: View>: View {
    let tint: Color
    let highlighted: Bool
    let content: Content
    init(tint: Color = Moni.card, highlighted: Bool = false, @ViewBuilder content: () -> Content) {
        self.tint = tint
        self.highlighted = highlighted
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: 22).fill(LinearGradient(
                    colors: [highlighted ? Moni.heroLight : tint,tint], startPoint: .topLeading,endPoint: .bottomTrailing))
            }
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(Moni.edge.opacity(0.65), lineWidth: 1) }
    }
}

struct PrimaryButton: View {
    private let title: String
    private let icon: String?
    private let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ title: String, icon: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let icon { Label(title, systemImage: icon) } else { Text(LocalizedStringKey(title)) }
            }
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(enabled ? Moni.accentInk : Moni.muted)
            .background(enabled ? Moni.accent : Moni.elevated, in: RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(.plain)
    }
}

struct StatusNote: View {
    let title: String
    var icon = "info.circle"
    var warning = false
    var body: some View {
        Label(title, systemImage: icon)
            .font(.subheadline)
            .foregroundStyle(warning ? Moni.warn : Moni.accent)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(warning ? Moni.warnWash : Moni.mintWash, in: RoundedRectangle(cornerRadius: 13))
    }
}

struct IconTile: View {
    let icon: String
    var color = Moni.accent
    var body: some View {
        Image(systemName: icon)
            .font(.body.weight(.semibold))
            .foregroundStyle(color)
            .frame(width: 36, height: 36)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            .accessibilityHidden(true)
    }
}

struct AmountText: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: MinorUnits
    let currency: Currency
    var prefix = ""
    var masked: Bool { store.profile.hideAmounts }

    var body: some View {
        Text(masked ? "••••••" : prefix + currency.format(value))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(value)))
            .animation(masked || reduceMotion || store.profile.reduceMotion == true ? nil : .easeInOut(duration: 0.20), value: value)
            .accessibilityLabel(masked ? "Monto oculto" : prefix + currency.format(value) + " " + currency.name)
            .privacySensitive()
    }
}

struct CurrencyPicker: View {
    @Binding var currency: Currency
    var body: some View {
        Picker("Moneda", selection: $currency) {
            ForEach(Currency.allCases) { currency in Text(currency.rawValue).tag(currency) }
        }
        .pickerStyle(.segmented)
    }
}

struct MoneyField: View {
    let title: String
    @Binding var value: String
    let currency: Currency

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Text(currency.symbol).foregroundStyle(Moni.muted).accessibilityHidden(true)
            TextField("0", text: $value)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(minWidth: 76, idealWidth: 106, maxWidth: 155)
                .accessibilityLabel(title + " en " + currency.name)
        }
    }
}

struct EmptyState: View {
    let title: String
    let detail: String
    let icon: String

    var body: some View {
        Panel {
            IconTile(icon: icon)
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(Moni.muted)
        }
    }
}

struct AllocationBar: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let movement: Movement
    @State private var drawn = false
    private var motion: Bool { !reduceMotion && store.profile.reduceMotion != true }
    var body: some View {
        GeometryReader { geometry in
            let total = max(1, movement.amount)
            HStack(spacing: 0) {
                ForEach(movement.allocations.filter { $0.reserved > 0 }) { item in
                    Rectangle().fill(Moni.category(item.category))
                        .frame(width: geometry.size.width * CGFloat(item.reserved) / CGFloat(total))
                }
                if movement.unassigned > 0 { Rectangle().fill(Moni.edge) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 12)
        .clipShape(Capsule())
        .mask(alignment: .leading) {
            Rectangle().scaleEffect(x: !motion || drawn ? 1 : 0.001,anchor: .leading)
        }
        .onAppear { withAnimation(motion ? .easeOut(duration: 0.55) : nil) { drawn=true } }
        .animation(reduceMotion || store.profile.reduceMotion == true ? nil : .easeOut(duration: 0.25), value: movement.allocations)
        .accessibilityHidden(true)
    }
}

struct AllocationRow: View {
    let item: Allocation
    let currency: Currency
    var paid: MinorUnits = 0

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 10) { descriptor; Spacer(minLength: 4); amount }
            VStack(alignment: .leading, spacing: 5) { descriptor; amount.padding(.leading, 46) }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, pending > 0 ? 8 : 0)
        .background(pending > 0 ? Moni.warnWash : Color.clear,in: RoundedRectangle(cornerRadius: 12))
    }

    private var pending: MinorUnits { max(0,item.requested-max(item.reserved,paid)) }
    private var descriptor: some View {
        HStack(alignment: .top, spacing: 10) {
            if let emoji=item.emoji,!emoji.isEmpty {
                Text(emoji).font(.title3).frame(width: 34,height: 34).accessibilityHidden(true)
            } else { IconTile(icon: item.category.icon, color: Moni.category(item.category)) }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.subheadline.weight(.semibold))
                if pending > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle")
                        Text("Faltan")
                        AmountText(value: pending, currency: currency)
                    }
                    .foregroundStyle(Moni.warn)
                    .font(.caption.weight(.semibold))
                } else {
                    Text(paid >= item.reserved && paid > 0 ? "Pagado" : item.reserved > 0 ? "Reservado" : "Sin asignación")
                        .font(.caption)
                        .foregroundStyle(Moni.muted)
                }
            }
        }
    }

    private var amount: some View {
        AmountText(value: item.reserved, currency: currency).font(.subheadline.weight(.semibold))
    }
}

func cleanText(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

struct LedgerReveal: ViewModifier {
    let index: Int
    @EnvironmentObject private var store: MoniStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        let motion = !reduceMotion && store.profile.reduceMotion != true
        return content
            .opacity(!motion || shown ? 1 : 0.25)
            .offset(y: !motion || shown ? 0 : 9)
            .onAppear {
                withAnimation(motion ? .easeOut(duration: 0.32).delay(Double(min(index,7))*0.048) : nil) { shown=true }
            }
    }
}

struct MilestoneConfetti: View {
    @State private var expanded = false
    private let hues = [Moni.mint,Moni.accent,Color.yellow,Color.purple,Color.cyan]

    var body: some View {
        ZStack {
            ForEach(0..<18) { index in
                let angle=Double(index) * Double.pi / 9
                RoundedRectangle(cornerRadius: 2)
                    .fill(hues[index%hues.count])
                    .frame(width: 5,height: index%3==0 ? 5 : 10)
                    .rotationEffect(.degrees(expanded ? Double(index)*34 : 0))
                    .offset(x: expanded ? cos(angle)*Double(26+(index%4)*16) : 0,
                            y: expanded ? sin(angle)*Double(24+(index%4)*10) : 0)
                    .opacity(expanded ? 0 : 0.95)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { withAnimation(.easeOut(duration: 0.85)) { expanded=true } }
    }
}
