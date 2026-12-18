import Foundation
import JavaScriptCore
import Testing
@testable import OpenfortSwift

private func runSecureStorage(
    locationOrigin: String,
    configuredOrigin: String? = nil,
    eventOrigin: String,
    sameWindowSource: Bool,
    payload: String = "{ id: '1', event: 'app:secure-storage:get', data: { key: 'k' } }"
) throws -> [[String: Any]] {
    let scriptURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/OpenfortSwift/Resources/securestorage.js")
    let script = try String(contentsOf: scriptURL, encoding: .utf8)
    let context = try #require(JSContext())
    var exception: String?
    context.exceptionHandler = { _, value in exception = value?.toString() }
    let configuredOriginJS = configuredOrigin.map { OFConfig.jsStringLiteral($0) } ?? "undefined"
    context.evaluateScript("""
    var window = this;
    window.location = { origin: \(OFConfig.jsStringLiteral(locationOrigin)) };
    window.__ofAllowedOrigin = \(configuredOriginJS);
    var listeners = [];
    window.addEventListener = function(type, fn) { if (type === 'message') listeners.push(fn); };
    var forwarded = [];
    window.webkit = { messageHandlers: { secureHandler: { postMessage: function(m) { forwarded.push(m); } } } };
    """)
    context.evaluateScript(script)
    context.evaluateScript("""
    var otherWindow = {};
    var evt = {
        origin: \(OFConfig.jsStringLiteral(eventOrigin)),
        source: \(sameWindowSource ? "window" : "otherWindow"),
        data: \(payload)
    };
    listeners.forEach(function(fn) { fn(evt); });
    """)
    #expect(exception == nil)
    let raw = try #require(context.objectForKeyedSubscript("forwarded").toArray())
    return raw.compactMap { $0 as? [String: Any] }
}

@Test
func secureStorageRejectsUntrustedCrossOriginMessages() throws {
    let forwarded = try runSecureStorage(
        locationOrigin: "null",
        eventOrigin: "https://evil.example",
        sameWindowSource: false
    )
    #expect(forwarded.isEmpty)
}

@Test
func secureStorageRejectsSandboxedCrossWindowNullOrigin() throws {
    let forwarded = try runSecureStorage(
        locationOrigin: "null",
        eventOrigin: "null",
        sameWindowSource: false
    )
    #expect(forwarded.isEmpty)
}

@Test
func secureStorageAcceptsSameWindowMessages() throws {
    let fileOriginForwarded = try runSecureStorage(
        locationOrigin: "null",
        eventOrigin: "null",
        sameWindowSource: true
    )
    #expect(fileOriginForwarded.count == 1)

    let iframeSameWindowForwarded = try runSecureStorage(
        locationOrigin: "https://embed.openfort.io",
        eventOrigin: "https://embed.openfort.io",
        sameWindowSource: true
    )
    #expect(iframeSameWindowForwarded.count == 1)
}

@Test
func secureStorageAcceptsTrustedAndConfiguredIframeOrigins() throws {
    let defaultOriginForwarded = try runSecureStorage(
        locationOrigin: "null",
        eventOrigin: "https://embed.openfort.io",
        sameWindowSource: false
    )
    #expect(defaultOriginForwarded.count == 1)

    let configuredOriginForwarded = try runSecureStorage(
        locationOrigin: "null",
        configuredOrigin: "https://custom.openfort.dev:8443",
        eventOrigin: "https://custom.openfort.dev:8443",
        sameWindowSource: false
    )
    #expect(configuredOriginForwarded.count == 1)
}

@Test
func configEscapesStringLiteralsAndExtractsIframeOrigin() throws {
    let config = OFConfig(
        backendUrl: "https://api.example/v1",
        iframeUrl: "https://custom.openfort.dev:8443/embed?foo=1",
        openfortPublishableKey: "pk_test_'alert(1)'",
        shieldPublishableKey: "shield_key",
        shieldUrl: nil,
        debug: false
    )
    let script = OFConfig.openfortSyncScript(config: config, provider: "google")
    #expect(OFConfig.originString(from: config.iframeUrl) == "https://custom.openfort.dev:8443")
    #expect(OFConfig.originString(from: "javascript:alert(1)") == nil)

    let context = try #require(JSContext())
    var exception: String?
    context.exceptionHandler = { _, value in exception = value?.toString() }
    context.evaluateScript("""
    var window = this;
    function KeychainStorage() {}
    function Openfort(opts) { this.opts = opts; }
    """)
    context.evaluateScript(script)
    #expect(exception == nil)
    #expect(context.objectForKeyedSubscript("__ofAllowedOrigin").toString() == "https://custom.openfort.dev:8443")
    let opts = try #require(context.evaluateScript("window.openfort.opts").toDictionary())
    let base = try #require(opts["baseConfiguration"] as? [String: Any])
    let overrides = try #require(opts["overrides"] as? [String: Any])
    #expect(base["publishableKey"] as? String == "pk_test_'alert(1)'")
    #expect(overrides["iframeUrl"] as? String == "https://custom.openfort.dev:8443/embed?foo=1")
}

@Test
func compiledSecureStorageScriptMatchesResourceFile() throws {
    let scriptURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/OpenfortSwift/Resources/securestorage.js")
    let fileContent = try String(contentsOf: scriptURL, encoding: .utf8)
    #expect(OFSecureStorageScript.source.trimmingCharacters(in: .whitespacesAndNewlines) == fileContent.trimmingCharacters(in: .whitespacesAndNewlines))
}
