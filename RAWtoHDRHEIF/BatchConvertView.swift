import PhotosUI
import SwiftUI

@MainActor
final class BatchModel: ObservableObject {
    enum ItemStatus: Equatable {
        case pending
        case converting
        case saved
        case failed(String)
    }

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let pickerID: String
        var filename: String
        var status: ItemStatus = .pending
    }

    @Published var items: [Item] = []
    @Published var progress: Double = 0
    @Published var isRunning = false
    @Published var settings = ConversionSettings.default

    private var workTask: Task<Void, Never>?

    func populate(from picks: [PhotosPickerItem]) {
        items = picks.enumerated().map { idx, pick in
            Item(
                pickerID: pick.itemIdentifier ?? UUID().uuidString,
                filename: pick.supportedContentTypes.first?.preferredFilenameExtension.map { "RAW \(idx + 1).\($0)" } ?? "RAW \(idx + 1)"
            )
        }
    }

    func run(picks: [PhotosPickerItem]) {
        guard !isRunning, !picks.isEmpty else { return }
        isRunning = true
        progress = 0
        workTask = Task { [settings, picks] in
            let total = picks.count
            for (idx, pick) in picks.enumerated() {
                if Task.isCancelled { break }
                await self.process(pick: pick, index: idx, settings: settings)
                await MainActor.run {
                    self.progress = Double(idx + 1) / Double(total)
                }
            }
            await MainActor.run {
                self.isRunning = false
            }
        }
    }

    func cancel() {
        workTask?.cancel()
        isRunning = false
    }

    private func process(pick: PhotosPickerItem, index: Int, settings: ConversionSettings) async {
        await MainActor.run {
            guard index < items.count else { return }
            items[index].status = .converting
        }

        do {
            guard let data = try await pick.loadTransferable(type: Data.self) else {
                throw ConvertError.noPickerData
            }
            let heif = try await Task.detached(priority: .userInitiated) {
                try RAWConverter.shared.encodeHEIF(data: data, settings: settings)
            }.value
            try await PhotoLibrarySaver.save(heifData: heif, originalLocalIdentifier: pick.itemIdentifier)
            await MainActor.run {
                guard index < items.count else { return }
                items[index].status = .saved
            }
        } catch {
            await MainActor.run {
                guard index < items.count else { return }
                items[index].status = .failed(error.localizedDescription)
            }
        }
    }
}

struct BatchConvertView: View {
    let picks: [PhotosPickerItem]
    @StateObject private var model = BatchModel()

    var body: some View {
        VStack(spacing: 12) {
            ProgressView(value: model.progress)
                .padding(.horizontal)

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
            .disabled(model.isRunning)

            List(model.items) { item in
                HStack {
                    Text(item.filename).font(.callout)
                    Spacer()
                    statusView(item.status)
                }
            }
            .listStyle(.plain)

            HStack {
                if model.isRunning {
                    Button(role: .destructive) { model.cancel() } label: {
                        Label("取消", systemImage: "xmark.circle")
                    }
                } else {
                    Button {
                        model.run(picks: picks)
                    } label: {
                        Label("开始转换 \(picks.count) 张", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.items.allSatisfy { $0.status == .saved })
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical)
        .navigationTitle("批量转换")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.populate(from: picks) }
    }

    @ViewBuilder
    private func statusView(_ status: BatchModel.ItemStatus) -> some View {
        switch status {
        case .pending:
            Text("等待").font(.caption).foregroundStyle(.secondary)
        case .converting:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text("转换中").font(.caption).foregroundStyle(.secondary)
            }
        case .saved:
            Label("已保存", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .failed(let msg):
            Label(msg, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(2)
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
