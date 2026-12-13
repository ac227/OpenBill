import Foundation

/// A deliberately small XLSX reader: bills are usually flat tables, so this
/// extracts the shared strings and the first few worksheets into tab-separated
/// text that the model can read. Formulas are returned as their cached values.
public enum XLSXReader {
    public enum XLSXError: LocalizedError {
        case unzipFailed(String)
        case noWorksheets

        public var errorDescription: String? {
            switch self {
            case .unzipFailed(let detail):
                return AppLocalization.format("无法读取 Excel 文件：%@", detail)
            case .noWorksheets:
                return AppLocalization.string("Excel 文件里没有可读取的工作表。")
            }
        }
    }

    public static func read(url: URL, maxRows: Int = 5000) throws -> String {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("openbill-xlsx-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: directory) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-o", "-q", url.path, "-d", directory.path]
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let detail = String(data: data, encoding: .utf8) ?? AppLocalization.string("解压失败")
            throw XLSXError.unzipFailed(detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let sharedStringsURL = directory.appendingPathComponent("xl/sharedStrings.xml")
        let sharedStrings = (try? parseSharedStrings(at: sharedStringsURL)) ?? []

        let sheetsDirectory = directory.appendingPathComponent("xl/worksheets", isDirectory: true)
        let sheetURLs = (try? fileManager.contentsOfDirectory(
            at: sheetsDirectory,
            includingPropertiesForKeys: nil
        ))?.filter { $0.pathExtension.lowercased() == "xml" } ?? []

        guard !sheetURLs.isEmpty else { throw XLSXError.noWorksheets }

        let sorted = sheetURLs.sorted { lhs, rhs in
            naturalCompare(lhs.lastPathComponent, rhs.lastPathComponent)
        }

        var output: [String] = []
        for (index, sheet) in sorted.enumerated() {
            if sorted.count > 1 {
                output.append("## 工作表 \(index + 1)")
            }
            let rows = try parseWorksheet(at: sheet, sharedStrings: sharedStrings, maxRows: maxRows)
            if rows.isEmpty { continue }
            output.append(rows.joined(separator: "\n"))
        }

        guard !output.isEmpty else { throw XLSXError.noWorksheets }
        return output.joined(separator: "\n\n")
    }

    // MARK: - Shared strings

    private static func parseSharedStrings(at url: URL) throws -> [String] {
        guard let parser = XMLParser(contentsOf: url) else { return [] }
        let delegate = SharedStringsDelegate()
        parser.delegate = delegate
        parser.parse()
        return delegate.strings
    }

    // MARK: - Worksheet

    private static func parseWorksheet(
        at url: URL,
        sharedStrings: [String],
        maxRows: Int
    ) throws -> [String] {
        guard let parser = XMLParser(contentsOf: url) else { return [] }
        let delegate = WorksheetDelegate(sharedStrings: sharedStrings, maxRows: maxRows)
        parser.delegate = delegate
        parser.parse()
        return delegate.lines
    }

    // MARK: - Helpers

    private static func columnIndex(_ reference: String) -> Int? {
        var value = 0
        var found = false
        for scalar in reference.uppercased().unicodeScalars {
            guard scalar.value >= 65, scalar.value <= 90 else { break }
            value = value * 26 + Int(scalar.value - 64)
            found = true
        }
        return found ? value - 1 : nil
    }

    private static func naturalCompare(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.numeric, .caseInsensitive]) == .orderedAscending
    }
}

private final class SharedStringsDelegate: NSObject, XMLParserDelegate {
    var strings: [String] = []
    private var current = ""
    private var inItem = false
    private var inText = false

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if elementName == "si" {
            current = ""
            inItem = true
        } else if elementName == "t", inItem {
            inText = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inItem, inText { current += string }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "t" {
            inText = false
        } else if elementName == "si", inItem {
            strings.append(current)
            current = ""
            inItem = false
        }
    }
}

private final class WorksheetDelegate: NSObject, XMLParserDelegate {
    let sharedStrings: [String]
    let maxRows: Int
    var lines: [String] = []

    private var cells: [Int: String] = [:]
    private var currentColumn = 0
    private var currentType = ""
    private var currentValue = ""
    private var inValue = false
    private var inInlineText = false
    private var rowCount = 0
    private var stopped = false
    private var dateColumns: Set<Int> = []

    init(sharedStrings: [String], maxRows: Int) {
        self.sharedStrings = sharedStrings
        self.maxRows = maxRows
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard !stopped else { return }
        switch elementName {
        case "row":
            cells = [:]
        case "c":
            currentType = attributeDict["t"] ?? ""
            currentValue = ""
            if let reference = attributeDict["r"],
               let index = columnIndex(from: reference) {
                currentColumn = index
            } else {
                currentColumn = (cells.keys.max() ?? -1) + 1
            }
        case "v":
            inValue = true
        case "t":
            inInlineText = true
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inValue || inInlineText {
            currentValue += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard !stopped else { return }
        switch elementName {
        case "v":
            inValue = false
        case "t":
            inInlineText = false
        case "c":
            var value = currentValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if currentType == "s", let index = Int(value), sharedStrings.indices.contains(index) {
                value = sharedStrings[index]
            } else if currentType == "b" {
                value = value == "1" ? "TRUE" : "FALSE"
            }
            if !value.isEmpty {
                cells[currentColumn] = value.replacingOccurrences(of: "\t", with: " ")
            }
            currentValue = ""
        case "row":
            rowCount += 1
            if rowCount > maxRows {
                stopped = true
                parser.abortParsing()
                return
            }
            guard let last = cells.keys.max(), last >= 0 else { return }
            var row = (0...last).map { cells[$0] ?? "" }
            guard row.contains(where: { !$0.isEmpty }) else { return }

            let headerColumns = row.indices.filter { Self.isDateHeader(row[$0]) }
            if headerColumns.isEmpty {
                for index in dateColumns where index < row.count {
                    if let converted = Self.excelDate(row[index]) {
                        row[index] = converted
                    }
                }
            } else {
                dateColumns.formUnion(headerColumns)
            }
            lines.append(row.joined(separator: "\t"))
        default:
            break
        }
    }

    private static func isDateHeader(_ value: String) -> Bool {
        let lower = value.lowercased()
        return lower.contains("日期") || lower.contains("date")
            || lower.contains("时间") || lower.contains("time")
    }

    /// Converts an Excel serial date (e.g. 45123) when it appears in a column
    /// whose header clearly identifies it as a date/time column.
    private static func excelDate(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let serial = Double(text), serial > 1, serial < 200_000 else { return nil }
        let date = Date(timeIntervalSince1970: (serial - 25_569) * 86_400)
        if abs(serial.rounded() - serial) < 0.000_01 {
            return dateOnly.string(from: date)
        }
        return dateAndTime.string(from: date)
    }

    private static let dateOnly: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let dateAndTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private func columnIndex(from reference: String) -> Int? {
        var value = 0
        var found = false
        for scalar in reference.uppercased().unicodeScalars {
            guard scalar.value >= 65, scalar.value <= 90 else { break }
            value = value * 26 + Int(scalar.value - 64)
            found = true
        }
        return found ? value - 1 : nil
    }
}
