import Foundation
import SwiftUI
import LocalAuthentication
import UserNotifications
import UIKit
import MoniCore

@MainActor
final class MoniStore: ObservableObject {
    @Published private(set) var ledger = Ledger()
    @Published private(set) var loadFailure: String?
    @Published var message: String?
    @Published var milestone: String?
    @Published private(set) var locked = false
    @Published private(set) var authenticating = false
    @Published private(set) var obscured = false

    private let fileManager: FileManager
    private let fileURL: URL?
    private let center = UNUserNotificationCenter.current()
    private var reminderTask: Task<Void, Never>?

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        fileURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("MONI", isDirectory: true)
            .appendingPathComponent("ledger.json")
        load()
    }

    var profile: Profile { ledger.profile }

    func reload() { load() }

    private func load() {
        do {
            guard let fileURL else { throw MoniValidationError.invalidData }
            let data: Data
            do {
                data = try Data(contentsOf: fileURL)
            } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
                ledger = Ledger()
                loadFailure = nil
                locked = false
                return
            }
            ledger = try decode(data)
            loadFailure = nil
            locked = ledger.profile.lock
            scheduleReminders()
        } catch {
            loadFailure = "MONI no pudo abrir tus datos. Desbloqueá el iPhone y volvé a intentar."
        }
    }

    @discardableResult
    func change(_ update: (inout Ledger) throws -> Void) -> Bool {
        do {
            guard loadFailure == nil else { throw MoniValidationError.invalidData }
            var next = ledger
            try update(&next)
            try write(next)
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    private func write(_ next: Ledger) throws {
        guard let fileURL else { throw MoniValidationError.invalidData }
        try next.validate()
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encode(next).write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        let remindersChanged = ReminderRequest.requests(for: ledger) != ReminderRequest.requests(for: next)
        ledger = next
        if remindersChanged { scheduleReminders() }
    }

    func add(_ movement: Movement) -> Bool {
        let before = ledger
        let saved = change { next in
            if let destination = movement.destination, movement.kind.isGoalTransfer {
                guard next.goals.contains(where: { $0.id == destination.id && $0.currency == movement.currency }) else {
                    throw MoniValidationError.unavailable
                }
            }
            if let destination = movement.destination, movement.kind == .debtPayment {
                guard next.debts.contains(where: { $0.id == destination.id && $0.currency == movement.currency }) else {
                    throw MoniValidationError.unavailable
                }
            }
            next.movements.append(movement)
        }
        guard saved else { return false }
        if movement.kind.isIncome && profile.haptics {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        if profile.celebrations {
            if let goal = ledger.goals.first(where: { ledger.goalTotal($0) >= $0.target && before.goalTotal($0) < $0.target }) {
                milestone = "¡Completaste tu meta «\(goal.title)»!"
            } else if let debt = ledger.debts.first(where: { ledger.debtBalance($0) == 0 && before.debtBalance($0) > 0 }) {
                milestone = "¡Terminaste de pagar «\(debt.title)»!"
            } else if let covered = movement.allocations.first(where: { $0.category == .housing && $0.reserved > 0 && $0.shortfall == 0 }) {
                milestone = "¡Apartaste el monto completo para «\(covered.title)»!"
            }
        }
        return true
    }

    var streak: Int {
        let calendar = Calendar.current
        guard let week = calendar.dateInterval(of: .weekOfYear, for: .now)?.start else { return 0 }
        let weeks = Set(ledger.movements.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0.date)?.start })
        var cursor = weeks.contains(week) ? week : (calendar.date(byAdding: .weekOfYear, value: -1, to: week) ?? week)
        var count = 0
        while weeks.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor), previous != cursor else { break }
            cursor = previous
        }
        return count
    }

    func edit(_ movement: Movement) -> Bool {
        change { next in
            guard let index = next.movements.firstIndex(where: { $0.id == movement.id }) else { throw MoniValidationError.unavailable }
            next.movements[index] = movement
        }
    }

    func removeMovement(_ id: UUID) -> Bool {
        change { $0.movements.removeAll { $0.id == id } }
    }

    func namedDestinations(currency: Currency) -> [NamedDestination] {
        let rules = ledger.rules.filter { $0.currency == currency && $0.destination == nil }
            .map { NamedDestination(destination: Destination(.rule,$0.id), title: $0.title, category: $0.category) }
        let goals = ledger.goals.filter { $0.currency == currency && !$0.paused }
            .map { NamedDestination(destination: Destination(.goal,$0.id), title: $0.title, category: .savings) }
        let debts = ledger.debts.filter { $0.currency == currency }
            .map { NamedDestination(destination: Destination(.debt,$0.id), title: $0.title, category: .debt) }
        return rules + goals + debts
    }

    func makeBackup() throws -> Data { try encode(ledger) }

    func prepareRestore(_ url: URL) throws -> Ledger {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 24 * 1024 * 1024 else { throw MoniValidationError.invalidData }
        return try decode(Data(contentsOf: url))
    }

    func restore(_ backup: Ledger) {
        do {
            var next = backup
            // The import takes place inside an already unlocked session.
            next.profile.lock = profile.lock
            try write(next)
            loadFailure = nil
            message = "Respaldo restaurado."
        } catch {
            message = error.localizedDescription
        }
    }

    private func encode(_ value: Ledger) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    private func decode(_ data: Data) throws -> Ledger {
        let next = try JSONDecoder().decode(Ledger.self, from: data)
        try next.validate()
        return next
    }

    func phaseChanged(_ phase: ScenePhase) {
        if phase == .background {
            obscured = true
            if profile.lock { locked = true }
        } else if phase == .inactive {
            if profile.lock { obscured = true }
        } else if phase == .active {
            obscured = false
        }
    }

    func unlock() async {
        guard !authenticating else { return }
        if await authenticate("Desbloqueá MONI con Face ID, Touch ID o tu código.") { locked = false }
    }

    func setLock(_ enabled: Bool) async {
        guard !authenticating else { return }
        let reason = enabled ? "Activá la protección de tus datos en MONI." : "Confirmá que querés desactivar el bloqueo de MONI."
        if await authenticate(reason) {
            if change({ $0.profile.lock = enabled }) { locked = false }
        }
    }

    private func authenticate(_ reason: String) async -> Bool {
        authenticating = true
        defer { authenticating = false }
        let context = LAContext()
        var reasonError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &reasonError) else {
            message = "Configurá Face ID o un código en tu iPhone para proteger MONI."
            return false
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch let error as LAError where [.userCancel, .appCancel, .systemCancel].contains(error.code) {
            return false
        } catch {
            message = "No se pudo verificar tu identidad. Volvé a intentar."
            return false
        }
    }

    func setReminders(_ enabled: Bool) async {
        if !enabled {
            change { $0.profile.reminders = false }
            return
        }
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            if granted {
                change { $0.profile.reminders = true }
                scheduleReminders()
            } else {
                change { $0.profile.reminders = false }
                message = "Podés permitir las notificaciones de MONI desde Configuración del iPhone."
            }
        } catch {
            message = "No se pudieron activar los recordatorios."
        }
    }

    private func scheduleReminders() {
        reminderTask?.cancel()
        let requests = ReminderRequest.requests(for: ledger)
        let previous = reminderTask
        let center = self.center
        reminderTask = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            let pending = await center.pendingNotificationRequests()
            guard !Task.isCancelled else { return }
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("moni-") })
            for request in requests {
                guard !Task.isCancelled else { return }
                do {
                    try await center.add(request.notification)
                } catch {
                    if !Task.isCancelled { message = "Algunos recordatorios no pudieron programarse." }
                    return
                }
            }
        }
    }
}

