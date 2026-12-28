import SwiftUI

struct SaverOptions: View {
    @State var settings: Preferences
    let finish: (Preferences?) -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Stats Saver").font(.title2.bold())
            Text("Only selected readings are sampled. A dash means macOS or the hardware did not supply a value.")
                .foregroundStyle(.secondary)
            ForEach($settings.rows) { $row in
                HStack {
                    Toggle(row.id.rawValue, isOn: $row.enabled).frame(width: 125, alignment: .leading)
                    if row.processor {
                        Toggle("Usage", isOn: $row.usage)
                        Toggle("Temperature", isOn: $row.temperature)
                    }
                    if row.id == .cpu { Toggle("Cores", isOn: $row.cores) }
                    Spacer()
                    if row.id == .gpu || row.id == .memory {
                        Toggle("Bars", isOn: $row.bars).disabled(!row.graph || !row.showsUsage)
                    }
                    Toggle("Graph", isOn: $row.graph).disabled(!row.showsUsage)
                    Button { move(row.id, -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(row.id == settings.rows.first?.id).accessibilityLabel("Move up")
                    Button { move(row.id, 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(row.id == settings.rows.last?.id).accessibilityLabel("Move down")
                }
            }
            Divider()
            HStack {
                Toggle("Storage capacity", isOn: $settings.capacity)
                Toggle("Power", isOn: $settings.power)
                Toggle("Uptime", isOn: $settings.uptime)
                Toggle("Fans", isOn: $settings.fans)
                Toggle("Seconds", isOn: $settings.seconds)
            }
            Picker("History", selection: $settings.minutes) {
                ForEach([1, 2, 5], id: \.self) { Text("\($0) min").tag($0) }
            }.pickerStyle(.segmented).frame(width: 300)
            Divider()
            HStack {
                Button("Restore defaults") { settings = Preferences() }
                Spacer()
                Button("Cancel") { finish(nil) }.keyboardShortcut(.cancelAction)
                Button("Save") { finish(settings) }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 700).fixedSize(horizontal: false, vertical: true)
    }
    
    private func move(_ widget: Widget, _ offset: Int) {
        guard let index = settings.rows.firstIndex(where: { $0.id == widget }),
              settings.rows.indices.contains(index + offset) else { return }
        settings.rows.swapAt(index, index + offset)
    }
}
