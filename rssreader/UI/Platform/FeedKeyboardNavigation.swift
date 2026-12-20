#if os(macOS)
import AppKit
import SwiftUI
import WebKit

/// J/K and the up/down arrows step through the feed list, wherever focus happens to be in the window.
/// (`onKeyPress` needs a focused view, and the list's rows are clicked, never focused.) Typing in a field
/// is left alone, and the arrows are left to the article when its web view has focus, so it can scroll.
struct FeedKeyboardNavigation: NSViewRepresentable {
    let selectPrevious: () -> Void
    let selectNext: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.view = view
        context.coordinator.install()
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.selectPrevious = selectPrevious
        context.coordinator.selectNext = selectNext
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    final class Coordinator {
        weak var view: NSView?
        var selectPrevious: () -> Void = {}
        var selectNext: () -> Void = {}
        private var monitor: Any?

        func install() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) == true ? nil : event
            }
        }

        func uninstall() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let window = view?.window, event.window === window, window.isKeyWindow,
                  window.attachedSheet == nil,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                  !PlatformCapabilities.isTextInputFocused()
            else { return false }

            switch event.keyCode {
            case 38: // J
                selectNext()
            case 40: // K
                selectPrevious()
            case 125 where !isWebContentFocused(in: window): // down arrow
                selectNext()
            case 126 where !isWebContentFocused(in: window): // up arrow
                selectPrevious()
            default:
                return false
            }
            return true
        }

        private func isWebContentFocused(in window: NSWindow) -> Bool {
            var responder = window.firstResponder
            while let current = responder {
                if current is WKWebView { return true }
                responder = current.nextResponder
            }
            return false
        }
    }
}
#endif
