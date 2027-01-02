import Foundation

@main struct BusinessMediaChecks {
    static func main() throws {
        let url = try BusinessMedia.validatedTikTokURL("https://www.tiktok.com/@test/video/123456789?tracking=removed#fragment")
        precondition(url.absoluteString == "https://www.tiktok.com/@test/video/123456789")
        precondition((try? BusinessMedia.validatedTikTokURL("https://vm.tiktok.com/Z123abc/")) != nil)
        precondition((try? BusinessMedia.validatedTikTokURL("https://vt.tiktok.com/Z123abc/")) != nil)
        precondition((try? BusinessMedia.validatedTikTokURL("https://www.tiktok.com/t/Z123abc/")) != nil)

        let bad = [
            "http://www.tiktok.com/@test/video/123456789",
            "https://www.tiktok.com.evil.example/@test/video/123456789",
            "https://evil.example/?url=https://www.tiktok.com/@test/video/123456789",
            "https://www.tiktok.com@evil.example/@test/video/123456789",
            "https://user@www.tiktok.com/@test/video/123456789",
            "https://www.tiktok.com:8443/@test/video/123456789",
            "https://www.tiktok.com/@test",
            "https://www.tiktok.com/login",
            "file:///tmp/test.mov",
            "https://www.tiktok.com/@test/video/not-an-id"
        ]
        for item in bad {
            precondition((try? BusinessMedia.validatedTikTokURL(item)) == nil, item)
        }

        let caption = "Test caption, non una trascrizione"
        let payload = try JSONSerialization.data(withJSONObject: [
            "provider_name": "TikTok", "type": "video", "title": caption,
            "author_name": "test_author", "html": "<iframe>never loaded</iframe>"
        ])
        let result = try BusinessMedia.decodeTikTokMetadata(payload, source: url)
        precondition(result.caption == caption)
        precondition(result.author == "test_author")
        precondition(result.canonicalURL == url.absoluteString)

        // Current official endpoint can return only an embed iframe without
        // text. It cannot truthfully support a caption/video-content analysis.
        let iframeOnly = try JSONSerialization.data(withJSONObject: [
            "provider_name": "TikTok", "type": "video", "html": "<iframe>only</iframe>"
        ])
        precondition((try? BusinessMedia.decodeTikTokMetadata(iframeOnly, source: url)) == nil)

        let wrongProvider = try JSONSerialization.data(withJSONObject: [
            "provider_name": "Test", "type": "video", "title": caption
        ])
        precondition((try? BusinessMedia.decodeTikTokMetadata(wrongProvider, source: url)) == nil)
        let long = try JSONSerialization.data(withJSONObject: [
            "provider_name": "TikTok", "type": "video",
            "title": String(repeating: "a", count: 3000), "author_name": "A"
        ])
        let bounded = try BusinessMedia.decodeTikTokMetadata(long, source: url)
        precondition(bounded.caption.count == 1800)
        let page=try BusinessMedia.decodePublicPage("<html><head><meta property=\"og:description\" content=\"Vendita di accessori &amp; abbigliamento\"></head></html>",source:url)
        precondition(page.caption=="Vendita di accessori & abbigliamento")
        precondition((try? BusinessMedia.decodePublicPage("<meta property=\"og:description\" content=\"Log in to TikTok to continue\">",source:url))==nil)
        let frameResponse=Data(#"{"frames":[{"index":2,"description":"Grafico con due barre"},{"index":1,"description":"Schermata prodotto"}]}"#.utf8)
        let descriptions=try ForgePersonalAI.decodeBusinessFrameDescriptions(frameResponse,timestamps:["00:02","00:07"])
        precondition(descriptions=="[00:02] Schermata prodotto\n[00:07] Grafico con due barre")
        let duplicate=Data(#"{"frames":[{"index":1,"description":"a"},{"index":1,"description":"b"}]}"#.utf8)
        precondition((try? ForgePersonalAI.decodeBusinessFrameDescriptions(duplicate,timestamps:["00:02","00:07"])) == nil)
        precondition((try? ForgePersonalAI.decodeBusinessFrameDescriptions(frameResponse,timestamps:["00:02"])) == nil)
        print("BusinessMedia Foundation validation checks passed")
    }
}
