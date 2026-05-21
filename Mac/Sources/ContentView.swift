import AppKit
import CoreImage
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ConverterModel: ObservableObject {
    @Published var settings = ConversionSettings.default
    @Published var inputURL: URL?
    @Published var previewData: Data?
    @Published var isRendering = false
    @Published var statusMessage: String?
    @Published var errorMessage: String?
    @Published var isSaving = false

    private var rawFilter: CIRAWFilter?
    private var previewTask: Task<Void, Never>?

    func openFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = rawContentTypes()
        panel.message = "选择 RAW 文件"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        load(url: url)
    }

    func load(url: URL) {
        errorMessage = nil
        statusMessage = nil
        inputURL = url
        do {
            rawFilter = try RAWConverter.shared.makeRAWFilter(url: url)
            scheduleRender()
        } catch {
            errorMessage = error.localizedDescription
            rawFilter = nil
            previewData = nil
        }
    }

    func scheduleRender() {
        previewTask?.cancel()
        previewTask = Task { [weak self, settings] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.renderPreview(settings: settings)
        }
    }

    private func renderPreview(settings: ConversionSettings) async {
        guard let filter = rawFilter else { return }
        isRendering = true
        defer { isRendering = false }
        do {
            let data = try await RAWConverter.shared.renderPreviewHEIF(
                filter: filter,
                settings: settings,
                maxDimension: 1600
            )
            guard !Task.isCancelled else { return }
            self.previewData = data
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveAs() async {
        guard let inputURL else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.heic]
        panel.nameFieldStringValue = inputURL.deletingPathExtension().lastPathComponent + "-hdr.heic"
        panel.message = "保存 HDR HEIF 到"
        guard panel.runModal() == .OK, let outputURL = panel.url else { return }
        await convert(to: outputURL)
    }

    private func convert(to outputURL: URL) async {
        guard let inputURL else { return }
        errorMessage = nil
        statusMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            try await Task.detached(priority: .userInitiated) { [settings] in
                try RAWConverter.shared.convertToFile(
                    inputURL: inputURL,
                    outputURL: outputURL,
                    settings: settings
                )
            }.value
            statusMessage = "已保存：\(outputURL.lastPathComponent)"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func rawContentTypes() -> [UTType] {
        var types: [UTType] = [
            .rawImage,
            UTType("com.adobe.raw-image"),
            UTType("com.canon.cr2-raw-image"),
            UTType("com.canon.cr3-raw-image"),
            UTType("com.sony.arw-raw-image"),
            UTType("com.nikon.raw-image"),
            UTType("com.nikon.nrw-raw-image"),
            UTType("com.fuji.raw-image"),
            UTType("com.olympus.raw-image"),
            UTType("com.panasonic.raw-image"),
            UTType("com.pentax.raw-image"),
            UTType("com.leica.raw-image"),
            UTType("com.hasselblad.3fr-raw-image"),
        ].compactMap { $0 }
        types.append(contentsOf: [.image])
        return types
    }
}

struct ContentView: View {
    @StateObject private var model = ConverterModel()

    var body: some View {
        VStack(spacing: 0) {
            previewArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            controls
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minWidth: 720, minHeight: 600)
        .onChange(of: model.settings) { _, _ in
            model.scheduleRender()
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers: providers)
        }
    }

    private var previewArea: some View {
        ZStack {
            Color.black
            if let data = model.previewData {
                HDRImageView(heifData: data)
            } else if model.isRendering {
                ProgressView().tint(.white)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 56))
                        .foregroundStyle(.secondary)
                    Text("拖入 RAW 文件，或按下方按钮选择")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button {
                    model.openFile()
                } label: {
                    Label("选择 RAW", systemImage: "folder")
                }
                .keyboardShortcut("o")

                if let inputURL = model.inputURL {
                    Text(inputURL.lastPathComponent)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button {
                    Task { await model.saveAs() }
                } label: {
                    if model.isSaving {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("转换并保存…", systemImage: "square.and.arrow.down")
                    }
                }
                .keyboardShortcut("s")
                .disabled(model.inputURL == nil || model.isSaving)
                .buttonStyle(.borderedProminent)
            }

            slider(
                title: "曝光",
                value: $model.settings.exposure,
                range: ConversionSettings.exposureRange,
                format: "%+.2f EV"
            )
            slider(
                title: "HDR 强度",
                value: $model.settings.hdrHeadroom,
                range: ConversionSettings.hdrHeadroomRange,
                format: "%.2f×"
            )

            if let msg = model.statusMessage {
                Label(msg, systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.green)
            }
            if let err = model.errorMessage {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding(16)
    }

    @ViewBuilder
    private func slider(
        title: String,
        value: Binding<Float>,
        range: ClosedRange<Float>,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.callout)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in model.load(url: url) }
        }
        return true
    }
}
