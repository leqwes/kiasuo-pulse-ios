import SwiftUI
import UIKit
import WebKit

private let kiasuoInterceptorJS = """
(function() {
  if (window.__kiasuoHooked) return;
  window.__kiasuoHooked = true;

  function post(payload) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.kiasuoBridge) {
        window.webkit.messageHandlers.kiasuoBridge.postMessage(payload);
      }
    } catch (e) {}
  }

  function inspectUrl(url) {
    if (!url || typeof url !== 'string') return;
    if (url.indexOf('diaryapi.kiasuo.ru') === -1 && url.indexOf('/diary/') === -1) return;
    var sid = url.match(/[?&]id=(\\d+)/);
    if (sid && sid[1]) post({ type: 'studentId', value: sid[1] });
    var pid = url.match(/lesson_marks\\/(\\d+)/);
    if (pid && pid[1]) post({ type: 'periodId', value: pid[1] });
    var fid = url.match(/student_marks\\/(\\d+)/);
    if (fid && fid[1]) post({ type: 'finalId', value: fid[1] });
  }

  function inspectAuth(val) {
    if (!val || typeof val !== 'string') return;
    var trimmed = val.trim();
    if (trimmed.toLowerCase().indexOf('bearer ') === 0) {
      var jwt = trimmed.slice(7).trim();
      if (jwt.split('.').length === 3) {
        post({ type: 'token', value: jwt });
      }
    }
  }

  var origOpen = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function(method, url) {
    inspectUrl(String(url || ''));
    return origOpen.apply(this, arguments);
  };

  var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
  XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
    if (name && String(name).toLowerCase() === 'authorization') {
      inspectAuth(String(value || ''));
    }
    return origSetHeader.apply(this, arguments);
  };

  if (window.fetch) {
    var origFetch = window.fetch;
    window.fetch = function(input, init) {
      try {
        var url = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
        inspectUrl(url);
        if (init && init.headers) {
          if (typeof Headers !== 'undefined' && init.headers instanceof Headers) {
            inspectAuth(init.headers.get('authorization') || init.headers.get('Authorization'));
          } else if (typeof init.headers === 'object') {
            for (var k in init.headers) {
              if (k.toLowerCase() === 'authorization') inspectAuth(init.headers[k]);
            }
          }
        }
      } catch (e) {}
      return origFetch.apply(this, arguments);
    };
  }
})();
"""

struct KiasuoWebViewRepresentable: UIViewRepresentable {
    let url: URL
    let reloadToken: Int
    let onCaptured: (_ type: String, _ value: String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCaptured: onCaptured)
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        let script = WKUserScript(source: kiasuoInterceptorJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        contentController.addUserScript(script)
        contentController.add(context.coordinator, name: "kiasuoBridge")

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController = contentController
        config.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 5/255, green: 5/255, blue: 7/255, alpha: 1)
        webView.load(URLRequest(url: url))
        context.coordinator.lastReloadToken = reloadToken
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            webView.load(URLRequest(url: url))
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "kiasuoBridge")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        let onCaptured: (_ type: String, _ value: String) -> Void
        var lastReloadToken: Int = 0

        init(onCaptured: @escaping (_ type: String, _ value: String) -> Void) {
            self.onCaptured = onCaptured
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String,
                  let value = dict["value"] as? String,
                  !value.isEmpty else { return }

            DispatchQueue.main.async {
                self.onCaptured(type, value)
            }
        }
    }
}

struct KiasuoAuthSheetView: View {
    @ObservedObject var store: KiasuoStore
    @Environment(\.dismiss) private var dismiss
    @State private var capturedToken = false
    @State private var capturedFinalsCount = 0
    @State private var reloadCounter = 0

    var body: some View {
        let isFinalsMode = store.loginSheetMode == .captureFinals
        NavigationView {
            ZStack {
                PulseTheme.bg.ignoresSafeArea()
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Circle()
                            .fill((capturedToken || capturedFinalsCount > 0) ? PulseTheme.emerald : PulseTheme.red)
                            .frame(width: 8, height: 8)
                        Text(bannerText(isFinalsMode: isFinalsMode))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(.white.opacity(0.88))
                            .lineLimit(2)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black)

                    KiasuoWebViewRepresentable(
                        url: URL(string: "https://pwa.kiasuo.ru")!,
                        reloadToken: reloadCounter
                    ) { type, value in
                        switch type {
                        case "studentId":
                            store.saveCredentials(token: store.bearerToken, studentId: value, periodId: nil)
                        case "periodId":
                            store.saveCredentials(token: store.bearerToken, studentId: nil, periodId: value)
                        case "finalId":
                            capturedFinalsCount += 1
                            store.handleCapturedFinalMarkId(value)
                        case "token":
                            store.saveCredentials(token: value)
                            if !isFinalsMode && !capturedToken {
                                capturedToken = true
                                Task {
                                    await store.syncAll(notifyNew: false, allowSilentRefresh: false)
                                    try? await Task.sleep(nanoseconds: 500_000_000)
                                    dismiss()
                                }
                            }
                        default:
                            break
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(isFinalsMode ? "Готово" : "Закрыть") { dismiss() }
                        .foregroundColor(.white.opacity(0.85))
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        reloadCounter += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(.white.opacity(0.8))
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func bannerText(isFinalsMode: Bool) -> String {
        if isFinalsMode {
            return capturedFinalsCount > 0
                ? "ПОДТЯНУТО КЛАССОВ: \(capturedFinalsCount) · НАЖМИ «ГОТОВО»"
                : "ОТКРОЙ ВКЛАДКУ «5» (ИТОГОВЫЕ) И КЛИКНИ ПО КЛАССАМ (10, 11)"
        }
        return capturedToken
            ? "ТОКЕН ПОЛУЧЕН · ЗАГРУЖАЮ ДНЕВНИК..."
            : "ВОЙДИ В КИАСУО ЧЕРЕЗ ГОСУСЛУГИ"
    }
}
