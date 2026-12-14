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
}