struct NamedDestination: Identifiable {
    let destination: Destination
    let title: String
    let category: BudgetCategory
    var id: Destination { destination }
}

private struct ReminderRequest: Equatable {
    let id: String
    let day: Date
    let title: String
    let body: String

    var notification: UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let date = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute], from: day)
        return UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false))
    }

    static func requests(for ledger: Ledger, now: Date = .now, calendar: Calendar = .current) -> [Self] {
        guard ledger.profile.reminders else { return [] }
        var requests: [Self] = []
        if let nextPay = ledger.profile.nextPayDate, let date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: nextPay), date > now {
            requests.append(Self(id: "moni-pay", day: date, title: "Registrá tu próximo pago", body: "Agregá el importe cuando lo recibás."))
        }
        let rules = ledger.rules.compactMap { rule -> (UUID, Int, String)? in
            guard let day = rule.dueDay, rule.destination?.kind != .debt else { return nil }
            return (rule.id,day,rule.title)
        }
        let debts = ledger.debts.compactMap { debt -> (UUID, Int, String)? in
            guard let day = debt.dueDay, ledger.debtBalance(debt) > 0 else { return nil }
            return (debt.id,day,debt.title)
        }
        if let start = calendar.dateInterval(of: .month, for: now)?.start {
            for (id, day, name) in rules + debts {
                for offset in 0..<6 {
                    guard let month = calendar.date(byAdding: .month, value: offset, to: start),
                          let days = calendar.range(of: .day, in: .month, for: month),
                          let target = calendar.date(byAdding: .day, value: min(day,days.count)-1, to: month),
                          let date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: target), date > now else { continue }
                    requests.append(Self(id: "moni-\(id.uuidString)-\(offset)", day: date, title: "Revisá tu próximo vencimiento", body: ledger.profile.hideAmounts ? "Abrí MONI para ver el detalle." : name))
                }
            }
        }
        return Array(requests.sorted { $0.day < $1.day }.prefix(60))
    }
}
