import Foundation
import SwiftUI
import Combine
#if os(iOS)
import UIKit
#endif

final class AppSettings: ObservableObject {
    @AppStorage("displayName") var displayName: String = AppSettings.defaultName() {
        didSet { objectWillChange.send() }
    }

    @AppStorage("micMuted") var micMuted: Bool = false {
        didSet { objectWillChange.send() }
    }

    @AppStorage("silentMode") var silentMode: Bool = false {
        didSet { objectWillChange.send() }
    }

    @AppStorage("channelOrderJSON") private var channelOrderJSON: String = "[]"

    var channelOrder: [String] {
        get {
            guard let data = channelOrderJSON.data(using: .utf8),
                  let arr = try? JSONDecoder().decode([String].self, from: data) else { return [] }
            return arr
        }
        set {
            if let data = try? JSONEncoder().encode(newValue),
               let str = String(data: data, encoding: .utf8) {
                channelOrderJSON = str
            }
        }
    }

    private static func defaultName() -> String {
        #if os(iOS)
        return UIDevice.current.name
        #else
        return Host.current().localizedName ?? "Crew"
        #endif
    }
}
