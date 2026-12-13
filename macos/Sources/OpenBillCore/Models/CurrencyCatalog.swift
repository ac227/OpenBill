import Foundation

/// 一款货币的展示信息。`code` 始终是三位 ISO 4217 代码的大写形式。
public struct CurrencyInfo: Identifiable, Sendable, Hashable {
    public let code: String
    public let symbol: String

    public var id: String { code }

    /// Localized currency name for the app's current interface language.
    public var name: String { CurrencyCatalog.name(for: code) }

    public var displayName: String { "\(code) · \(name)" }

    public init(code: String, symbol: String) {
        self.code = code
        self.symbol = symbol
    }
}

/// 内置货币表。
///
/// 常用货币带中文名和符号，排在列表前面；其余 ISO 4217 货币由系统 Locale 补全。
/// 旧数据里可能存有任意字符串代码，查询时不会崩溃，只是回退为代码本身。
public enum CurrencyCatalog {
    /// 选择器里优先展示的常用货币，顺序即展示顺序。
    public static let commonCodes: [String] = [
        "CNY", "USD", "EUR", "JPY", "GBP", "HKD", "TWD", "MOP",
        "KRW", "SGD", "AUD", "CAD", "CHF", "NZD", "THB", "MYR",
        "IDR", "PHP", "VND", "INR", "PKR", "BDT", "RUB", "AED",
        "SAR", "TRY", "ILS", "EGP", "BRL", "MXN", "ARS", "CLP",
        "COP", "ZAR", "SEK", "NOK", "DKK", "PLN", "CZK", "HUF",
        "RON", "UAH", "KZT", "NGN", "KES"
    ]

    private static let chineseNames: [String: String] = [
        "CNY": "人民币",
        "USD": "美元",
        "EUR": "欧元",
        "JPY": "日元",
        "GBP": "英镑",
        "HKD": "港币",
        "TWD": "新台币",
        "MOP": "澳门元",
        "KRW": "韩元",
        "SGD": "新加坡元",
        "AUD": "澳元",
        "CAD": "加拿大元",
        "CHF": "瑞士法郎",
        "NZD": "新西兰元",
        "THB": "泰铢",
        "MYR": "马来西亚林吉特",
        "IDR": "印尼盾",
        "PHP": "菲律宾比索",
        "VND": "越南盾",
        "INR": "印度卢比",
        "PKR": "巴基斯坦卢比",
        "BDT": "孟加拉塔卡",
        "RUB": "俄罗斯卢布",
        "AED": "阿联酋迪拉姆",
        "SAR": "沙特里亚尔",
        "TRY": "土耳其里拉",
        "ILS": "以色列新谢克尔",
        "EGP": "埃及镑",
        "BRL": "巴西雷亚尔",
        "MXN": "墨西哥比索",
        "ARS": "阿根廷比索",
        "CLP": "智利比索",
        "COP": "哥伦比亚比索",
        "ZAR": "南非兰特",
        "SEK": "瑞典克朗",
        "NOK": "挪威克朗",
        "DKK": "丹麦克朗",
        "PLN": "波兰兹罗提",
        "CZK": "捷克克朗",
        "HUF": "匈牙利福林",
        "RON": "罗马尼亚列伊",
        "UAH": "乌克兰格里夫纳",
        "KZT": "哈萨克斯坦坚戈",
        "NGN": "尼日利亚奈拉",
        "KES": "肯尼亚先令"
    ]

    private static let symbols: [String: String] = [
        "CNY": "¥", "USD": "$", "EUR": "€", "JPY": "¥", "GBP": "£",
        "HKD": "HK$", "TWD": "NT$", "MOP": "MOP$", "KRW": "₩", "SGD": "S$",
        "AUD": "A$", "CAD": "C$", "CHF": "CHF", "NZD": "NZ$", "THB": "฿",
        "MYR": "RM", "IDR": "Rp", "PHP": "₱", "VND": "₫", "INR": "₹",
        "PKR": "₨", "BDT": "৳", "RUB": "₽", "AED": "د.إ", "SAR": "﷼",
        "TRY": "₺", "ILS": "₪", "EGP": "E£", "BRL": "R$", "MXN": "MX$",
        "ARS": "AR$", "CLP": "CLP$", "COP": "COL$", "ZAR": "R", "SEK": "kr",
        "NOK": "kr", "DKK": "kr", "PLN": "zł", "CZK": "Kč", "HUF": "Ft",
        "RON": "lei", "UAH": "₴", "KZT": "₸", "NGN": "₦", "KES": "KSh"
    ]

