import Foundation

/// App Store categories with Apple's genre ids, used for per-category top charts.
public struct AppCategory: Hashable, Identifiable, Codable, Sendable {
    public var id: Int
    public var name: String
    public init(id: Int, name: String) { self.id = id; self.name = name }

    /// Every category Apple publishes a top chart for, alphabetically.
    public static let all: [AppCategory] = [
        .init(id: 6018, name: "Books"), .init(id: 6000, name: "Business"),
        .init(id: 6026, name: "Developer Tools"), .init(id: 6017, name: "Education"),
        .init(id: 6016, name: "Entertainment"), .init(id: 6015, name: "Finance"),
        .init(id: 6023, name: "Food & Drink"), .init(id: 6014, name: "Games"),
        .init(id: 6027, name: "Graphics & Design"), .init(id: 6013, name: "Health & Fitness"),
        .init(id: 6012, name: "Lifestyle"), .init(id: 6021, name: "Magazines & Newspapers"),
        .init(id: 6020, name: "Medical"), .init(id: 6011, name: "Music"),
        .init(id: 6010, name: "Navigation"), .init(id: 6009, name: "News"),
        .init(id: 6008, name: "Photo & Video"), .init(id: 6007, name: "Productivity"),
        .init(id: 6006, name: "Reference"), .init(id: 6024, name: "Shopping"),
        .init(id: 6005, name: "Social Networking"), .init(id: 6004, name: "Sports"),
        .init(id: 6003, name: "Travel"), .init(id: 6002, name: "Utilities"),
        .init(id: 6001, name: "Weather"),
    ]

    /// Games sub-categories, alphabetically. Each has its own top charts.
    public static let gameSubcategories: [AppCategory] = [
        .init(id: 7001, name: "Action"), .init(id: 7002, name: "Adventure"), .init(id: 7004, name: "Board"),
        .init(id: 7005, name: "Card"), .init(id: 7006, name: "Casino"), .init(id: 7003, name: "Casual"),
        .init(id: 7007, name: "Dice"), .init(id: 7008, name: "Educational"), .init(id: 7009, name: "Family"),
        .init(id: 7011, name: "Music"), .init(id: 7012, name: "Puzzle"), .init(id: 7013, name: "Racing"),
        .init(id: 7014, name: "Role Playing"), .init(id: 7015, name: "Simulation"), .init(id: 7016, name: "Sports"),
        .init(id: 7017, name: "Strategy"), .init(id: 7018, name: "Trivia"), .init(id: 7019, name: "Word"),
    ]

    public static let gamesId = 6014

    /// Whether this is one of the Games sub-categories.
    public var isGameSubcategory: Bool { (7000..<8000).contains(id) }

    /// A category or Games sub-category by genre id.
    public static func find(_ id: Int) -> AppCategory? {
        all.first { $0.id == id } ?? gameSubcategories.first { $0.id == id }
    }
}
