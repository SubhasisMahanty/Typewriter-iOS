import SwiftUI
import UIKit

final class SandboxKeyboardCoordinator: NSObject, ObservableObject, TypewriterKeyboardDelegate {
    @Published var text: String = ""

    func keyboardInsertText(_ text: String) {
        self.text.append(text)
    }

    func keyboardDeleteBackward(count: Int) {
        guard count > 0 else { return }
        let removeCount = min(count, text.count)
        text.removeLast(removeCount)
    }

    func keyboardDeleteWord() {
        while let last = text.last, last.isWhitespace {
            text.removeLast()
        }
        while let last = text.last, !last.isWhitespace {
            text.removeLast()
        }
    }

    func keyboardReplaceCurrentWord(with replacement: String) {
        while let last = text.last, last.isLetter || last == "'" || last == "\u{2019}" {
            text.removeLast()
        }
        text.append(replacement)
    }

    func keyboardMoveCursor(delta: Int) {
        // Sandbox preview keeps cursor at end for simplicity.
    }

    func keyboardReturn() {
        text.append("\n")
    }

    func keyboardAdvanceToNextInputMode() {
        // No-op inside the companion app sandbox.
    }

    func keyboardBeforeCursorText() -> String {
        return text
    }

    func keyboardShouldCapitalize() -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return true }
        if let last = trimmed.last, last == "." || last == "!" || last == "?" || last == "\n" {
            return true
        }
        return text.hasSuffix("\n")
    }

    func keyboardHasFullAccess() -> Bool {
        return true
    }

    func keyboardCurrentClipboardText() -> String? {
        return UIPasteboard.general.string
    }
}

struct EmbeddedTypewriterKeyboard: UIViewRepresentable {
    @ObservedObject var coordinator: SandboxKeyboardCoordinator
    let prefs: KeyboardPreferences

    func makeUIView(context: Context) -> TypewriterKeyboardView {
        let view = TypewriterKeyboardView()
        view.delegate = coordinator
        view.showsGlobeButton = false
        view.setReturnLabel("return")
        view.reloadPreferences()
        return view
    }

    func updateUIView(_ uiView: TypewriterKeyboardView, context: Context) {
        uiView.reloadPreferences()
    }
}

struct ContentView: View {
    @StateObject private var sandbox = SandboxKeyboardCoordinator()
    @State private var prefs: KeyboardPreferences = TypewriterPrefsStore.shared.load()
    @State private var showKeyboardSandbox: Bool = true