    /// 少数货币没有小数位，或使用三位小数。
    private static let fractionDigits: [String: Int] = [
        "BIF": 0, "CLP": 0, "DJF": 0, "GNF": 0, "ISK": 0, "JPY": 0,
        "KMF": 0, "KRW": 0, "PYG": 0, "RWF": 0, "UGX": 0, "VND": 0,
        "VUV": 0, "XAF": 0, "XOF": 0, "XPF": 0,
        "BHD": 3, "IQD": 3, "JOD": 3, "KWD": 3, "LYD": 3, "OMR": 3, "TND": 3
    ]

    /// 完整货币列表：常用货币在前，其余按代码排序。
    public static let all: [CurrencyInfo] = {
        var result: [CurrencyInfo] = []
        var seen = Set<String>()

        func append(_ code: String) {
            let normalized = normalize(code)
            guard !normalized.isEmpty, !seen.contains(normalized) else { return }
            seen.insert(normalized)
            result.append(makeInfo(for: normalized))
        }

        commonCodes.forEach(append)
        Locale.commonISOCurrencyCodes
            .map(normalize)
            .sorted()
            .forEach(append)
        return result
    }()

    private static let index: [String: CurrencyInfo] = {
        var map: [String: CurrencyInfo] = [:]
        for item in all {
            map[item.code] = item
        }
        return map
    }()

    /// 常用货币子集，顺序与 `commonCodes` 一致。
    public static var common: [CurrencyInfo] {
        commonCodes.map(info(for:))
    }

    /// 去掉空白并转成大写。空代码返回空字符串。
    public static func normalize(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 是否属于内置货币表。
    public static func contains(_ code: String) -> Bool {
        index[normalize(code)] != nil
    }

    /// 任意代码都能查到信息；未知代码的名称就是代码本身。
    public static func info(for code: String) -> CurrencyInfo {
        let normalized = normalize(code)
        if let known = index[normalized] { return known }
        return makeInfo(for: normalized)
    }

    private static func makeInfo(for code: String) -> CurrencyInfo {
        CurrencyInfo(code: code, symbol: symbol(for: code))
    }

    public static func name(for code: String) -> String {
        name(for: code, locale: AppLocalization.locale)
    }

    public static func name(for code: String, locale: Locale) -> String {
        let normalized = normalize(code)
        if !locale.identifier.hasPrefix("zh"),
           let english = Locale(identifier: "en_US").localizedString(forCurrencyCode: normalized),
           !english.isEmpty, english != normalized {
            return english
        }
        if let chinese = chineseNames[normalized] { return chinese }
        return localizedName(for: normalized) ?? normalized
    }

    public static func displayName(for code: String) -> String {
        "\(normalize(code)) · \(name(for: code))"
    }

    public static func displayName(for code: String, locale: Locale) -> String {
        "\(normalize(code)) · \(name(for: code, locale: locale))"
    }

    public static func symbol(for code: String) -> String {
        let normalized = normalize(code)
        if let symbol = symbols[normalized] { return symbol }

        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = normalized
        if let symbol = formatter.currencySymbol, !symbol.isEmpty {
            return symbol
        }
        return normalized
    }

    /// 金额展示的小数位数，默认两位。
    public static func fractionDigits(for code: String) -> Int {
        fractionDigits[normalize(code)] ?? 2
    }

    private static func localizedName(for code: String) -> String? {
        guard !code.isEmpty else { return nil }
        let name = Locale(identifier: "zh_CN").localizedString(forCurrencyCode: code)
        guard let name, !name.isEmpty, name != code else { return nil }
        return name
    }
}
