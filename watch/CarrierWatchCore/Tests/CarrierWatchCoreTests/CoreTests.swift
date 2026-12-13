import XCTest
@testable import CarrierWatchCore

final class EncodingTests: XCTestCase {
    func testBase64URLRoundTrip() {
        let data = Data([0xfb, 0xff, 0xbf, 0x00, 0x41])
        let encoded = Base64URL.encode(data)
        XCTAssertFalse(encoded.contains("+") || encoded.contains("/") || encoded.contains("="))
        XCTAssertEqual(Base64URL.decode(encoded), data)
    }

    func testPKCEChallengeMatchesRFC7636() {
        // RFC 7636, Appendix B.
        XCTAssertEqual(PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
                       "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        XCTAssertEqual(PKCE.randomString(bytes: 32).count, 43)
    }

    func testRFC2047() {
        XCTAssertEqual(RFC2047.decode("=?UTF-8?B?w6l0w6k=?="), "été")
        XCTAssertEqual(RFC2047.decode("=?iso-8859-1?Q?Caf=E9_cr=E8me?="), "Café crème")
        XCTAssertEqual(RFC2047.decode("Re: =?UTF-8?Q?caf=C3=A9?= tomorrow"), "Re: café tomorrow")
        // Whitespace between adjacent encoded words is dropped; a character
        // split across two words is rejoined.
        XCTAssertEqual(RFC2047.decode("=?UTF-8?B?w6k=?= =?UTF-8?B?dMOp?="), "été")
        XCTAssertEqual(RFC2047.decode("=?UTF-8?Q?=C3?= =?UTF-8?Q?=A9?="), "é")
        XCTAssertEqual(RFC2047.decode("Plain subject"), "Plain subject")
    }

    func testAddresses() {
        XCTAssertEqual(AddressParser.parse("Ada Lovelace <ada@example.com>"), Address(name: "Ada Lovelace", email: "ada@example.com"))
        XCTAssertEqual(AddressParser.parse("\"Lovelace, Ada\" <ada@example.com>"), Address(name: "Lovelace, Ada", email: "ada@example.com"))
        XCTAssertEqual(AddressParser.parse("ada@example.com"), Address(email: "ada@example.com"))
        XCTAssertNil(AddressParser.parse("undisclosed-recipients:;"))
        let list = AddressParser.parseList("\"Lovelace, Ada\" <ada@example.com>, bob@example.com, Cy <cy@example.com>")
        XCTAssertEqual(list.map(\.email), ["ada@example.com", "bob@example.com", "cy@example.com"])
    }

    func testCharsetParameter() {
        XCTAssertEqual(Charset.parameter(in: "text/plain; charset=\"ISO-8859-1\"; format=flowed"), "ISO-8859-1")
        XCTAssertEqual(Charset.parameter(in: "text/html;charset=utf-8"), "utf-8")
        XCTAssertNil(Charset.parameter(in: "text/plain"))
        XCTAssertEqual(Charset.string(from: Data([0x43, 0x61, 0x66, 0xE9]), charset: "iso-8859-1"), "Café")
    }
}

final class TextTests: XCTestCase {
    func testHTMLToText() {
        let html = """
        <html><head><style>p { color: red }</style><title>x</title></head>
        <body><p>Hi&nbsp;there,</p><div>See <a href="https://example.com">this</a> &amp; that.<br>Thanks&#8212;Ada &#x1F44D;</div>
        <ul><li>one</li><li>two</li></ul><!-- hidden --></body></html>
        """
        XCTAssertEqual(HTMLText.plain(html), "Hi there,\nSee this & that.\nThanks—Ada 👍\n• one\n• two")
    }

    func testEntitiesInSnippets() {
        XCTAssertEqual(HTMLText.decodeEntities("It&#39;s &quot;fine&quot; &lt;3 &unknown;"), "It's \"fine\" <3 &unknown;")
    }

