import Foundation
import Testing
@testable import OpenBillCore

@Suite struct CurrencyCatalogTests {
    @Test func commonCurrenciesAreIncluded() {
        let codes = Set(CurrencyCatalog.all.map(\.code))
        for code in ["CNY", "USD", "EUR", "JPY", "GBP", "HKD", "TWD", "KRW", "SGD", "AUD", "CAD", "CHF"] {
            #expect(codes.contains(code), "缺少常用货币 \(code)")
        }
        #expect(CurrencyCatalog.all.count > 100)
        #expect(CurrencyCatalog.common.count == CurrencyCatalog.commonCodes.count)
        #expect(CurrencyCatalog.common.first?.code == "CNY")
    }

    @Test func codesAreUniqueAndNormalized() {
        let codes = CurrencyCatalog.all.map(\.code)
        #expect(Set(codes).count == codes.count)
        #expect(codes.allSatisfy { $0 == $0.uppercased() && $0.count == 3 && !$0.contains(" ") })
    }

    @Test func lookupNormalizesCode() {
        let info = CurrencyCatalog.info(for: " usd ")
        #expect(info.code == "USD")
        #expect(info.name == "美元")
        #expect(info.displayName == "USD · 美元")
        #expect(CurrencyCatalog.contains("eur"))
        #expect(!CurrencyCatalog.contains("ZZZ"))
    }

    @Test func unknownCodeFallsBackToItself() {
        let info = CurrencyCatalog.info(for: "xyz")
        #expect(info.code == "XYZ")
        #expect(info.name == "XYZ")
        #expect(!info.symbol.isEmpty)
        #expect(CurrencyCatalog.fractionDigits(for: "XYZ") == 2)
    }

    @Test func fractionDigitsFollowCurrency() {
        #expect(CurrencyCatalog.fractionDigits(for: "CNY") == 2)
        #expect(CurrencyCatalog.fractionDigits(for: "USD") == 2)
        #expect(CurrencyCatalog.fractionDigits(for: "JPY") == 0)
        #expect(CurrencyCatalog.fractionDigits(for: "KRW") == 0)
        #expect(CurrencyCatalog.fractionDigits(for: "VND") == 0)
        #expect(CurrencyCatalog.fractionDigits(for: "KWD") == 3)
    }

    @Test func namesFollowTheRequestedLocale() {
        let english = Locale(identifier: "en_US")
        #expect(CurrencyCatalog.name(for: "USD", locale: english) == "US Dollar")
        #expect(CurrencyCatalog.name(for: "CNY", locale: english) == "Chinese Yuan")
        #expect(CurrencyCatalog.name(for: "USD", locale: Locale(identifier: "zh-CN")) == "美元")
        #expect(CurrencyCatalog.displayName(for: "usd", locale: english) == "USD · US Dollar")
    }

    @Test func localizedNamesExistForCommonCurrencies() {
        for code in CurrencyCatalog.commonCodes {
            let info = CurrencyCatalog.info(for: code)
            #expect(!info.name.isEmpty)
            #expect(info.name != code, "常用货币 \(code) 缺少中文名")
            #expect(!info.symbol.isEmpty)
        }
    }
}
