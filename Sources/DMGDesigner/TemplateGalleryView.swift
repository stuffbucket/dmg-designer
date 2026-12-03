import AppKit
import SwiftUI

struct TemplateGalleryView: View {
    let onSelect: (DesignTemplate) -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 285, maximum: 360), spacing: 22)
    ]

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                        ForEach(TemplateCatalog.templates) { template in
                            TemplateCard(template: template) {
                                onSelect(template)
                            }
                        }
                    }
                    footer
                }
                .padding(.horizontal, 34)
                .padding(.vertical, 30)
                .frame(maxWidth: 1220, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minWidth: 920, minHeight: 680)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 66, height: 66)
                .shadow(color: .black.opacity(0.22), radius: 14, y: 7)

            VStack(alignment: .leading, spacing: 7) {
                Text("DMG Studio")
                    .font(.system(size: 29, weight: .bold, design: .rounded))
                Text("Choose a starting point, then make it yours.")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                if let template = TemplateCatalog.templates.last {
                    onSelect(template)
                }
            } label: {
                Label("Blank Design", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield")
            Text("Everything stays on your Mac. Designs are saved as portable project files.")
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.top, 4)
    }
}

private struct TemplateCard: View {
    let template: DesignTemplate
    let action: () -> Void
    @State private var isHovering = false

    private static let previewHeight: CGFloat = 190
    private static let previewPadding: CGFloat = 16

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                MiniFinderPreview(template: template)
                    .allowsHitTesting(false)
                    .frame(height: Self.previewHeight)
                    .padding(Self.previewPadding)
                    .background(Color.black.opacity(0.035))

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(template.name)
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                        Spacer()
                    }
                    Text(template.summary)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                .padding(16)
            }
            .background(.background)
            .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .stroke(isHovering ? Color(hex: template.accentHex).opacity(0.7) : .black.opacity(0.09), lineWidth: isHovering ? 1.5 : 1)
            }
            .shadow(color: .black.opacity(isHovering ? 0.13 : 0.07), radius: isHovering ? 18 : 10, y: isHovering ? 9 : 5)
            .scaleEffect(isHovering ? 1.012 : 1)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            // Outside the button so its links take the click; it sits in the band under the preview.
            if let credit = template.photoCredit {
                Text(credit.attributedText)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, Self.previewPadding)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .frame(height: Self.previewPadding)
                    .padding(.top, Self.previewHeight + Self.previewPadding)
                    .scaleEffect(isHovering ? 1.012 : 1)
                    .help(credit.text)
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.16)) { isHovering = hovering }
        }
    }
}

struct MiniFinderPreview: View {
    let template: DesignTemplate

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / 660, proxy.size.height / 434)
            FinderWindowPreview(
                style: template.style,
                accentHex: template.accentHex,
                volumeName: template.volumeName,
                canvasWidth: 660,
                canvasHeight: 400,
                items: template.items,
                layerTree: template.layerTree,
                iconSize: 112,
                textSize: 15,
                showInstruction: true,
                finderBackgroundFills: template.finderBackgroundFills,
                selectedItemIDs: []
            )
            .scaleEffect(scale)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}
