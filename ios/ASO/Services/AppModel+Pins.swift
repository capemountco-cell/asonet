import Foundation
import ASOKit

/// Everything needed to put a deleted app back exactly as it was (Undo).
struct DeletedApp {
    let backup: WorkspaceBackup.App
    let pinned: Bool
    let pinIndex: Int?
    let rating: Double?
    let ratingCount: Int?
    let genre: String?
    let genreId: Int?
    let version: String?
    let appDescription: String
    let releaseNotes: String?
    let storeURLString: String?
    let screenshotURLStrings: [String]
    let formattedPrice: String?
    let currentVersionDate: Date?
    let lastRefreshed: Date?
    let competitorsData: Data
}

/// Pin apps to the top of My apps, and delete them with Undo.
extension AppModel {
    func pinKey(_ app: TrackedApp) -> String { Pins.key(appId: app.appId, country: app.country) }

    func isPinned(_ app: TrackedApp) -> Bool { pinnedApps.contains(pinKey(app)) }

    func togglePin(_ app: TrackedApp) {
        pinnedApps = Pins.toggle(pinKey(app), in: pinnedApps)
        scheduleBackup()
    }

    /// Deletes the app and returns what Undo needs to bring it back.
    @discardableResult
    func deleteWithUndo(_ app: TrackedApp) -> DeletedApp {
        let key = pinKey(app)
        let snapshot = DeletedApp(
            backup: backupApp(app), pinned: pinnedApps.contains(key), pinIndex: pinnedApps.firstIndex(of: key),
            rating: app.rating, ratingCount: app.ratingCount, genre: app.genre, genreId: app.genreId,
            version: app.version, appDescription: app.appDescription, releaseNotes: app.releaseNotes,
            storeURLString: app.storeURLString, screenshotURLStrings: app.screenshotURLStrings,
            formattedPrice: app.formattedPrice, currentVersionDate: app.currentVersionDate,
            lastRefreshed: app.lastRefreshed, competitorsData: app.competitorsData)
        pinnedApps.removeAll { $0 == key }
        deleteApp(app)
        return snapshot
    }

    func restore(_ d: DeletedApp) {
        guard app(appId: d.backup.appId, country: d.backup.country) == nil else { return }
        let app = insert(d.backup)
        app.rating = d.rating
        app.ratingCount = d.ratingCount
        app.genre = d.genre
        app.genreId = d.genreId
        app.version = d.version
        app.appDescription = d.appDescription
        app.releaseNotes = d.releaseNotes
        app.storeURLString = d.storeURLString
        app.screenshotURLStrings = d.screenshotURLStrings
        app.formattedPrice = d.formattedPrice
        app.currentVersionDate = d.currentVersionDate
        app.lastRefreshed = d.lastRefreshed
        app.competitorsData = d.competitorsData
        if d.pinned {
            let key = pinKey(app)
            var pins = pinnedApps.filter { $0 != key }
            pins.insert(key, at: min(d.pinIndex ?? pins.count, pins.count))
            pinnedApps = pins
        }
        save()
        scheduleBackup()
    }
}