    func testQuotedHistoryIsHidden() {
        let text = """
        Sounds good, see you then.

        On Mon, Dec 1, 2026 at 9:00 AM Ada <ada@example.com> wrote:
        > Lunch tomorrow?
        """
        XCTAssertEqual(QuotedText.stripped(text), "Sounds good, see you then.")

        let wrapped = "Yes!\n\nOn Mon, Dec 1, 2026 at 9:00 AM Ada Lovelace <ada@example.com>\nwrote:\n> Lunch?"
        XCTAssertEqual(QuotedText.stripped(wrapped), "Yes!")

        XCTAssertEqual(QuotedText.stripped("Done.\n\n-----Original Message-----\nFrom: x"), "Done.")
        XCTAssertEqual(QuotedText.stripped("Agreed\n> earlier\n> more"), "Agreed")
        // A message that is all quote stays as it is rather than going blank.
        XCTAssertEqual(QuotedText.stripped("> only a quote"), "> only a quote")
    }
}

final class GmailTests: XCTestCase {
    static func b64(_ s: String) -> String { Base64URL.encode(Data(s.utf8)) }

    static let threadJSON = """
    {
      "id": "t1",
      "messages": [
        {
          "id": "m1", "threadId": "t1", "labelIds": ["INBOX"], "internalDate": "1765000000000",
          "snippet": "Lunch tomorrow?",
          "payload": {
            "mimeType": "multipart/alternative",
            "headers": [
              {"name": "From", "value": "=?UTF-8?Q?Ad=C3=A1?= <ada@example.com>"},
              {"name": "To", "value": "me@example.com"},
              {"name": "Subject", "value": "Lunch"},
              {"name": "Message-ID", "value": "<m1@example.com>"}
            ],
            "parts": [
              {"mimeType": "text/plain", "headers": [{"name": "Content-Type", "value": "text/plain; charset=UTF-8"}], "body": {"data": "\(b64("Lunch tomorrow?\r\n"))"}},
              {"mimeType": "text/html", "body": {"data": "\(b64("<p>Lunch <b>tomorrow</b>?</p>"))"}}
            ]
          }
        },
        {
          "id": "m2", "threadId": "t1", "labelIds": ["SENT"], "internalDate": "1765000100000",
          "snippet": "Sure",
          "payload": {
            "mimeType": "text/plain",
            "headers": [
              {"name": "From", "value": "Me <me@example.com>"},
              {"name": "To", "value": "ada@example.com"},
              {"name": "Subject", "value": "Re: Lunch"},
              {"name": "Message-ID", "value": "<m2@example.com>"},
              {"name": "References", "value": "<m1@example.com>"}
            ],
            "body": {"data": "\(b64("Sure"))"}
          }
        },
        {
          "id": "m3", "threadId": "t1", "labelIds": ["INBOX", "UNREAD"], "internalDate": "1765000200000",
          "snippet": "Great, noon at the usual place &amp; don&#39;t be late",
          "payload": {
            "mimeType": "multipart/mixed",
            "headers": [
              {"name": "From", "value": "Ada <ada@example.com>"},
              {"name": "Reply-To", "value": "Ada Home <ada@home.example>"},
              {"name": "To", "value": "me@example.com"},
              {"name": "Subject", "value": "Re: Lunch"},
              {"name": "Message-ID", "value": "<m3@example.com>"},
              {"name": "References", "value": "<m1@example.com> <m2@example.com>"}
            ],
            "parts": [
              {"mimeType": "text/html", "body": {"data": "\(b64("<div>Great, noon.</div><div>On Mon Ada wrote:</div>"))"}},
              {"mimeType": "application/pdf", "filename": "menu.pdf", "body": {"attachmentId": "a1", "size": 10}}
            ]
          }
        },
        {
          "id": "d1", "threadId": "t1", "labelIds": ["DRAFT"], "internalDate": "1765000300000",
          "payload": {"mimeType": "text/plain", "headers": [{"name": "From", "value": "me@example.com"}], "body": {"data": "\(b64("draft"))"}}
        }
      ]
    }
    """

