import Foundation

/// App Store countries supported by the app, with Apple storefront ids
/// (needed for the autocomplete endpoint).
public struct Storefront: Hashable, Identifiable, Codable, Sendable {
    public var code: String
    public var name: String
    public var storefrontId: Int
    public var id: String { code }

    public var flag: String {
        code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map { String($0) }.joined()
    }

    public static let all: [Storefront] = [
        .init(code: "us", name: "United States", storefrontId: 143441),
        .init(code: "gb", name: "United Kingdom", storefrontId: 143444),
        .init(code: "ca", name: "Canada", storefrontId: 143455),
        .init(code: "au", name: "Australia", storefrontId: 143460),
        .init(code: "de", name: "Germany", storefrontId: 143443),
        .init(code: "fr", name: "France", storefrontId: 143442),
        .init(code: "es", name: "Spain", storefrontId: 143454),
        .init(code: "it", name: "Italy", storefrontId: 143450),
        .init(code: "nl", name: "Netherlands", storefrontId: 143452),
        .init(code: "se", name: "Sweden", storefrontId: 143456),
        .init(code: "ch", name: "Switzerland", storefrontId: 143459),
        .init(code: "ie", name: "Ireland", storefrontId: 143449),
        .init(code: "pl", name: "Poland", storefrontId: 143478),
        .init(code: "tr", name: "Türkiye", storefrontId: 143480),
        .init(code: "br", name: "Brazil", storefrontId: 143503),
        .init(code: "mx", name: "Mexico", storefrontId: 143468),
        .init(code: "jp", name: "Japan", storefrontId: 143462),
        .init(code: "kr", name: "South Korea", storefrontId: 143466),
        .init(code: "cn", name: "China", storefrontId: 143465),
        .init(code: "in", name: "India", storefrontId: 143467),
        .init(code: "id", name: "Indonesia", storefrontId: 143476),
        .init(code: "ph", name: "Philippines", storefrontId: 143474),
        .init(code: "sg", name: "Singapore", storefrontId: 143464),
        .init(code: "nz", name: "New Zealand", storefrontId: 143461),
        .init(code: "za", name: "South Africa", storefrontId: 143472),
        .init(code: "ng", name: "Nigeria", storefrontId: 143561),
        .init(code: "ae", name: "United Arab Emirates", storefrontId: 143481),
        .init(code: "sa", name: "Saudi Arabia", storefrontId: 143479),
    ]

    public static let us = all[0]

    public static func forCode(_ code: String) -> Storefront {
        all.first { $0.code == code.lowercased() } ?? .us
    }
}
