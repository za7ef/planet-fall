import SwiftUI
import UIKit

/// يتحقق من آخر إصدار على GitHub عند التشغيل.
final class UpdateChecker: ObservableObject {
    @Published var showAlert = false
    @Published var message = ""
    private var releaseURL: URL?
    private let repo = "za7ef/planet-fall"

    func check() {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=5") else { return }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let self, let data,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
            let current = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0
            for r in arr {
                if (r["draft"] as? Bool) == true { continue }
                let tag = r["tag_name"] as? String ?? ""
                guard tag.hasPrefix("build-"), let n = Int(tag.dropFirst(6)) else { continue }
                if n > current {
                    let name = r["name"] as? String ?? tag
                    let body = (r["body"] as? String ?? "").prefix(600)
                    let link = URL(string: r["html_url"] as? String ?? "")
                    DispatchQueue.main.async {
                        self.releaseURL = link
                        self.message = "\(name)\n\nما الجديد:\n\(body)"
                        self.showAlert = true
                    }
                }
                return
            }
        }.resume()
    }

    func openRelease() {
        if let u = releaseURL, u.scheme == "https", u.host == "github.com" { UIApplication.shared.open(u) }
    }
}
