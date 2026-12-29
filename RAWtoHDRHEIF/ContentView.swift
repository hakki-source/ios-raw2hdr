import PhotosUI
import SwiftUI

struct ContentView: View {
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var route: Route?

    enum Route: Hashable {
        case single(Data)
        case batch([String])
    }

    @State private var batchPicks: [PhotosPickerItem] = []
    @State private var singleData: Data?; @State private var sourceLocalIdentifier: String?
    @State private var loadingPick = false
    @State private var loadError: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: "camera.aperture")
                    .font(.system(size: 72))
                    .foregroundStyle(.secondary)
                Text("RAW → HDR HEIF")
                    .font(.title2.bold())
                Text("把 RAW 转换成带 HDR gain map 的 HEIF\n并保存到系统相册")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()

                PhotosPicker(
                    selection: $pickerItems,
                    maxSelectionCount: 0,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Label("选择 RAW 照片", systemImage: "photo.stack")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.accentColor)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal)

                if loadingPick {
                    ProgressView("读取中...").padding(.bottom)
                }
                if let err = loadError {
                    Text(err).font(.footnote).foregroundStyle(.red).padding(.horizontal)
                }
            }
            .padding(.vertical)
            .navigationTitle("RAW HDR")
            .navigationDestination(item: $singleData) { data in
                EditorView(data: data, sourceLocalIdentifier: sourceLocalIdentifier)
            }
            .navigationDestination(isPresented: Binding(
                get: { !batchPicks.isEmpty },
                set: { if !$0 { batchPicks = [] } }
            )) {
                BatchConvertView(picks: batchPicks)
            }
            .onChange(of: pickerItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                handlePicks(newItems)
            }
        }
    }

    private func handlePicks(_ picks: [PhotosPickerItem]) {
        loadError = nil
        if picks.count == 1 {
            loadingPick = true
            let pick = picks[0]
            Task {
                defer { loadingPick = false; pickerItems = [] }
                do {
                    guard let data = try await pick.loadTransferable(type: Data.self) else {
                        loadError = ConvertError.noPickerData.localizedDescription
                        return
                    }
                    sourceLocalIdentifier = item.itemIdentifier; singleData = data
                } catch {
                    loadError = error.localizedDescription
                }
            }
        } else {
            batchPicks = picks
            pickerItems = []
        }
    }
}

#Preview {
    ContentView()
}
