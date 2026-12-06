import SwiftUI
import ReplayKit

@main
struct IphoneScreenSenderApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    // CAMBIA ESTA IP POR LA DE TU PC (ej: "192.168.100.4")
    @State private var pcIP: String = "192.168.100.4"

    var body: some View {
        VStack(spacing: 25) {
            Text("Transmisor a PC")
                .font(.largeTitle)
                .bold()

            VStack(alignment: .leading) {
                Text("IP de tu PC con Windows:")
                    .font(.caption)
                    .foregroundColor(.gray)
                TextField("192.168.1.X", text: $pcIP)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .keyboardType(.decimalPad)
                    .onChange(of: pcIP) { newValue in
                        UserDefaults(suiteName: "group.com.tuusuario.sender")?.set(newValue, forKey: "pcIP")
                    }
            }
            .padding(.horizontal, 40)

            Text("Toca el círculo para iniciar la transmisión:")
                .font(.subheadline)

            BroadcastPickerView()
                .frame(width: 70, height: 70)
        }
        .onAppear {
            UserDefaults(suiteName: "group.com.tuusuario.sender")?.set(pcIP, forKey: "pcIP")
        }
    }
}

struct BroadcastPickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 70, height: 70))
        picker.preferredExtension = "com.tuusuario.IphoneScreenSender.BroadcastExtension"
        picker.showsMicrophoneButton = false
        return picker
    }
    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
