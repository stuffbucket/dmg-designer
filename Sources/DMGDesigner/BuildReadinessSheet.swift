import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct BuildReadinessSheet: View {
    private enum SignatureState: Equatable {
        case notChecked
        case signed
        case unsigned
    }

    @Bindable var document: DesignDocument
    let onAppAttached: (UUID, NSImage?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedAppURL: URL?
    @State private var signatureState: SignatureState = .notChecked
    @State private var confirmUnsigned = false

    private var canUseApp: Bool {
        guard let selectedAppURL,
              DesignDocument.hasReadableApplicationIcon(at: selectedAppURL) else { return false }
        return signatureState == .signed || (signatureState == .unsigned && confirmUnsigned)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                Image(systemName: "app.badge.checkmark")
                    .font(.system(size: 30))
                    .foregroundStyle(Color(hex: document.accentHex))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Add an application")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                    Text("Choose the app bundle for \(document.outputFilename), mounted as “\(document.volumeName)”.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 0) {
                readinessRow("Design rendered", detail: "\(Int(document.canvasWidth)) × \(Int(document.canvasHeight)) px · Retina 2×", complete: true)
                Divider()
                readinessRow(
                    document.outputFilename,
                    detail: "\(document.diskImageFormat.displayName) · \(document.diskFilesystem.displayName)",
                    complete: true
                )
                Divider()
                readinessRow("Finder layout", detail: "\(document.items.count) items positioned", complete: true)
                Divider()
                applicationStatusRow
                Divider()
                applicationIconStatusRow
            }
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))

            if signatureState == .unsigned {
                VStack(alignment: .leading, spacing: 10) {
                    Label("This application is not signed", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text("macOS Gatekeeper may prevent other people from opening it. Building or signing the DMG does not sign the application inside it.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Toggle(isOn: $confirmUnsigned) {
                        Text("I understand and want to include this unsigned application")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .toggleStyle(.checkbox)
                }
                .padding(14)
                .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.orange.opacity(0.25))
                }
            }

            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button(selectedAppURL == nil ? "Choose App…" : "Choose Another…", action: chooseApp)
                Button("Use App") {
                    attachSelectedApp()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canUseApp)
            }
        }
        .padding(26)
        .frame(width: 540)
        .onAppear(perform: restoreSelection)
    }

    @ViewBuilder
    private var applicationStatusRow: some View {
        switch signatureState {
        case .notChecked:
            readinessRow("Application source", detail: "Choose a .app bundle", complete: false)
        case .signed:
            readinessRow(
                "Application source",
                detail: "\(selectedAppURL?.lastPathComponent ?? "Application") · Signature verified",
                complete: true
            )
        case .unsigned:
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Application source")
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(selectedAppURL?.lastPathComponent ?? "Application") · Unsigned — confirmation required")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(13)
        }
    }

    private var applicationIconStatusRow: some View {
        let applicationItem = document.items.first(where: { $0.kind == .application })
        if applicationItem?.customIconPath != nil {
            return readinessRow(
                "Application icon",
                detail: "Custom Finder item icons cannot be exported; use an app bundle with a readable icon",
                complete: false
            )
        }
        if let selectedAppURL, DesignDocument.hasReadableApplicationIcon(at: selectedAppURL) {
            return readinessRow(
                "Application icon",
                detail: "Readable from \(selectedAppURL.lastPathComponent)",
                complete: true
            )
        }
        let detail = selectedAppURL == nil
            ? "Select an app bundle with a readable icon"
            : "No readable bundle icon found; choose another app"
        return readinessRow("Application icon", detail: detail, complete: false)
    }

    private func readinessRow(_ title: String, detail: String, complete: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: complete ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(complete ? .green : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(13)
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        selectedAppURL = url
        signatureState = ApplicationSignatureVerifier.isSigned(at: url) ? .signed : .unsigned
        confirmUnsigned = false
    }

    private func attachSelectedApp() {
        guard let url = selectedAppURL else { return }
        let attached = attachApplication(
            url,
            isSigned: signatureState == .signed,
            allowUnsigned: signatureState == .unsigned && confirmUnsigned,
            to: document
        )
        onAppAttached(attached.itemID, attached.icon)
    }

    private func restoreSelection() {
        guard let path = document.sourceAppPath else { return }
        let url = URL(fileURLWithPath: path)
        selectedAppURL = url
        let isSigned = document.sourceAppIsSigned ?? ApplicationSignatureVerifier.isSigned(at: url)
        signatureState = isSigned ? .signed : .unsigned
        confirmUnsigned = document.allowUnsignedApp
    }
}
