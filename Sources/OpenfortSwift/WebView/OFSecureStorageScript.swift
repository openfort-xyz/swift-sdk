import Foundation

internal enum OFSecureStorageScript {
    // Compiled-in mirror of Resources/securestorage.js (verified identical by OFSecureStorageOriginTests)
    // so WKUserScript injects only statically known, signed-binary code into all frames.
    static let source = #"""
window.shouldUseAppBackedStorage = true;

// --- Secure Storage Bridge (JS <-> Swift) -----------------------------------

(function () {
  const HANDLER_NAME = 'secureHandler';

  function isSwiftAvailable() {
    try {
      return !!(window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[HANDLER_NAME]);
    } catch {
      return false;
    }
  }

  function postToSwift(message) {
    if (!isSwiftAvailable()) {
      throw new Error('Swift message handler is not available');
    }
    window.webkit.messageHandlers[HANDLER_NAME].postMessage(message);
  }

  // Forward a message to Swift (fire-and-forget)
  function forwardToSwift(message) {
    const toSwift = { ...message };
    postToSwift(toSwift);
  }

  function isSecureStorageEvent(evtName) {
    return (
      typeof evtName === 'string' &&
      (evtName === 'app:secure-storage:get' ||
        evtName === 'app:secure-storage:set' ||
        evtName === 'app:secure-storage:remove' ||
        evtName === 'app:secure-storage:flush')
    );
  }

  const ALLOWED_ORIGINS = [
    'https://embed.openfort.io',
    'https://iframe.openfort.xyz',
    'https://embed.openfort.xyz',
  ];

  // Listen for requests from the Openfort lib (posted via window.postMessage)
  window.addEventListener(
    'message',
    (evt) => {
      if (!evt) return;
      const configuredOrigin =
        typeof window.__ofAllowedOrigin === 'string' && window.__ofAllowedOrigin.length > 0
          ? window.__ofAllowedOrigin
          : null;
      const isSameWindow = evt.source === window && evt.origin === window.location.origin;
      const isAllowedIframeOrigin =
        evt.origin !== 'null' &&
        (ALLOWED_ORIGINS.includes(evt.origin) ||
          (configuredOrigin !== null && evt.origin === configuredOrigin));
      if (!isSameWindow && !isAllowedIframeOrigin) {
        return;
      }

      const raw = evt.data;
        const msg =
          typeof raw === 'string'
            ? (() => {
                try {
                  return JSON.parse(raw);
                } catch {
                  return null;
                }
              })()
            : raw;
        if (!msg) return;

        const { event, data } = msg;

        // Ignore responses coming back from Swift/SDK (they include a success flag)
        if (data && typeof data === 'object' && Object.prototype.hasOwnProperty.call(data, 'success')) {
          return;
        }

        if (!msg.id) {
          return;
        }

        // Only handle secure storage events
        if (!isSecureStorageEvent(event)) return;

        // ✅ Only forward genuine requests to Swift
        try {
          forwardToSwift(msg);
        } catch (error) {
          console.warn('Failed to forward to Swift', error);
        }
      },
      true // capture
    );
})();
"""#
}
