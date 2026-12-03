import SwiftUI
import UniformTypeIdentifiers
import UIKit
import MoniCore

struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .pdf, .json] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum ReportExport {
    static func csv(_ movements: [Movement]) -> Data {
        let columns = ["Fecha","Tipo","Concepto","Categoría","Moneda","Importe","Interés","Notas"]
        let dates = DateFormatter()
        dates.locale = Locale(identifier: "en_US_POSIX")
        dates.calendar = Calendar(identifier: .gregorian)
        dates.timeZone = .current
        dates.dateFormat = "yyyy-MM-dd"
        let rows = movements.map { row in
            [dates.string(from: row.date),
             row.kind.rawValue, row.title, row.category.rawValue, row.currency.rawValue,
             MoneyInput.string(row.amount), MoneyInput.string(row.interest), row.note]
        }
        let text = ([columns] + rows).map { $0.map(escape).joined(separator: ",") }.joined(separator: "\r\n")
        return Data(("\u{FEFF}" + text).utf8)
    }

    private static func escape(_ input: String) -> String {
        let content: String
        if let first = input.trimmingCharacters(in: .whitespacesAndNewlines).first, "=+-@".contains(first) {
            content = "'" + input
        } else { content = input }
        return "\"" + content.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func pdf(_ movements: [Movement], currency: Currency, period: String) -> Data {
        let summary = PeriodSummary(movements)
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        return renderer.pdfData { context in
            var y: CGFloat = 0
            func draw(_ text: String, _ size: CGFloat, bold: Bool = false, distance: CGFloat = 25) {
                let attr: [NSAttributedString.Key: Any] = [
                    .font: bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size),
                    .foregroundColor: UIColor(red: 0.063, green: 0.102, blue: 0.173, alpha: 1)
                ]
                (text as NSString).draw(in: CGRect(x: 48, y: y, width: 516, height: distance), withAttributes: attr)
                y += distance
            }
            func header() {
                context.beginPage()
                y = 45
                draw("MONI", 27, bold: true, distance: 39)
                draw("Resumen · \(period) · \(currency.rawValue)", 17, bold: true, distance: 32)
            }
            header()
            draw("Ingresos   \(currency.format(summary.income))", 15)
            draw("Gastos y abonos   \(currency.format(summary.outflow))", 15)
            draw("Aportes netos a metas   \(currency.format(summary.savings))", 15, distance: 38)
            draw("Movimientos", 17, bold: true, distance: 29)
            for item in movements {
                if y > 701 { header() }
                let date = item.date.formatted(.dateTime.day().month().locale(Locale(identifier:"es_CR")))
                draw("\(date) · \(item.title) · \(currency.format(item.amount))", 12, distance: 22)
            }
        }
    }
}
