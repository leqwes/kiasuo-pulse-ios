import SwiftUI
import UIKit
import WebKit

struct HarvestedWebSession {
    var bearerToken: String?
    var refreshToken: String?
    var refreshEndpoint: String?
    var cookies: [HTTPCookie]
    var storageTokens: [String: String]
    var storageKeyNames: [String]
    var finalDomain: String
}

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

  function looksLikeJwt(s) {
    return typeof s === 'string' && s.split('.').length === 3 && s.length > 30;
  }

  function inspectUrl(url) {
    if (!url || typeof url !== 'string') return;
    if (url.indexOf('diaryapi.kiasuo.ru') === -1 && url.indexOf('/diary/') === -1 && url.indexOf('kiasuo.ru') === -1) return;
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
      if (looksLikeJwt(jwt)) {
        post({ type: 'token', value: jwt });
      }
    }
  }

  function inspectJsonPayload(obj, sourceUrl) {
    if (!obj || typeof obj !== 'object') return;
    try {
      var stack = [obj];
      var depth = 0;
      while (stack.length > 0 && depth < 50) {
        depth++;
        var cur = stack.pop();
        if (!cur || typeof cur !== 'object') continue;
        for (var k in cur) {
          if (!Object.prototype.hasOwnProperty.call(cur, k)) continue;
          var v = cur[k];
          var lk = String(k).toLowerCase();
          if (typeof v === 'string' && v.length > 12) {
            if ((lk === 'access_token' || lk === 'accesstoken' || lk === 'token' || lk === 'jwt') && looksLikeJwt(v)) {
              post({ type: 'token', value: v });
              if (sourceUrl && (sourceUrl.indexOf('refresh') !== -1 || sourceUrl.indexOf('token') !== -1 || sourceUrl.indexOf('auth') !== -1)) {
                post({ type: 'refreshEndpoint', value: sourceUrl });
              }
            } else if (lk === 'refresh_token' || lk === 'refreshtoken') {
              post({ type: 'refreshToken', value: v });
              if (sourceUrl) post({ type: 'refreshEndpoint', value: sourceUrl });
            }
          } else if (v && typeof v === 'object') {
            stack.push(v);
          }
        }
      }
    } catch (e) {}
  }

  var origOpen = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function(method, url) {
    this.__kpUrl = String(url || '');
    inspectUrl(this.__kpUrl);
    return origOpen.apply(this, arguments);
  };

  var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
  XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
    if (name && String(name).toLowerCase() === 'authorization') {
      inspectAuth(String(value || ''));
    }
    return origSetHeader.apply(this, arguments);
  };

  var origSend = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.send = function() {
    var xhr = this;
    xhr.addEventListener('load', function() {
      try {
        var u = xhr.__kpUrl || '';
        if (u.indexOf('kiasuo.ru') === -1 && u.indexOf('/diary/') === -1 && u.indexOf('auth') === -1 && u.indexOf('token') === -1) return;
        var authHdr = xhr.getResponseHeader && xhr.getResponseHeader('Authorization');
        if (authHdr) inspectAuth(authHdr);
        var ct = (xhr.getResponseHeader && xhr.getResponseHeader('Content-Type')) || '';
        if (ct.indexOf('json') !== -1 && xhr.responseText && xhr.responseText.length < 200000) {
          inspectJsonPayload(JSON.parse(xhr.responseText), u);
        }
      } catch (e) {}
    });
    return origSend.apply(this, arguments);
  };

  if (window.fetch) {
    var origFetch = window.fetch;
    window.fetch = function(input, init) {
      var url = '';
      try {
        url = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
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
      return origFetch.apply(this, arguments).then(function(resp) {
        try {
          if (url.indexOf('kiasuo.ru') !== -1 || url.indexOf('/diary/') !== -1 || url.indexOf('auth') !== -1 || url.indexOf('token') !== -1) {
            var ah = resp.headers && resp.headers.get('authorization');
            if (ah) inspectAuth(ah);
            var ct = (resp.headers && resp.headers.get('content-type')) || '';
            if (ct.indexOf('json') !== -1) {
              resp.clone().json().then(function(data) {
                inspectJsonPayload(data, url);
              }).catch(function() {});
            }
          }
        } catch (e) {}
        return resp;
      });
    };
  }
})();
"""

private let kiasuoStorageHarvestJS = """
(function() {
  var keys = [];
  var tokens = {};
  var bearer = '';
  var refresh = '';

  function looksLikeJwt(s) {
    return typeof s === 'string' && s.split('.').length === 3 && s.length > 30;
  }

  function scanValue(k, raw) {
    if (typeof raw !== 'string' || !raw) return;
    var lk = k.toLowerCase();
    var trimmed = raw.trim();
    if (trimmed.toLowerCase().indexOf('bearer ') === 0) {
      trimmed = trimmed.slice(7).trim();
    }
    if (looksLikeJwt(trimmed)) {
      if (lk.indexOf('refresh') !== -1) {
        if (!refresh) refresh = trimmed;
      } else {
        if (!bearer) bearer = trimmed;
      }
      tokens[k] = trimmed;
    } else if (lk.indexOf('refresh') !== -1 && trimmed.length > 8 && trimmed.length < 4096) {
      if (!refresh) refresh = trimmed;
      tokens[k] = trimmed;
    } else if ((lk.indexOf('token') !== -1 || lk.indexOf('auth') !== -1 || lk.indexOf('jwt') !== -1 || lk.indexOf('session') !== -1 || lk.indexOf('oidc') !== -1 || lk.indexOf('user') !== -1) && trimmed.length < 8192) {
      tokens[k] = trimmed;
    }

    if ((trimmed[0] === '{' || trimmed[0] === '[') && trimmed.length < 16384) {
      try {
        var parsed = JSON.parse(trimmed);
        var stack = [parsed];
        var guard = 0;
        while (stack.length > 0 && guard < 40) {
          guard++;
          var cur = stack.pop();
          if (!cur || typeof cur !== 'object') continue;
          for (var prop in cur) {
            if (!Object.prototype.hasOwnProperty.call(cur, prop)) continue;
            var val = cur[prop];
            var lp = String(prop).toLowerCase();
            if (typeof val === 'string' && val.length > 8) {
              if ((lp === 'access_token' || lp === 'accesstoken' || lp === 'token' || lp === 'jwt') && looksLikeJwt(val)) {
                if (!bearer) bearer = val;
                tokens[k + '.' + prop] = val;
              } else if (lp === 'refresh_token' || lp === 'refreshtoken') {
                if (!refresh) refresh = val;
                tokens[k + '.' + prop] = val;
              }
            } else if (val && typeof val === 'object') {
              stack.push(val);
            }
          }
        }
      } catch (e) {}
    }
  }

  function scanStorage(storage, prefix) {
    try {
      if (!storage) return;
      for (var i = 0; i < storage.length; i++) {
        var k = storage.key(i);
        if (!k) continue;
        keys.push(prefix + ':' + k);
        scanValue(prefix + ':' + k, storage.getItem(k));
      }
    } catch (e) {}
  }

  scanStorage(window.localStorage, 'ls');
  scanStorage(window.sessionStorage, 'ss');

  return JSON.stringify({
    keys: keys,
    tokens: tokens,
    bearer: bearer,
    refresh: refresh,
    host: window.location ? (window.location.host || '') : ''
  });
})();
"""

enum KiasuoWebHarvester {
    @MainActor
    static func harvest(
        from webView: WKWebView,
        capturedToken: String? = nil,
        capturedRefreshToken: String? = nil,
        capturedRefreshEndpoint: String? = nil
    ) async -> HarvestedWebSession {
        let allCookies: [HTTPCookie] = await withCheckedContinuation { cont in
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                cont.resume(returning: cookies)
            }
        }
        let relevantCookies = allCookies.filter { KiasuoSessionClient.isRelevantAuthDomain($0.domain) }

        var storageKeys: [String] = []
        var storageTokens: [String: String] = [:]
        var storageBearer: String? = nil
        var storageRefresh: String? = nil
        var host = webView.url?.host ?? ""

        if let rawResult = (try? await webView.evaluateJavaScript(kiasuoStorageHarvestJS)) as? String,
           let data = rawResult.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let ks = obj["keys"] as? [String] { storageKeys = ks }
            if let toks = obj["tokens"] as? [String: String] { storageTokens = toks }
            if let b = obj["bearer"] as? String, !b.isEmpty { storageBearer = b }
            if let r = obj["refresh"] as? String, !r.isEmpty { storageRefresh = r }
            if let h = obj["host"] as? String, !h.isEmpty { host = h }
        }

        let finalBearer = (capturedToken?.isEmpty == false) ? capturedToken : storageBearer
        let finalRefresh = (capturedRefreshToken?.isEmpty == false) ? capturedRefreshToken : storageRefresh

        return HarvestedWebSession(
            bearerToken: finalBearer,
            refreshToken: finalRefresh,
            refreshEndpoint: capturedRefreshEndpoint,
            cookies: relevantCookies,
            storageTokens: storageTokens,
            storageKeyNames: storageKeys,
            finalDomain: host
        )
    }

    @MainActor
    static func mirrorCookiesToWebKit(_ cookies: [HTTPCookie]) {
        let store = WKWebsiteDataStore.default().httpCookieStore
        for c in cookies where KiasuoSessionClient.isRelevantAuthDomain(c.domain) {
            store.setCookie(c)
        }
    }
}

struct KiasuoWebViewRepresentable: UIViewRepresentable {
    let url: URL
    let reloadToken: Int
    let isSilentMode: Bool
    let onCaptured: (_ type: String, _ value: String) -> Void
    let onHarvested: ((HarvestedWebSession) -> Void)?
    let onRedirectedToGosuslugi: ((String) -> Void)?
    let onNetworkError: ((Error) -> Void)?

    init(
        url: URL,
        reloadToken: Int,
        isSilentMode: Bool = false,
        onCaptured: @escaping (_ type: String, _ value: String) -> Void,
        onHarvested: ((HarvestedWebSession) -> Void)? = nil,
        onRedirectedToGosuslugi: ((String) -> Void)? = nil,
        onNetworkError: ((Error) -> Void)? = nil
    ) {
        self.url = url
        self.reloadToken = reloadToken
        self.isSilentMode = isSilentMode
        self.onCaptured = onCaptured
        self.onHarvested = onHarvested
        self.onRedirectedToGosuslugi = onRedirectedToGosuslugi
        self.onNetworkError = onNetworkError
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isSilentMode: isSilentMode,
            onCaptured: onCaptured,
            onHarvested: onHarvested,
            onRedirectedToGosuslugi: onRedirectedToGosuslugi,
            onNetworkError: onNetworkError
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        let script = WKUserScript(source: kiasuoInterceptorJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        contentController.addUserScript(script)
        contentController.add(context.coordinator, name: "kiasuoBridge")

        let config = WKWebViewConfiguration()
        // CRITICAL: Always use .default() persistent data store so Safari/WebKit session survives across launches
        config.websiteDataStore = .default()
        config.userContentController = contentController
        config.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = KiasuoAuthConfig.mobileSafariUserAgent
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 5/255, green: 5/255, blue: 7/255, alpha: 1)
        context.coordinator.webView = webView
        context.coordinator.lastReloadToken = reloadToken

        var req = URLRequest(url: url)
        req.setValue(KiasuoAuthConfig.mobileSafariUserAgent, forHTTPHeaderField: "User-Agent")
        webView.load(req)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.webView = webView
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            context.coordinator.resetForReload()
            var req = URLRequest(url: url)
            req.setValue(KiasuoAuthConfig.mobileSafariUserAgent, forHTTPHeaderField: "User-Agent")
            webView.load(req)
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.cancelPendingHarvest()
        uiView.navigationDelegate = nil
        uiView.stopLoading()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "kiasuoBridge")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let isSilentMode: Bool
        let onCaptured: (_ type: String, _ value: String) -> Void
        let onHarvested: ((HarvestedWebSession) -> Void)?
        let onRedirectedToGosuslugi: ((String) -> Void)?
        let onNetworkError: ((Error) -> Void)?

        weak var webView: WKWebView?
        var lastReloadToken: Int = 0
        private var capturedToken: String?
        private var capturedRefreshToken: String?
        private var capturedRefreshEndpoint: String?
        private var reportedEsia = false
        private var harvestTask: Task<Void, Never>?

        init(
            isSilentMode: Bool,
            onCaptured: @escaping (_ type: String, _ value: String) -> Void,
            onHarvested: ((HarvestedWebSession) -> Void)?,
            onRedirectedToGosuslugi: ((String) -> Void)?,
            onNetworkError: ((Error) -> Void)?
        ) {
            self.isSilentMode = isSilentMode
            self.onCaptured = onCaptured
            self.onHarvested = onHarvested
            self.onRedirectedToGosuslugi = onRedirectedToGosuslugi
            self.onNetworkError = onNetworkError
        }

        func resetForReload() {
            reportedEsia = false
            harvestTask?.cancel()
            harvestTask = nil
        }

        func cancelPendingHarvest() {
            harvestTask?.cancel()
            harvestTask = nil
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String,
                  let value = dict["value"] as? String,
                  !value.isEmpty else { return }

            DispatchQueue.main.async {
                switch type {
                case "token":
                    self.capturedToken = value
                    self.scheduleHarvest(delayMs: self.isSilentMode ? 650 : 1000)
                case "refreshToken":
                    self.capturedRefreshToken = value
                case "refreshEndpoint":
                    self.capturedRefreshEndpoint = value
                default:
                    break
                }
                self.onCaptured(type, value)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if let host = navigationAction.request.url?.host?.lowercased(),
               host.contains("esia.gosuslugi.ru") {
                if isSilentMode && !reportedEsia {
                    reportedEsia = true
                    cancelPendingHarvest()
                    DispatchQueue.main.async {
                        self.onRedirectedToGosuslugi?(host)
                    }
                    decisionHandler(.cancel)
                    return
                }
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let host = webView.url?.host?.lowercased() else { return }
            if host.contains("esia.gosuslugi.ru") {
                if !reportedEsia {
                    reportedEsia = true
                    cancelPendingHarvest()
                    DispatchQueue.main.async {
                        self.onRedirectedToGosuslugi?(host)
                    }
                }
                return
            }
            // If we landed cleanly on pwa.kiasuo.ru, harvest cookies + localStorage/sessionStorage after SPA boots
            if host.contains("pwa.kiasuo.ru") {
                scheduleHarvest(delayMs: isSilentMode ? 2200 : 1800)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleLoadError(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleLoadError(error)
        }

        private func handleLoadError(_ error: Error) {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
            if nsErr.domain == "WebKitErrorDomain" && nsErr.code == 102 { return }
            DispatchQueue.main.async {
                self.onNetworkError?(error)
            }
        }

        private func scheduleHarvest(delayMs: UInt64) {
            guard onHarvested != nil else { return }
            harvestTask?.cancel()
            harvestTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
                guard !Task.isCancelled, let self, let wv = self.webView else { return }
                let host = (wv.url?.host ?? "").lowercased()
                if host.contains("esia.gosuslugi.ru") {
                    if !self.reportedEsia {
                        self.reportedEsia = true
                        self.onRedirectedToGosuslugi?(host)
                    }
                    return
                }
                let harvested = await KiasuoWebHarvester.harvest(
                    from: wv,
                    capturedToken: self.capturedToken,
                    capturedRefreshToken: self.capturedRefreshToken,
                    capturedRefreshEndpoint: self.capturedRefreshEndpoint
                )
                self.onHarvested?(harvested)
            }
        }
    }
}

struct KiasuoAuthSheetView: View {
    @ObservedObject var store: KiasuoStore
    @Environment(\.dismiss) private var dismiss
    @State private var capturedToken = false
    @State private var loginCompleted = false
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
                        reloadToken: reloadCounter,
                        isSilentMode: false,
                        onCaptured: { type, value in
                            switch type {
                            case "studentId":
                                store.saveCredentials(token: store.bearerToken, studentId: value, periodId: nil)
                            case "periodId":
                                store.saveCredentials(token: store.bearerToken, studentId: nil, periodId: value)
                            case "finalId":
                                capturedFinalsCount += 1
                                store.handleCapturedFinalMarkId(value)
                            case "refreshToken":
                                KiasuoSessionClient.shared.updateRefreshHint(refreshToken: value)
                            case "refreshEndpoint":
                                KiasuoSessionClient.shared.updateRefreshHint(refreshEndpoint: value)
                            case "token":
                                store.saveCredentials(token: value)
                                if !isFinalsMode {
                                    capturedToken = true
                                }
                            default:
                                break
                            }
                        },
                        onHarvested: { harvest in
                            store.applyWebHarvest(harvest)
                            if !isFinalsMode && !loginCompleted && (capturedToken || (harvest.bearerToken?.isEmpty == false)) {
                                loginCompleted = true
                                Task {
                                    await store.syncAll(notifyNew: false, allowSilentRefresh: false)
                                    try? await Task.sleep(nanoseconds: 400_000_000)
                                    dismiss()
                                }
                            }
                        }
                    )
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
            ? "СЕССИЯ И КУКИ СОХРАНЕНЫ · ЗАГРУЖАЮ ДНЕВНИК..."
            : "ВОЙДИ В КИАСУО ЧЕРЕЗ ГОСУСЛУГИ"
    }
}
