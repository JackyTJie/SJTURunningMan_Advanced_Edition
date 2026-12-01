//
//  RouteDesignView.swift
//  SJTURunningMan
//
//  Created by Jie Tang on 2026/7/8.
//

import SwiftUI
import WebKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

struct RouteDesignView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            RouteDesignWebView(
                onSaved: { dismiss() },
                onError: { message in errorMessage = message }
            )
            .navigationTitle("设计路线")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .alert("无法保存路线", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("确定", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
}

private final class RouteDesignWebCoordinator: NSObject, WKScriptMessageHandler {
    static let handlerName = "onSaveRoute"

    private let onSaved: () -> Void
    private let onError: (String) -> Void
    private var isSaving = false

    init(onSaved: @escaping () -> Void, onError: @escaping (String) -> Void) {
        self.onSaved = onSaved
        self.onError = onError
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.handlerName, !isSaving else { return }
        guard let body = message.body as? [String: Any],
              let rawName = body["name"] as? String,
              let pointsJSON = body["points"] as? String else {
            onError("路线数据格式无效")
            return
        }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            onError("请填写路线名称")
            return
        }
        let coords = parseBD09Points(pointsJSON)
        guard coords.count >= 2 else {
            onError("坐标点无效，至少需要 2 个点")
            return
        }

        isSaving = true
        if RouteManager.shared.saveCustomRoute(name: name, coordinates: coords) != nil {
            onSaved()
        } else {
            isSaving = false
            onError("写入路线文件失败，请重试")
        }
    }

    private func parseBD09Points(_ json: String) -> [Coord] {
        guard let data = json.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return list.compactMap { item in
            guard let lng = (item["lng"] as? NSNumber)?.doubleValue,
                  let lat = (item["lat"] as? NSNumber)?.doubleValue,
                  lng.isFinite, lat.isFinite,
                  abs(lng) <= 180.0, abs(lat) <= 90.0 else {
                return nil
            }
            return Coord(lon: lng, lat: lat)
        }
    }
}

private func loadRouteDesignHTML(into webView: WKWebView) {
    guard let url = Bundle.main.url(forResource: "route_design", withExtension: "html"),
          let html = try? String(contentsOf: url, encoding: .utf8) else {
        return
    }
    webView.loadHTMLString(html, baseURL: URL(string: "https://sjtu-runner.local/"))
}

#if canImport(UIKit)
private struct RouteDesignWebView: UIViewRepresentable {
    let onSaved: () -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> RouteDesignWebCoordinator {
        RouteDesignWebCoordinator(onSaved: onSaved, onError: onError)
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: RouteDesignWebCoordinator.handlerName)
        let config = WKWebViewConfiguration()
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.scrollView.bounces = false
        loadRouteDesignHTML(into: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: RouteDesignWebCoordinator) {
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: RouteDesignWebCoordinator.handlerName)
    }
}
#else
private struct RouteDesignWebView: NSViewRepresentable {
    let onSaved: () -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> RouteDesignWebCoordinator {
        RouteDesignWebCoordinator(onSaved: onSaved, onError: onError)
    }

    func makeNSView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: RouteDesignWebCoordinator.handlerName)
        let config = WKWebViewConfiguration()
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        loadRouteDesignHTML(into: webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {}

    static func dismantleNSView(_ webView: WKWebView, coordinator: RouteDesignWebCoordinator) {
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: RouteDesignWebCoordinator.handlerName)
    }
}
#endif
