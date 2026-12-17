import SwiftUI
import ScreenCaptureKit

@main
struct OmniXRCastApp: App {
    @StateObject private var controller = CastController()

    var body: some Scene {
        WindowGroup(Brand.cast) {
            CastView().environmentObject(controller)
                .frame(minWidth: 620, minHeight: 720)
        }
        .windowResizability(.contentSize)
    }
}

struct CastView: View {
    @EnvironmentObject var c: CastController

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text(Brand.app).font(.system(size: 34, weight: .bold))
                Text("Cast").font(.system(size: 34, weight: .bold)).foregroundStyle(.cyan)
                Spacer()
                Circle().fill(c.clientName == nil ? Color.orange : Color.green).frame(width: 10, height: 10)
                Text(c.clientName ?? "No iPhone").foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Pairing code").font(.headline).foregroundStyle(.secondary)
                    HStack(spacing: 14) {
                        Text(c.pin.map(String.init).joined(separator: " "))
                            .font(.system(size: 40, weight: .bold, design: .monospaced))
                            .foregroundStyle(.cyan)
                            .textSelection(.enabled)
                        Button("New code") { c.regeneratePin() }
                    }
                    Text("Only needed once per iPhone. In \(Brand.app): Apps → Mac Cast → pick this Mac → type this code.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Paired iPhones").font(.headline).foregroundStyle(.secondary)
                    if c.pairedDevices.isEmpty {
                        Text("None yet").foregroundStyle(.tertiary)
                    }
                    ForEach(c.pairedDevices) { d in
                        HStack {
                            Image(systemName: "iphone")
                            Text(d.name).lineLimit(1)
                            Spacer()
                            Button("Forget") { c.forget(d) }.controlSize(.small)
                        }
                    }
                }
                .frame(width: 220, alignment: .leading)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Let my iPhone control this Mac (mouse and keyboard)", isOn: $c.allowControl)
                    if c.allowControl && !c.canControl {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text("Needs Accessibility permission").font(.callout)
                            Button("Allow…") { c.requestControlPermission() }.controlSize(.small)
                        }
                    }
                    Toggle("Start casting automatically when my iPhone connects", isOn: $c.autoStart)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if c.needsPermission {
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Screen Recording permission is needed").font(.headline)
                        Text("Turn on \(Brand.cast) under Screen & System Audio Recording, then quit and reopen this app.")
                            .font(.callout).foregroundStyle(.secondary)
                        HStack {
                            Button("Open System Settings") { c.openScreenRecordingSettings() }
                            Button("Check again") { Task { await c.refreshSources() } }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            HStack {
                Text("What to cast").font(.headline)
                Spacer()
                Button { Task { await c.refreshSources() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            }
            List(selection: $c.selection) {
                Section("Screens") {
                    ForEach(c.displays, id: \.displayID) { d in
                        Label("Display \(d.displayID) · \(d.width)×\(d.height)", systemImage: "display")
                            .tag(CastSource.display(d.displayID))
                    }
                }
                Section("Windows") {
                    ForEach(c.windows, id: \.windowID) { w in
                        Label("\(w.owningApplication?.applicationName ?? "App") — \(w.title ?? "")", systemImage: "macwindow")
                            .lineLimit(1)
                            .tag(CastSource.window(w.windowID))
                    }
                }
            }
            .frame(minHeight: 200)
            .disabled(c.isCapturing)

            HStack(spacing: 16) {
                Picker("Quality", selection: $c.quality) {
                    ForEach(CastQuality.allCases) { Text($0.rawValue).tag($0) }
                }.frame(width: 240)
                Toggle("Send sound", isOn: $c.includeAudio)
            }
            .disabled(c.isCapturing)

            HStack {
                if c.isCapturing {
                    Button(role: .destructive) { Task { await c.stop() } } label: {
                        Text("Stop casting").frame(minWidth: 160)
                    }.controlSize(.large)
                } else {
                    Button { Task { await c.start() } } label: {
                        Text("Start casting").frame(minWidth: 160)
                    }.controlSize(.large).buttonStyle(.borderedProminent).tint(.cyan)
                }
                Text(c.status).foregroundStyle(.secondary).lineLimit(2)
            }

            Text("Video goes directly from this Mac to your iPhone over your Wi-Fi. Protected video (Netflix, Prime and similar) shows up black — that is enforced by macOS.")
                .font(.footnote).foregroundStyle(.tertiary)
        }
        .padding(24)
    }
}
