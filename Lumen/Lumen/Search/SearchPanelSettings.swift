import Foundation
import Observation

@Observable
final class SearchPanelSettings {
    private static let enabledKey = "search.panelEnabled"
    private let defaults: UserDefaults
    private let register: () -> UInt32?
    private let unregister: (UInt32) -> Void
    private let hide: () -> Void
    private var hotkeyID: UInt32?

    var isEnabled: Bool {
        didSet {
            guard oldValue != isEnabled else { return }
            defaults.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled {
                start()
            } else {
                if let hotkeyID { unregister(hotkeyID) }
                hotkeyID = nil
                hide()
            }
        }
    }

    init(defaults: UserDefaults, register: @escaping () -> UInt32?,
         unregister: @escaping (UInt32) -> Void, hide: @escaping () -> Void) {
        self.defaults = defaults
        self.register = register
        self.unregister = unregister
        self.hide = hide
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    func start() {
        guard isEnabled, hotkeyID == nil else { return }
        hotkeyID = register()
    }
}
