import SwiftUI
import AppKit

public final class AppLogoImage {
    public static let shared = AppLogoImage()
    public let image: NSImage?

    private init() {
        #if SWIFT_PACKAGE
        if let url = Bundle.module.url(forResource: "app-logo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            self.image = img
            return
        }
        #endif

        // 1. Try bundle resources
        if let url = Bundle.main.url(forResource: "app-logo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            self.image = img
            return
        }
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            self.image = img
            return
        }
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url) {
            self.image = img
            return
        }
        if let img = Bundle.main.image(forResource: "AppIcon") {
            self.image = img
            return
        }

        // 2. Try file system candidate paths (useful for development / swift run)
        let candidates = [
            "Resources/app-logo.png",
            "Resources/AppIcon.png",
            "Sources/Timelist/Resources/app-logo.png",
            "docs/app-logo.png"
        ]
        for path in candidates {
            if FileManager.default.fileExists(atPath: path),
               let img = NSImage(contentsOfFile: path) {
                self.image = img
                return
            }
        }

        // 3. Fallback to NSApp applicationIconImage if set
        if let appIcon = NSApp?.applicationIconImage, appIcon.isValid {
            self.image = appIcon
            return
        }

        self.image = nil
    }
}

public struct AppLogoView: View {
    public var size: CGFloat

    public init(size: CGFloat = 18) {
        self.size = size
    }

    public var body: some View {
        if let nsImage = AppLogoImage.shared.image {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            // Elegant geometric fallback matching the dark capsule scrubber logo
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(Color(red: 0.12, green: 0.14, blue: 0.18))
                    .frame(width: size, height: size)

                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .frame(width: size * 0.72, height: size * 0.32)

                Capsule()
                    .fill(Color(red: 1.0, green: 0.35, blue: 0.2))
                    .frame(width: max(2, size * 0.08), height: size * 0.24)
            }
            .frame(width: size, height: size)
        }
    }
}
