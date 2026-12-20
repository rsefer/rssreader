import Foundation
import Testing
@testable import SDC_RSS

struct ReaderHTMLTests {
    @Test func readerPagesForbidScripts() {
        let html = ReaderContentExtractor.readerHTML(body: "<p>Hello</p>", sourceURL: URL(string: "https://news.example/a")!)

        #expect(html.contains("Content-Security-Policy"))
        #expect(html.contains("script-src 'none'"))
    }

    @Test func theSourceLinkIsEscaped() {
        let html = ReaderContentExtractor.readerHTML(body: "", sourceURL: URL(string: "https://news.example/a?x=1&y=2")!)

        #expect(html.contains("href=\"https://news.example/a?x=1&amp;y=2\""))
    }
}
