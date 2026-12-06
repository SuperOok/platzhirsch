import SwiftUI
import WebKit

/// Kino-Website im eingebetteten Browser: bis zum Saalplan navigieren (z. B. über die
/// Ticketbuchung), dann wird der sichtbare Ausschnitt als Bild an die Saalplan-Erkennung gegeben.
struct WebPlanImportView: View {
    @Environment(\.dismiss) private var dismiss
    let startURL: URL?
    let onCapture: (UIImage) -> Void

    @State private var address = ""
    @State private var model = WebModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button { model.webView.goBack() } label: { Image(systemName: "chevron.backward") }
                        .disabled(!model.canGoBack)
                    TextField("Website des Kinos", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { load(address) }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color(.secondarySystemBackground), in: Capsule())
                    if model.isLoading { ProgressView() }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)

                WebViewContainer(webView: model.webView)
                    .overlay {
                        if model.webView.url == nil {
                            ContentUnavailableView("Website eingeben", systemImage: "globe",
                                                   description: Text("Zum Saalplan navigieren, etwa über die Ticketbuchung einer Vorstellung."))
                        }
                    }

                VStack(spacing: 6) {
                    Button {
                        capture()
                    } label: {
                        Label("Sichtbaren Saalplan übernehmen", systemImage: "viewfinder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.webView.url == nil)
                    Text("Vorher so scrollen und zoomen, dass möglichst nur die Sitze zu sehen sind.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .background(.bar)
            }
            .navigationTitle("Saalplan von Website")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", role: .cancel) { dismiss() }
                }
            }
            .onAppear {
                if let startURL, model.webView.url == nil {
                    address = startURL.absoluteString
                    load(address)
                }
            }
            .onChange(of: model.currentURL) { _, url in
                if let url { address = url.absoluteString }
            }
        }
    }

    private func load(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let full = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: full) else { return }
        model.webView.load(URLRequest(url: url))
    }

    private func capture() {
        model.webView.takeSnapshot(with: nil) { image, _ in
            guard let image else { return }
            onCapture(image)
            dismiss()
        }
    }
}

@MainActor
@Observable
final class WebModel: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    var isLoading = false
    var canGoBack = false
    var currentURL: URL?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
    }

    private func update() {
        isLoading = webView.isLoading
        canGoBack = webView.canGoBack
        currentURL = webView.url
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { update() }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { update() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { update() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { update() }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { update() }
}

private struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
