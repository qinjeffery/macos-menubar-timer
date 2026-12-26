import SwiftUI

extension View {
    /// Removes the default macOS keyboard focus outline and disables automatic focus effects on interactive elements.
    @ViewBuilder
    func disableDefaultFocusRing() -> some View {
        if #available(macOS 14.0, *) {
            self.focusable(false)
                .focusEffectDisabled()
        } else {
            self.focusable(false)
        }
    }
}
