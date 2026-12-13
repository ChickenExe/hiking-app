import SwiftUI

/// The maps kept on the phone, with their size, and a way to remove them.
struct OfflineMapsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let maps = app.offlineMaps
        List {
            if maps.downloads.isEmpty {
                EmptyStateView(title: "No offline maps", systemImage: "map", message: "Open a trail and tap Download to keep its map for when there's no signal.")
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(maps.downloads) { download in
                        LabeledContent(download.name, value: download.bytes.formatted(.byteCount(style: .file)))
                    }
                    .onDelete { offsets in
                        for id in offsets.map({ maps.downloads[$0].id }) { maps.remove(id) }
                    }
                } footer: {
                    Text("Satellite and topographic maps along each trail. Swipe to remove one.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.mossPaper)
        .navigationTitle("Offline maps")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Where the data comes from, and what leaves the phone.
struct AboutView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            Section("Data") {
                AboutRow(title: "Trails, places and elevation", text: "USGS The National Map, with trails from the National Park Service, U.S. Forest Service, state parks and others. Public domain.")
                AboutRow(title: "Topographic and offline maps", text: "Map services and data available from U.S. Geological Survey, National Geospatial Program.")
                AboutRow(title: "Satellite map", text: "Apple Maps.")
            }
            Section("Privacy") {
                AboutRow(title: "On your phone", text: "Walks, notes, photos and settings are stored on this phone.")
                if app.sync.isConfigured {
                    AboutRow(title: "Backup", text: "Finished walks and their photos are also copied to your private MOSS backup.")
                }
                AboutRow(title: "Finding trails", text: "The area you search, to about a kilometer, is sent to the U.S. Geological Survey, and to Apple to name the place.")
                AboutRow(title: "Maps", text: "Maps you look at or download are requested from Apple or the U.S. Geological Survey.")
            }
            Section("Safety") {
                AboutRow(title: "Use your own judgement", text: "Trail data can be wrong or out of date. Carry a backup map, check conditions, and tell someone where you're going.")
            }
            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.mossPaper)
        .navigationTitle("About MOSS")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AboutRow: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.mossInk)
            Text(text).font(.footnote).foregroundStyle(Color.mossMuted)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
