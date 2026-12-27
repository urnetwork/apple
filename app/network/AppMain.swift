//
//  AppMain.swift
//  URnetwork
//
//  Where the app's program begins.
//

#if os(macOS)
import Darwin
#endif

@main
enum AppMain {
    @MainActor
    static func main() {
        #if os(macOS)
        // before a window, a log or anything of the app's
        if let code = MacNativeHost.run() {
            exit(code)
        }
        #endif
        NetworkApp.main()
    }
}
