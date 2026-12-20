import AppKit
import ImageIO
import SwiftUI
import SpacePaperCore

struct WallpaperTarget {
    let slot: String
    let screen: NSScreen
    let desktop: Int
    var title: String { "\(screen.localizedName)  ·  デスクトップ \(desktop)" }
}

enum WallpaperChoice {
    case step(Bool)
    case image(String)
}

@MainActor
final class WallpaperPicker: NSObject, NSWindowDelegate {
    private let controller: Controller
    private let target: WallpaperTarget
    private let panel: NSPanel
    private let model = PickerModel()

    init(controller: Controller, target: WallpaperTarget) {
        self.controller = controller
        self.target = target
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 660, height: 490),
                        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.title = "壁紙を選ぶ"
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 435, height: 295)
        let content = Gallery(title: target.title, model: model) { [weak self] choice in
            guard let self else { return }
            do { try self.controller.choose(choice, for: self.target) }
            catch { self.model.message = error.localizedDescription }
        } close: { [weak self] in self?.close() }
        panel.contentView = NSHostingView(rootView: content)
    }

    func show() {
        controller.pickerDidChange = { [weak self] in self?.refresh() }
        refresh()
        let frame = target.screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.midY - panel.frame.height / 2))
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func refresh() {
        do {
            model.selection = try controller.selection(for: target)
            model.message = nil
        } catch {
            model.selection = nil
            model.message = error.localizedDescription
        }
    }

    func close() { panel.close() }
    func windowWillClose(_ notification: Notification) {
        controller.pickerDidChange = nil
        panel.contentView = nil
        model.selection = nil
    }
}

private final class PickerModel: ObservableObject {
    @Published var selection: WallpaperSelection?
    @Published var message: String?
}

private struct Gallery: View {
    let title: String
    @ObservedObject var model: PickerModel
    let choose: (WallpaperChoice) -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "display").font(.title2).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).lineLimit(1).truncationMode(.middle)
                    if let selection = model.selection {
                        let name = selection.images.first { $0.id == selection.current }?.name
                        Text(name ?? "未設定").lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(.secondary).font(.callout)
                    }
                }
                Spacer()
                Button { choose(.step(false)) } label: { Label("前へ", systemImage: "chevron.left") }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(model.selection?.adjacent(forward: false) == nil)
                Button { choose(.step(true)) } label: {
                    HStack(spacing: 4) { Text("次へ"); Image(systemName: "chevron.right") }
                }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(model.selection?.adjacent(forward: true) == nil)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            Divider()
            if let selection = model.selection {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), spacing: 12)], spacing: 12) {
                            ForEach(selection.images, id: \.id) { image in
                                let selected = selection.current == image.id
                                let occupied = !selected && selection.owners[image.id] != nil
                                Button { choose(.image(image.id)) } label: {
                                    Thumbnail(asset: image, selected: selected, occupied: occupied)
                                }
                                .buttonStyle(.plain)
                                .disabled(occupied && selection.current == nil)
                                .accessibilityLabel(image.name)
                                .accessibilityValue(selected ? "選択中" : occupied ? "使用中の壁紙と入れ替え" : "未使用")
                                .id(image.id)
                            }
                        }
                        .padding(18)
                    }
                    .onChange(of: selection.current, initial: true) { _, id in
                        if let id { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "photo.stack").font(.largeTitle)
                    Text(model.message ?? "画像を読み込み中…").multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary).padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                if let selection = model.selection {
                    Text("\(selection.images.count)枚").monospacedDigit()
                    if let message = model.message {
                        Text(message).foregroundStyle(.red)
                    } else {
                        Label("使用中の画像を選ぶと壁紙を入れ替えます", systemImage: "arrow.left.arrow.right")
                    }
                }
                Spacer()
                Button("完了", action: close).keyboardShortcut(.cancelAction)
            }
            .font(.callout).foregroundStyle(.secondary)
            .padding(.horizontal, 18).padding(.vertical, 10)
        }
        .frame(minWidth: 405, minHeight: 250)
    }
}

private struct Thumbnail: View {
    let asset: WallpaperAsset
    let selected: Bool
    let occupied: Bool
    @State private var preview: CGImage?
    @State private var failed = false

    var body: some View {
        Color.secondary.opacity(0.1)
            .aspectRatio(16.0 / 10, contentMode: .fit)
            .overlay {
                if let preview {
                    Image(decorative: preview, scale: 2).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(alignment: .topTrailing) {
                if selected || occupied {
                    Image(systemName: selected ? "checkmark" : "arrow.left.arrow.right")
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 23, height: 23)
                        .background(selected ? Color.accentColor : Color.black.opacity(0.58), in: Circle())
                        .padding(6)
                }
            }
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 12).inset(by: -3).stroke(Color.accentColor, lineWidth: 3)
                }
            }
            .contentShape(Rectangle())
            .task(id: asset.id) {
                let image = await PreviewLoader.shared.load(asset)
                guard !Task.isCancelled else { return }
                preview = image
                failed = image == nil
            }
            .onDisappear { preview = nil }
    }
}

// Decode only requested thumbnails, serially and away from the main thread.
private actor PreviewLoader {
    static let shared = PreviewLoader()
    private let cache = NSCache<NSString, CGImage>()
    init() { cache.totalCostLimit = 24 * 1024 * 1024 }

    func load(_ asset: WallpaperAsset) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let key = asset.id as NSString
        if let image = cache.object(forKey: key) { return image }
        let url = URL(fileURLWithPath: asset.path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 400
              ] as CFDictionary) else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}