    func decodeThread() throws -> GmailThread {
        try JSONDecoder().decode(GmailThread.self, from: Data(Self.threadJSON.utf8))
    }

    func testThreadParsing() throws {
        let thread = GmailParser.thread(try decodeThread(), account: "me@example.com")
        XCTAssertEqual(thread.subject, "Lunch")
        XCTAssertEqual(thread.messages.map(\.id), ["m1", "m2", "m3"], "drafts are left out")
        XCTAssertEqual(thread.messages[0].from, Address(name: "Adá", email: "ada@example.com"))
        XCTAssertEqual(thread.messages[0].text, "Lunch tomorrow?", "text/plain is preferred over HTML")
        XCTAssertEqual(thread.messages[2].text, "Great, noon.\nOn Mon Ada wrote:", "HTML-only mail becomes text")
        XCTAssertTrue(thread.messages[2].unread)
    }

    func testSummary() throws {
        let s = GmailParser.summary(try decodeThread(), account: "me@example.com", myAddresses: ["me@example.com"])
        XCTAssertEqual(s.from.email, "ada@example.com")
        XCTAssertFalse(s.fromMe)
        XCTAssertTrue(s.unread)
        XCTAssertEqual(s.messageCount, 3)
        XCTAssertEqual(s.subject, "Lunch")
        XCTAssertEqual(s.snippet, "Great, noon at the usual place & don't be late")
        XCTAssertEqual(s.id, "me@example.com|t1")
    }

    func testReplyGoesToLatestOtherSenderAndHonoursReplyTo() throws {
        let thread = GmailParser.thread(try decodeThread(), account: "me@example.com")
        let draft = try XCTUnwrap(Reply.draft(thread: thread, account: Address(name: "Me", email: "me@example.com"), body: "On my way."))
        XCTAssertEqual(draft.to, [Address(name: "Ada Home", email: "ada@home.example")])
        XCTAssertEqual(draft.subject, "Re: Lunch")
        XCTAssertEqual(draft.inReplyTo, "<m3@example.com>")
        XCTAssertEqual(draft.references, "<m1@example.com> <m2@example.com> <m3@example.com>")
        XCTAssertEqual(draft.threadID, "t1")
    }

    func testReplyWhenOnlyIWrote() {
        let mine = MailMessage(id: "x", threadID: "t", from: Address(email: "me@example.com"),
                               to: [Address(email: "bob@example.com")], subject: "Re: Plan", messageID: "<x@e>")
        let thread = MailThread(account: "me@example.com", threadID: "t", subject: "Re: Plan", messages: [mine])
        let draft = Reply.draft(thread: thread, account: Address(email: "me@example.com"), body: "Any news?")
        XCTAssertEqual(draft?.to, [Address(email: "bob@example.com")])
        XCTAssertEqual(draft?.subject, "Re: Plan")
    }

    func testMIME() throws {
        let draft = ReplyDraft(from: Address(name: "Zoë Q", email: "me@example.com"),
                               to: [Address(name: "Lovelace, Ada", email: "ada@example.com")],
                               subject: "Re: Café", inReplyTo: "<m3@example.com>",
                               references: "<m1@example.com> <m3@example.com>", threadID: "t1",
                               body: "On my way 🚲\nSee you")
        let date = Date(timeIntervalSince1970: 1_765_000_000)
        let raw = MIMEBuilder.build(draft, date: date, messageID: "<id@example.com>")
        let (head, body) = try XCTUnwrap(raw.components(separatedBy: "\r\n\r\n").splitFirst())
        XCTAssertTrue(head.contains("From: =?UTF-8?B?Wm/DqyBR?= <me@example.com>"))
        XCTAssertTrue(head.contains("To: \"Lovelace, Ada\" <ada@example.com>"))
        XCTAssertTrue(head.contains("Subject: =?UTF-8?B?UmU6IENhZsOp?="))
        XCTAssertTrue(head.contains("Date: Sat, 06 Dec 2025 05:46:40 +0000"))
        XCTAssertTrue(head.contains("In-Reply-To: <m3@example.com>"))
        XCTAssertTrue(head.contains("References: <m1@example.com> <m3@example.com>"))
        XCTAssertTrue(head.contains("Content-Type: text/plain; charset=\"UTF-8\""))
        let decoded = String(data: try XCTUnwrap(Data(base64Encoded: body.replacingOccurrences(of: "\r\n", with: ""))), encoding: .utf8)
        XCTAssertEqual(decoded, "On my way 🚲\r\nSee you")
        // The decoder used for incoming mail reads our own header back.
        XCTAssertEqual(RFC2047.decode(MIMEBuilder.encodeHeader("Re: Café")), "Re: Café")
    }

