import SwiftUI

@main
struct MusicCApp: App {
    @StateObject private var dataStore: AppDataStore
    @StateObject private var library: LibraryStore
    @StateObject private var auth: DriveAuth
    @StateObject private var player: PlayerController
    @StateObject private var downloads: DownloadManager

    init() {
        let dataStore = AppDataStore()
        let library = LibraryStore()
        let auth = DriveAuth()
        _dataStore = StateObject(wrappedValue: dataStore)
        _library = StateObject(wrappedValue: library)
        _auth = StateObject(wrappedValue: auth)
        _player = StateObject(
            wrappedValue: PlayerController(
                dataStore: dataStore,
                auth: auth,
                library: library
            )
        )
        _downloads = StateObject(
            wrappedValue: DownloadManager(auth: auth, library: library)
        )
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(dataStore)
                .environmentObject(library)
                .environmentObject(auth)
                .environmentObject(player)
                .environmentObject(downloads)
                .task {
                    await library.scanLocal()
                }
        }
    }
}
