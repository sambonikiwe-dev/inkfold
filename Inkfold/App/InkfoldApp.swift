import SwiftUI

@main
struct InkfoldApp: App {
    init() {
        AdsController.recordLaunch()
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-PictureDark") ? .dark : nil)
        }
        WindowGroup(id: LibraryView.documentWindowID, for: UUID.self) { $recordID in
            LibraryView(openingRecordID: recordID)
        }
    }
}
