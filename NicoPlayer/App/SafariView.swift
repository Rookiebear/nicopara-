import SafariServices
import SwiftUI

/// アプリの中で開くウェブページ。閉じると元の画面に戻り、動画の再生も続く。
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

/// シートで開くページ。
struct WebPageLink: Identifiable {
    let url: URL
    var id: URL { url }
}
