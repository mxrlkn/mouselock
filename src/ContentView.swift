import SwiftUI

struct ContentView: View {
    @StateObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading) {
            Text("Resolution").font(.title2).padding(.bottom, 3)
            HStack() {
                VStack(alignment: .leading) {
                    Text("Width").padding(.bottom, -4)
                    TextField("Width", text: $appState.width)
                }
                VStack(alignment: .leading) {
                    Text("Height").padding(.bottom, -4)
                    TextField("Height", text: $appState.height)
                }
            }.padding(.bottom)
            Text("Activate").font(.title2).padding(.bottom, 3)
            VStack(alignment: .leading) {
                Text("Activate only when one of these apps are in focus or always.").fixedSize(horizontal: false, vertical: true)
                ForEach(self.appState.games.sorted(by: {$0.value < $1.value}), id: \.key) { key, value in
                    let name = value.components(separatedBy: "/")[1];
                    Toggle(name, isOn: Binding(
                        get: {self.appState.activegames[key] ?? false},
                        set: {value in self.appState.activegames[key] = value}
                    )).disabled(self.appState.active)
                }
                Toggle("Always", isOn: $appState.active)
            }.padding(.bottom)
            Text("Mode").font(.title2).padding(.bottom, 3)
            VStack(alignment: .leading) {
                Picker("", selection: $appState.safeMode) {
                    Text("Clamp (recommended)").tag(true)
                    Text("Legacy").tag(false)
                }.pickerStyle(.radioGroup).labelsHidden()
                Text("Clamp only moves the cursor back when it leaves the area and works with multiple monitors.")
                    .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(.bottom)
            Text("Debug").font(.title2).padding(.bottom, 3)
            VStack(alignment: .leading) {
                Toggle("Write mouse log (CSV)", isOn: $appState.debugLog)
                Button("Open log folder") {
                    let dir = MouseLogger.shared.logDir
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(dir)
                }
            }
        }.padding(30).padding(.top, -5).frame(width: 340)
    }
}
