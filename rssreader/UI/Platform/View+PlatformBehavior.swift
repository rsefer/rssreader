import SwiftUI

extension View {
    /// For credentials, URLs, and other values the system should never "fix": no autocorrection
    /// and no automatic capitalization. `isURL` also selects the URL keyboard on iOS.
    func plainTextInput(isURL: Bool = false) -> some View {
        autocorrectionDisabled()
        #if os(iOS)
        .textInputAutocapitalization(.never)
        .keyboardType(isURL ? .URL : .default)
        #endif
    }

    @ViewBuilder
    func platformSettingsPresentation<Content: View>(
        horizontalSizeClass: UserInterfaceSizeClass?,
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            self.fullScreenCover(isPresented: isPresented, content: content)
        } else {
            self.sheet(isPresented: isPresented, content: content)
        }
        #else
        self.sheet(isPresented: isPresented, content: content)
        #endif
    }

    @ViewBuilder
    func platformMainKeyboardHandlers(
        canGoPrevious: Bool,
        canGoNext: Bool,
        isTextFieldFocused: @escaping () -> Bool,
        selectPrevious: @escaping () -> Void,
        selectNext: @escaping () -> Void
    ) -> some View {
        #if os(macOS)
        self
            .onKeyPress("j") {
                guard canGoNext else { return .ignored }
                guard !isTextFieldFocused() else { return .ignored }
                selectNext()
                return .handled
            }
            .onKeyPress("k") {
                guard canGoPrevious else { return .ignored }
                guard !isTextFieldFocused() else { return .ignored }
                selectPrevious()
                return .handled
            }
            .onKeyPress(.downArrow) {
                guard canGoNext, !isTextFieldFocused() else { return .ignored }
                selectNext()
                return .handled
            }
            .onKeyPress(.upArrow) {
                guard canGoPrevious, !isTextFieldFocused() else { return .ignored }
                selectPrevious()
                return .handled
            }
        #else
        self
        #endif
    }

    @ViewBuilder
    func platformOpenSelectedItemShortcut(url: URL?, openURL: @escaping (URL) -> Void) -> some View {
        self.background {
            #if os(macOS)
            if let url {
                Button("Open Selected Item") { openURL(url) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .hidden()
            }
            #endif
        }
    }

    /// The iPhone and iPad feed list: plain rows on the canvas, split by hairlines. (The Mac draws its own rows, see `FeedView`.)
    func platformFeedListStyle() -> some View {
        self.listStyle(.plain)
            .scrollContentBackground(.hidden)
            .listRowSeparatorTint(Theme.divider)
            .background(Theme.canvas)
    }
}

extension ToolbarItemPlacement {
    /// `.topBarLeading` on iOS, `.navigation` on macOS.
    static var platformLeading: ToolbarItemPlacement {
        #if os(iOS)
        return .topBarLeading
        #else
        return .navigation
        #endif
    }
}

@ViewBuilder
func platformFeedEmptyState(
    isLoading: Bool,
    isRefreshing: Bool,
    errorMessage: String?,
    retry: @escaping () -> Void,
    sync: @escaping () async -> Void
) -> some View {
    #if os(iOS)
    GeometryReader { proxy in
        ScrollView {
            FeedEmptyStateView(
                isLoading: isLoading,
                isRefreshing: isRefreshing,
                errorMessage: errorMessage,
                retry: retry
            )
            .frame(maxWidth: .infinity)
            .frame(minHeight: proxy.size.height)
        }
        .refreshable {
            await sync()
        }
    }
    #else
    FeedEmptyStateView(
        isLoading: isLoading,
        isRefreshing: isRefreshing,
        errorMessage: errorMessage,
        retry: retry
    )
    #endif
}
