import SwiftUI

@main
struct InkfoldApp: App {
    init() {
        Ads.appDidLaunch()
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
