import CoreImage
import PhotosUI
import SwiftUI

@MainActor
final class EditorModel: ObservableObject {
    @Published var settings = ConversionSettings.default
    @Published var previewData: Data?
    @Published var isRendering = false
    @Published var saveState: SaveState = .idle
    @Published var errorMessage: String?

    enum SaveState: Equatable {
        case idle
        case converting
        case saving
        case done
    }

    private let data: Data; private let sourceLocalIdentifier: String?
    private var rawFilter: CIRAWFilter?
    private var previewTask: Task<Void, Never>?

    init(data: Data, sourceLocalIdentifier: String? = nil) {
        self.data = data; self.sourceLocalIdentifier = sourceLocalIdentifier
    }

    func loadFilter() {
        do {
            rawFilter = try RAWConverter.shared.makeRAWFilter(data: data)
            scheduleRender()
        } catch {
            errorMessage = error.localizedDescription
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

    func convertAndSave() async {
        saveState = .converting
        errorMessage = nil
        do {
            let heif = try await Task.detached(priority: .userInitiated) { [data, settings] in
                try RAWConverter.shared.encodeHEIF(data: data, settings: settings)
            }.value
            saveState = .saving
            try await PhotoLibrarySaver.save(heifData: heif, originalLocalIdentifier: sourceLocalIdentifier)
            saveState = .done
        } catch {
            saveState = .idle
            errorMessage = error.localizedDescription
        }
    }
}

struct EditorView: View {
    @StateObject private var model: EditorModel

    init(data: Data, sourceLocalIdentifier: String? = nil) {
        _model = StateObject(wrappedValue: EditorModel(data: data, sourceLocalIdentifier: sourceLocalIdentifier))
    }

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Color.black
                if model.previewData != nil {
                    HDRImageView(heifData: model.previewData)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .aspectRatio(3.0/2.0, contentMode: .fit)
            .frame(maxWidth:.infinity,minHeight:0,maxHeight:.infinity)
            .clipped()

            VStack(spacing: 12) {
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
            }
            .padding(.horizontal)

            if let err = model.errorMessage {
                Text(err)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
            }

            Button(action: { Task { await model.convertAndSave() } }) {
                HStack {
                    if model.saveState == .converting {
                        ProgressView().tint(.white)
                        Text("转换中...")
                    } else if model.saveState == .saving {
                        ProgressView().tint(.white)
                        Text("保存中...")
                    } else if model.saveState == .done {
                        Image(systemName: "checkmark.circle.fill")
                        Text("已保存到相册")
                    } else {
                        Image(systemName: "square.and.arrow.down")
                        Text("转换并保存到相册")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(model.saveState == .done ? Color.green : Color.accentColor)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(model.saveState == .converting || model.saveState == .saving)
            .padding(.horizontal)
        }
        .padding(.vertical)
        .navigationTitle("转换")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.loadFilter() }
        .onChange(of: model.settings) { _, _ in
            model.scheduleRender()
        }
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
}
