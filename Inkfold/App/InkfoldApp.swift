import SwiftUI

@main
struct InkfoldApp: App {
    init() {
        AdsController.recordLaunch()
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
        }
        WindowGroup(id: LibraryView.documentWindowID, for: UUID.self) { $recordID in
            LibraryView(openingRecordID: recordID)
        }
    }
}
