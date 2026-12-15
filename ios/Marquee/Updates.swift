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

struct UpdateSection: View {
    @Environment(\.openURL) private var openURL
    @State private var checking = false
    @State private var found: Updates.Release?
    @State private var message: String?

    var body: some View {
        Section("App") {
            Button {
                Task { await check() }
            } label: {
                HStack {
                    Label("Check for updates", systemImage: "arrow.triangle.2.circlepath")
                    Spacer()
                    if checking { ProgressView() }
                }
            }
            if let found {
                Button {
                    openURL(found.download ?? found.page)
                } label: {
                    Label("Download PlexFlix build \(found.build)", systemImage: "arrow.down.circle.fill")
                        .foregroundColor(.brand)
                }
                Text("Install the downloaded file with Sideloadly, the same way as before. Your sign-in is kept.")
                    .font(.caption).foregroundColor(.secondary)
            } else if let message {
                Text(message).font(.caption).foregroundColor(.secondary)
            }
            Text("This is build \(Updates.currentBuild)").font(.caption).foregroundColor(.secondary)
        }
    }

    private func check() async {
        checking = true
        message = nil
        found = nil
        do {
            if let r = try await Updates.latest(), r.build > Updates.currentBuild {
                found = r
            } else {
                message = "You're on the latest version."
            }
        } catch {
            message = "Couldn't check for updates right now."
        }
        checking = false
    }
}
