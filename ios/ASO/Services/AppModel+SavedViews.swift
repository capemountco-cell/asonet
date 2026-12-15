import Foundation
import ASOKit

/// Saved Compare screens: save under a label, rename, duplicate, delete, open.
extension AppModel {
    func saveView(_ view: SavedCompareView) {
        savedViews = SavedCompareView.upsert(view, into: savedViews)
        scheduleBackup()
    }

    func renameView(id: String, to label: String) {
        guard let i = savedViews.firstIndex(where: { $0.id == id }) else { return }
        savedViews[i].label = SavedCompareView.cleanLabel(label, fallback: savedViews[i].label)
        scheduleBackup()
    }

    func duplicateView(id: String) {
        guard let v = savedViews.first(where: { $0.id == id }) else { return }
        var copy = v
        copy.id = UUID().uuidString.lowercased()
        copy.label = SavedCompareView.cleanLabel("\(v.label) copy", fallback: v.label)
        copy.savedAt = Date()
        saveView(copy)
    }

    func deleteView(id: String) {
        savedViews.removeAll { $0.id == id }
        scheduleBackup()
    }

    /// Shows the Compare tab with this view loaded.
    func openSavedView(_ view: SavedCompareView) {
        pendingCompareView = view
        compareMetric = view.metric
        paths[.compare] = []
        sidebarApp = nil
        section = .compare
    }
}