    func testLongNonASCIISubjectIsFolded() {
        let subject = String(repeating: "Éclair ", count: 20)
        let encoded = MIMEBuilder.encodeHeader(subject)
        for line in encoded.components(separatedBy: "\r\n") { XCTAssertLessThanOrEqual(line.count, 76) }
        XCTAssertEqual(RFC2047.decode(encoded.replacingOccurrences(of: "\r\n", with: "")), subject)
    }
}

final class OAuthTests: XCTestCase {
    let oauth = GoogleOAuth(clientID: "123-abc.apps.googleusercontent.com")

    func testRedirect() {
        XCTAssertEqual(oauth.redirectScheme, "com.googleusercontent.apps.123-abc")
        XCTAssertEqual(oauth.redirectURI, "com.googleusercontent.apps.123-abc:/oauth2redirect")
        XCTAssertFalse(GoogleOAuth(clientID: "$(GOOGLE_CLIENT_ID)").isConfigured)
        XCTAssertFalse(GoogleOAuth(clientID: " ").isConfigured)
    }

    func testAuthorizationURL() throws {
        let url = oauth.authorizationURL(challenge: "ch", state: "st", prompt: "select_account")
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let q = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(q["client_id"], oauth.clientID)
        XCTAssertEqual(q["code_challenge_method"], "S256")
        XCTAssertEqual(q["access_type"], "offline")
        XCTAssertEqual(q["scope"], "openid email profile https://mail.google.com/")
        XCTAssertEqual(q["redirect_uri"], oauth.redirectURI)
    }

    func testCallback() throws {
        let ok = URL(string: "com.googleusercontent.apps.123-abc:/oauth2redirect?state=st&code=4%2F0abc")!
        XCTAssertEqual(try oauth.code(fromCallback: ok, expectedState: "st"), "4/0abc")
        XCTAssertThrowsError(try oauth.code(fromCallback: ok, expectedState: "other"))
        let denied = URL(string: "com.googleusercontent.apps.123-abc:/oauth2redirect?error=access_denied&state=st")!
        XCTAssertThrowsError(try oauth.code(fromCallback: denied, expectedState: "st")) { error in
            XCTAssertEqual(error as? MailError, .auth("Sign-in was cancelled or access wasn't granted."))
        }
    }

    func testIdentityFromIDToken() throws {
        let claims = Base64URL.encode(try JSONSerialization.data(withJSONObject: ["email": "Ada@Example.com", "name": "Ada"]))
        let id = try GoogleOAuth.identity(fromIDToken: "e30.\(claims).sig")
        XCTAssertEqual(id, Identity(email: "ada@example.com", name: "Ada"))
    }

    func testFormEncoding() {
        XCTAssertEqual(GoogleOAuth.formEncode(["b": "a/b c", "a": "x+y"]), "a=x%2By&b=a%2Fb%20c")
    }
}

private extension Array where Element == String {
    func splitFirst() -> (String, String)? {
        guard count >= 2 else { return nil }
        return (self[0], self[1...].joined(separator: "\r\n\r\n"))
    }
}