    private let crimson = Color(red: 0.71, green: 0.11, blue: 0.16)
    private let bg = Color(red: 0.96, green: 0.965, blue: 0.98)

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        headerCard
                        setupCard
                        mechanismCard
                        sandboxTextCard
                        settingsCard
                    }
                    .padding(16)
                }

                if showKeyboardSandbox {
                    EmbeddedTypewriterKeyboard(coordinator: sandbox, prefs: prefs)
                        .frame(height: 312)
                        .background(Color(red: 0.80, green: 0.81, blue: 0.85))
                        .shadow(color: Color.black.opacity(0.14), radius: 8, y: -2)
                }
            }
            .background(bg.ignoresSafeArea())
            .navigationBarHidden(true)
            .onReceive(NotificationCenter.default.publisher(for: TypewriterPrefsStore.didChangeNotification)) { _ in
                let latest = TypewriterPrefsStore.shared.load()
                if latest != prefs {
                    prefs = latest
                }
            }
        }
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            Image("TypewriterLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: Color.black.opacity(0.12), radius: 4, y: 2)

            VStack(alignment: .leading, spacing: 2) {
                Text("Typewriter")
                    .font(.custom("Arvo-Bold", size: 22))
                    .foregroundColor(Color(red: 0.12, green: 0.13, blue: 0.17))
                Text("iOS Mechanical Keyboard Studio • v1.0.0")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button {
                showKeyboardSandbox.toggle()
            } label: {
                Image(systemName: showKeyboardSandbox ? "keyboard.chevron.compact.down" : "keyboard")
                    .font(.title3)
                    .foregroundColor(crimson)
                    .padding(8)
                    .background(Color.white)
                    .clipShape(Circle())
            }
        }
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ENABLE SYSTEM KEYBOARD")
                .font(.caption.bold())
                .foregroundColor(.secondary)

            Text("1. Open Settings → General → Keyboard → Keyboards → Add New Keyboard → **Typewriter**.")
                .font(.subheadline)
            Text("2. Tap **Typewriter** and toggle **Allow Full Access** for WAV audio strikes, haptics & clipboard. Typing and 4,770-word predictions stay 100% offline.")
                .font(.subheadline)

            if !TypewriterPrefsStore.shared.usesAppGroup {
                Text("Note: This build is running without a shared App Group entitlement. Settings changed inside the keyboard extension will still work via the Quick Studio Menu (⊞).")
                    .font(.caption)
                    .foregroundColor(.orange)
            }

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("Open iOS Settings", systemImage: "gearshape.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(crimson)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var mechanismCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("MECHANISM VIEW")
                    .font(.caption.bold())
                    .foregroundColor(.secondary)
                Spacer()
                Button {
                    prefs.slowMo.toggle()
                    savePrefs()
                } label: {
                    Text(prefs.slowMo ? "0.25× SLOW-MO ON" : "0.25× SLOW-MO")
                        .font(.caption2.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(prefs.slowMo ? crimson : Color(white: 0.92))
                        .foregroundColor(prefs.slowMo ? .white : .primary)
                        .clipShape(Capsule())
                }
            }

            Picker("Mechanism View", selection: Binding(
                get: { prefs.mechanismView },
                set: {
                    prefs.mechanismView = $0
                    savePrefs()
                }
            )) {
                ForEach(MechanismView.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var sandboxTextCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("LIVE TEST PAD")
                    .font(.caption.bold())
                    .foregroundColor(.secondary)
                Spacer()
                if !sandbox.text.isEmpty {
                    Button("Copy") {
                        UIPasteboard.general.string = sandbox.text
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(crimson)

                    Button("Clear") {
                        sandbox.text = ""
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                }
            }

            Text(sandbox.text.isEmpty ? "Tap the mechanical keys below to test sound, haptics & levers..." : sandbox.text)
                .font(.custom("Arvo-Regular", size: 16))
                .foregroundColor(sandbox.text.isEmpty ? .secondary : .primary)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
                .padding(10)
                .background(Color(red: 0.97, green: 0.96, blue: 0.93))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("SOUND, HAPTICS & TYPING")
                .font(.caption.bold())
                .foregroundColor(.secondary)

            Toggle("Mechanical WAV Strikes", isOn: binding(\.soundEnabled))
            if prefs.soundEnabled {
                HStack {
                    Image(systemName: "speaker.fill").foregroundColor(.secondary)
                    Slider(value: binding(\.soundVolume), in: 0.1...1.0)
                        .tint(crimson)
                    Image(systemName: "speaker.wave.3.fill").foregroundColor(.secondary)
                }
            }

            Picker("Haptics", selection: binding(\.hapticsLevel)) {
                Text("Off").tag(0)
                Text("Crisp").tag(1)
                Text("Heavy").tag(2)
            }
            .pickerStyle(.segmented)

            Toggle("Auto-Capitalization", isOn: binding(\.autoCaps))
            Toggle("Offline Predictions (4,770 words)", isOn: binding(\.predictionsEnabled))
            Toggle("Autocorrect on Space", isOn: binding(\.autoCorrectOnSpace))
            Toggle("Spacebar Cursor Trackpad", isOn: binding(\.spacebarTrackpad))
            Toggle("Double-Space Period", isOn: binding(\.doubleSpacePeriod))
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func binding<T>(_ keyPath: WritableKeyPath<KeyboardPreferences, T>) -> Binding<T> {
        Binding(
            get: { prefs[keyPath: keyPath] },
            set: { newValue in
                prefs[keyPath: keyPath] = newValue
                savePrefs()
            }
        )
    }

    private func savePrefs() {
        TypewriterPrefsStore.shared.save(prefs)
    }
}
