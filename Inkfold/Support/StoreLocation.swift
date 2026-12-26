import Foundation

/// Where the app keeps its lists. Nil means the usual place on this device, and
/// screen tests of the themes page use a fresh folder instead.
enum StoreLocation {
    static var folder: URL? {
        #if DEBUG
        return ThemesFixture.folder
        #else
        return nil
        #endif
    }
}
