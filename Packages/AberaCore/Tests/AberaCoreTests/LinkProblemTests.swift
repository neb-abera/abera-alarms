import Foundation
import Testing

@testable import AberaCore

/// The iPhone pass of the 5e6aae7 build (17 Dec 2026): "https://x.test bad"
/// was refused with "The link must start with https://.", though it does.
/// Each way a link is refused names its own fault.
struct LinkProblemTests {
    static func problem(_ link: String) -> String? { RequestInput(title: "Buy", link: link).problem }

    @Test func a_link_with_a_space_says_so() {
        #expect(Self.problem("https://x.test bad") == "A link can't contain spaces.")
        #expect(Self.problem("https://x.test/a b") == "A link can't contain spaces.")
        #expect(Self.problem("https://x.test/a\tb") == "A link can't contain spaces.")
    }

    @Test func a_link_without_https_is_told_to_use_it() {
        #expect(Self.problem("http://example.com") == "The link must start with https://.")
        #expect(Self.problem("example.com") == "The link must start with https://.")
        #expect(Self.problem("javascript:alert(1)") == "The link must start with https://.")
    }

    @Test func https_with_no_site_says_the_site_is_missing() {
        #expect(Self.problem("https://") == "Add the site after https://, as in https://example.com.")
        #expect(Self.problem("https:example.com") == "Add the site after https://, as in https://example.com.")
    }

    @Test func a_link_that_does_not_parse_says_it_is_not_a_web_address() {
        #expect(Self.problem("https://exa<mple.com") == "That is not a full web address.")
    }

    @Test func a_good_link_goes() {
        #expect(Self.problem("https://example.com/item?id=1") == nil)
        #expect(Self.problem("  https://example.com  ") == nil)
    }
}
