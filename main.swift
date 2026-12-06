// FloatingAI - a transparent, draggable, always-on-top chat window for macOS
// that asks Gemini questions and (tries to) stay hidden from screen capture.
//
// Build:  swiftc main.swift -o FloatingAI -framework Cocoa
// Run:    GEMINI_API_KEY=your_key ./FloatingAI      (or paste the key via the ⚙︎ button)

import Cocoa
import SwiftUI
import Combine

// MARK: - Window

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }   // needed so the text field can type
    override var canBecomeMain: Bool { false }
}

// MARK: - Model

struct ChatMessage: Identifiable {
    let id = UUID()
    let role: String      // "user" or "model"
    var text: String
    var isError = false
}

@MainActor
final class ChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var input = ""
    @Published var isLoading = false
    @Published var showSettings = false
    @Published var opacity: Double = 0.85

    @Published var apiKey: String = UserDefaults.standard.string(forKey: "geminiKey")
        ?? ProcessInfo.processInfo.environment["GEMINI_API_KEY"] ?? "" {
        didSet { UserDefaults.standard.set(apiKey, forKey: "geminiKey") }
    }
    // Change this if Google renames/retires the model.
    @Published var modelName: String = UserDefaults.standard.string(forKey: "geminiModel") ?? "gemini-4-hydrogen" {
        didSet { UserDefaults.standard.set(modelName, forKey: "geminiModel") }
    }

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }
        guard !apiKey.isEmpty else {
            messages.append(.init(role: "model", text: "Add your Gemini API key via the ⚙︎ button.", isError: true))
            showSettings = true
            return
        }
        input = ""
        messages.append(.init(role: "user", text: text))
        isLoading = true
        let history = messages.filter { !$0.isError }
        Task {
            do {
                let reply = try await callGemini(history)
                messages.append(.init(role: "model", text: reply))
            } catch {
                messages.append(.init(role: "model", text: "Error: \(error.localizedDescription)", isError: true))
            }
            isLoading = false
        }
    }

    private func callGemini(_ history: [ChatMessage]) async throws -> String {
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):generateContent")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        let body: [String: Any] = [
            "contents": history.map { ["role": $0.role, "parts": [["text": $0.text]]] }
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard http.statusCode == 200 else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "Gemini", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: msg])
        }
        guard
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let cands = json["candidates"] as? [[String: Any]],
            let content = cands.first?["content"] as? [String: Any],
            let parts = content["parts"] as? [[String: Any]]
        else { throw URLError(.cannotParseResponse) }
        return parts.compactMap { $0["text"] as? String }.joined()
    }
}

// MARK: - UI

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct ChatView: View {
    @ObservedObject var model: ChatModel

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Gemini").font(.headline)
                Spacer()
                Image(systemName: "circle.lefthalf.filled").foregroundStyle(.secondary)
                Slider(value: $model.opacity, in: 0.25...1).frame(width: 80)
                Button { model.messages.removeAll() } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain)
                Button { model.showSettings.toggle() } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.plain)
            }

            if model.showSettings {
                VStack(alignment: .leading, spacing: 4) {
                    SecureField("Gemini API key", text: $model.apiKey)
                    TextField("Model", text: $model.modelName)
                }
                .textFieldStyle(.roundedBorder)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(model.messages) { m in
                            Text(m.text)
                                .textSelection(.enabled)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: m.role == "user" ? .trailing : .leading)
                                .background(
                                    (m.isError ? Color.red : (m.role == "user" ? Color.accentColor : Color.gray))
                                        .opacity(0.25),
                                    in: RoundedRectangle(cornerRadius: 10))
                                .id(m.id)
                        }
                        if model.isLoading { ProgressView().controlSize(.small) }
                    }
                }
                .onChange(of: model.messages.count) { _, _ in
                    if let last = model.messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }

            TextField("Ask Gemini…", text: $model.input, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .onSubmit { model.send() }
        }
        .padding(12)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = ChatModel()
    var panel: FloatingPanel!
    var statusItem: NSStatusItem!
    var clickThroughItem: NSMenuItem!
    var cancellable: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let panel = FloatingPanel(
            contentRect: NSRect(x: 200, y: 200, width: 380, height: 520),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.sharingType = .none            // <- asks macOS to exclude this window from capture
        panel.contentView = NSHostingView(rootView: ChatView(model: model))
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel

        cancellable = model.$opacity.sink { [weak panel] v in panel?.alphaValue = v }
        panel.alphaValue = model.opacity

        // Menu bar icon (the app has no Dock icon)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "FloatingAI")
        let menu = NSMenu()
        menu.addItem(withTitle: "Show / Hide", action: #selector(toggleVisible), keyEquivalent: "")
        clickThroughItem = menu.addItem(withTitle: "Click-through (mouse passes through)",
                                        action: #selector(toggleClickThrough), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.forEach { $0.target = $0.action == #selector(NSApplication.terminate(_:)) ? NSApp : self }
        statusItem.menu = menu
    }

    @objc func toggleVisible() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.makeKeyAndOrderFront(nil) }
    }

    @objc func toggleClickThrough() {
        panel.ignoresMouseEvents.toggle()
        clickThroughItem.state = panel.ignoresMouseEvents ? .on : .off
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
