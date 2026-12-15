import SwiftUI

/// Checks the public PlexFlix repo for a newer iPhone build.
enum Updates {
    static let repo = "Fudgeamin99/PlexFlix"

    struct Release: Equatable {
        let build: Int
        let page: URL
        let download: URL?
    }

    static var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
    }

    static func latest() async throws -> Release? {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=30") else { return nil }
        var r = URLRequest(url: url)
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.timeoutInterval = 15
        let (d, resp) = try await URLSession.shared.data(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let list = try JSONSerialization.jsonObject(with: d) as? [[String: Any]] else {
            throw PlexError.http((resp as? HTTPURLResponse)?.statusCode ?? 0)
        }
        var best: Release?
        for rel in list {
            guard let tag = rel["tag_name"] as? String, tag.hasPrefix("ios-"),
                  let n = Int(tag.dropFirst(4)), n > (best?.build ?? 0),
                  let page = (rel["html_url"] as? String).flatMap(URL.init(string:)) else { continue }
            let assets = rel["assets"] as? [[String: Any]] ?? []
            let ipa = assets.first { ($0["name"] as? String)?.hasSuffix(".ipa") == true }?["browser_download_url"] as? String
            best = Release(build: n, page: page, download: ipa.flatMap(URL.init(string:)))
        }
        return best
    }
}

/// More › App. When a newer build is known (from the Home banner or a check), a red Install button;
/// otherwise a "Check for updates" row.
struct UpdateSection: View {
    @EnvironmentObject var app: AppState
    @Environment(\.openURL) private var openURL
    @State private var checking = false
    @State private var found: Updates.Release?
    @State private var message: String?

    private var available: Updates.Release? {
        if let found { return found }
        if let u = app.update, u.build > Updates.currentBuild { return u }
        return nil
    }

    var body: some View {
        Section {
            if let r = available {
                Button {
                    openURL(r.download ?? r.page)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.clockwise")
                        Text("Install PlexFlix build \(String(r.build))").fontWeight(.bold)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.down.to.line")
                    }
                    .font(.system(size: 16))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.brand))
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } else {
                Button {
                    Task { await check() }
                } label: {
                    HStack {
                        Label("Check for updates", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if checking { ProgressView() }
                    }
                }
                .foregroundColor(.primary)
                .disabled(checking)
            }
        } header: {
            Text("App")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let message { Text(message) }
                Text("This is build \(String(Updates.currentBuild)). iPhone opens the download for Sideloadly; your sign-in is kept.")
            }
        }
    }

    private func check() async {
        checking = true
        message = nil
        found = nil
        do {
            if let r = try await Updates.latest(), r.build > Updates.currentBuild {
                found = r
                app.update = r
            } else {
                message = "You're on the latest version."
            }
        } catch {
            message = "Couldn't check for updates right now."
        }
        checking = false
    }
}
