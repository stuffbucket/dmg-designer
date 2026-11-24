import SwiftUI

@main
struct DMGDesignerApp: App {
    var body: some Scene {
        WindowGroup("DMG Studio") {
            RootView()
        }
        .defaultSize(width: 1240, height: 820)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}

private struct RootView: View {
    @State private var document: DesignDocument?
    @State private var showingTemplates = true

    var body: some View {
        Group {
            if showingTemplates {
                TemplateGalleryView { template in
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if let document {
                            document.applyTemplate(template)
                        } else {
                            document = DesignDocument(template: template)
                        }
                        showingTemplates = false
                    }
                }
            } else if let document {
                DesignerView(document: document) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showingTemplates = true
                    }
                }
            }
        }
    }
}
