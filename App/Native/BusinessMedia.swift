import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(AVFoundation) && canImport(Vision)
import AVFoundation
import Vision
import CoreGraphics
import ImageIO
#endif

/// Evidence of a *locally imported* video. OCR is sampled, not frame-by-frame.
/// audioAvailable describes the presence of the source audio track. An empty
/// transcript means speech could not be established, not proof of silence.
struct BusinessVideoEvidence: Equatable {
    let transcript: String
    let onScreenText: String
    let duration: Double
    let audioAvailable: Bool
    var visualEvidence: String = ""
    var visualSampleCount: Int? = nil
}

/// TikTok's public oEmbed metadata ONLY. It is not a video transcript, and
/// canonicalURL is the validated, tracking-free input URL (not a media URL).
struct BusinessLinkEvidence: Equatable {
    let canonicalURL: String
    let caption: String
    let author: String
}

enum BusinessMediaError: LocalizedError {
    case invalidLink, metadataUnavailable, invalidFile, fileTooLarge, invalidDuration
    case audioTooLarge, exportUnavailable, noReadableEvidence, unsupportedPlatform

    var errorDescription: String? {
        switch self {
        case .invalidLink: return "Inserisci il link HTTPS di un singolo video TikTok."
        case .metadataUnavailable:
            return "Non riesco a leggere questo video dai dati pubblici disponibili. Non ho inventato una valutazione."
        case .invalidFile: return "Seleziona un video locale leggibile, non un link o una cartella."
        case .fileTooLarge: return "Il video supera i 250 MB. Importa una copia più piccola."
        case .invalidDuration: return "Scegli un video di durata maggiore di zero e non superiore a 10 minuti."
        case .audioTooLarge: return "L'audio supera il limite di trascrizione. Prova con un video più breve."
        case .exportUnavailable: return "Non è stato possibile estrarre l'audio del video."
        case .noReadableEvidence: return "Non ho riconosciuto parlato o scritte nel video. Incolla anche una descrizione o una trascrizione."
        case .unsupportedPlatform: return "L'importazione video è disponibile su iPhone."
        }
    }
}

private final class BusinessMediaNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        // Never follow a redirect to login, third-party sites, or media URLs.
        completionHandler(nil)
    }
}

/// Follow normal public share redirects only, never login or media/CDN URLs.
private final class BusinessPublicPageRedirect: NSObject, URLSessionTaskDelegate {
    private var count=0
    func urlSession(_ session:URLSession,task:URLSessionTask,
                    willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,
                    completionHandler:@escaping(URLRequest?)->Void) {
        count += 1
        guard count<=5, let raw=request.url?.absoluteString,
              let url=try? BusinessMedia.validatedTikTokURL(raw) else {completionHandler(nil);return}
        var next=request;next.url=url
        completionHandler(next)
    }
}
enum BusinessMedia {
    static let maxVideoBytes = 250 * 1024 * 1024
    static let maxDuration: Double = 600
    // Groq's free transcription endpoint accepts files up to 25 MB; keep a
    // margin for multipart overhead and reject rather than retrying endlessly.
    static let maxAudioBytes = 24 * 1000 * 1000
    private static let maxMetadataBytes = 256 * 1024
    private static let officialHosts: Set<String> = [
        "tiktok.com", "www.tiktok.com", "m.tiktok.com",
        "vm.tiktok.com", "vt.tiktok.com"
    ]

    /// Reject arbitrary hosts and non-video links. Remove query/fragment so
    /// TikTok receives only the necessary public identity, not tracking data.
    static func validatedTikTokURL(_ text: String) throws -> URL {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, input.utf8.count <= 2048,
              let parsed = URLComponents(string: input),
              parsed.scheme?.lowercased() == "https",
              let host = parsed.host?.lowercased(), officialHosts.contains(host),
              parsed.user == nil, parsed.password == nil,
              parsed.port == nil || parsed.port == 443 else {
            throw BusinessMediaError.invalidLink
        }

        // Match only the standard full video URL, the official /t/ share
        // URL, or TikTok's official short-link subdomains.
        let path = parsed.path
        let full = path.range(of: "^/@[A-Za-z0-9_.-]+/video/[0-9]{5,30}/?$",
                              options: .regularExpression) != nil
        let short = path.range(of: "^/[A-Za-z0-9_-]{4,128}/?$",
                               options: .regularExpression) != nil
        let share = path.range(of: "^/t/[A-Za-z0-9_-]{4,128}/?$",
                               options: .regularExpression) != nil
        let isShortHost = host == "vm.tiktok.com" || host == "vt.tiktok.com"
        guard isShortHost ? short : (full || share) else {
            throw BusinessMediaError.invalidLink
        }
        var canonical = URLComponents()
        canonical.scheme = "https"
        canonical.host = host
        canonical.path = path
        guard let url = canonical.url else { throw BusinessMediaError.invalidLink }
        return url
    }

    private struct TikTokOEmbed: Decodable {
        let title: String?
        let author_name: String?
        let provider_name: String?
        let type: String?
        // The embed HTML, image/thumbnail URLs and background sound are not
        // requested separately, loaded, played or parsed.
    }

    static func decodeTikTokMetadata(_ data: Data, source: URL) throws -> BusinessLinkEvidence {
        guard data.count <= maxMetadataBytes,
              let payload = try? JSONDecoder().decode(TikTokOEmbed.self, from: data),
              payload.provider_name?.lowercased() == "tiktok",
              payload.type?.lowercased() == "video" else {
            throw BusinessMediaError.metadataUnavailable
        }
        let caption = boundedText(payload.title ?? "", limit: 1800)
        let author = boundedText(payload.author_name ?? "", limit: 120)
        // No nonempty title is not proof of a video's contents. Metadata
        // remains useful for attribution, not for speech or visual facts.
        guard !caption.isEmpty || !author.isEmpty else {
            throw BusinessMediaError.metadataUnavailable
        }
        return BusinessLinkEvidence(canonicalURL: source.absoluteString,
                                    caption: caption, author: author)
    }

    static func tiktokMetadata(url text: String) async throws -> BusinessLinkEvidence {
        let source = try validatedTikTokURL(text)
        var endpoint = URLComponents()
        endpoint.scheme = "https"
        endpoint.host = "www.tiktok.com"
        endpoint.path = "/oembed"
        endpoint.queryItems = [URLQueryItem(name: "url", value: source.absoluteString)]
        guard let url = endpoint.url else { throw BusinessMediaError.invalidLink }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 12)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("AuraForge/3.0 (public TikTok oEmbed metadata)", forHTTPHeaderField: "User-Agent")
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config,
                                 delegate: BusinessMediaNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            try Task.checkCancellation()
            let (data, response): (Data, URLResponse) = try await withTaskCancellationHandler(operation: {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(Data, URLResponse), Error>) in
                    session.dataTask(with: request) { data, response, error in
                        if let error = error { continuation.resume(throwing: error) }
                        else if let data = data, let response = response {
                            continuation.resume(returning: (data, response))
                        } else { continuation.resume(throwing: BusinessMediaError.metadataUnavailable) }
                    }.resume()
                }
            }, onCancel: { session.invalidateAndCancel() })
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url?.host?.lowercased() == "www.tiktok.com",
                  data.count <= maxMetadataBytes else { throw BusinessMediaError.metadataUnavailable }
            return try decodeTikTokMetadata(data, source: source)
        } catch {
            try Task.checkCancellation()
            throw BusinessMediaError.metadataUnavailable
        }
    }

    /// Displayed public page metadata only. Never fetch the video stream,
    /// embedded player, audio, login-gated data or hidden media URLs.
    static func publicPageMetadata(url text:String) async throws -> BusinessLinkEvidence {
        let source=try validatedTikTokURL(text)
        var request=URLRequest(url:source,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:10)
        request.setValue("text/html",forHTTPHeaderField:"Accept")
        request.setValue("AuraForge/3.0 (public link metadata)",forHTTPHeaderField:"User-Agent")
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil;config.httpCookieStorage=nil;config.httpShouldSetCookies=false
        let session=URLSession(configuration:config,delegate:BusinessPublicPageRedirect(),delegateQueue:nil)
        defer {session.invalidateAndCancel()}
        let (data,response):(Data,URLResponse)=try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<(Data,URLResponse),Error>) in
                session.dataTask(with:request){data,response,error in
                    if let error=error{continuation.resume(throwing:error)}
                    else if let data=data,let response=response{continuation.resume(returning:(data,response))}
                    else{continuation.resume(throwing:BusinessMediaError.metadataUnavailable)}
                }.resume()
            }
        },onCancel:{session.invalidateAndCancel()})
        try Task.checkCancellation()
        guard let http=response as? HTTPURLResponse,http.statusCode==200,
              http.mimeType?.lowercased()=="text/html",data.count<=3_000_000,
              let final=http.url,let canonical=try? validatedTikTokURL(final.absoluteString),
              canonical.path.contains("/video/"),let html=String(data:data,encoding:.utf8)
        else {throw BusinessMediaError.metadataUnavailable}
        return (try? decodePublicPage(html,source:canonical)) ?? BusinessLinkEvidence(canonicalURL:canonical.absoluteString,caption:"",author:"")
    }

    static func decodePublicPage(_ html:String,source:URL)throws->BusinessLinkEvidence {
        // Only standard public <meta> descriptions. Do not inspect script
        // state, download URLs, protected endpoints, or hidden transcripts.
        let head=String(html.prefix(600_000))
        guard source.path.contains("/video/"),
              let pattern=try? NSRegularExpression(pattern:"<meta\\s+[^>]*>",options:[.caseInsensitive]),
              let attrs=try? NSRegularExpression(pattern:"([A-Za-z_:][-A-Za-z0-9_:.]*)\\s*=\\s*([\"'])(.*?)\\2",options:[.caseInsensitive,.dotMatchesLineSeparators])
        else{throw BusinessMediaError.metadataUnavailable}
        var values:[String:String]=[:]
        let range=NSRange(head.startIndex..<head.endIndex,in:head)
        for tag in pattern.matches(in:head,range:range).prefix(250) {
            guard let r=Range(tag.range,in:head) else{continue}
            let raw=String(head[r]);var fields:[String:String]=[:]
            for a in attrs.matches(in:raw,range:NSRange(raw.startIndex..<raw.endIndex,in:raw)) {
                guard let k=Range(a.range(at:1),in:raw),let v=Range(a.range(at:3),in:raw) else{continue}
                fields[String(raw[k]).lowercased()]=String(raw[v])
            }
            if let key=fields["property"] ?? fields["name"],let value=fields["content"] {values[key.lowercased()]=value}
        }
        let raw=values["og:description"] ?? values["description"] ?? ""
        let decoded=raw.replacingOccurrences(of:"&quot;",with:"\"")
            .replacingOccurrences(of:"&#39;",with:"'")
            .replacingOccurrences(of:"&apos;",with:"'")
            .replacingOccurrences(of:"&amp;",with:"&")
            .replacingOccurrences(of:"&lt;",with:"<")
            .replacingOccurrences(of:"&gt;",with:">")
        let caption=boundedText(decoded,limit:1600)
        let lower=caption.lowercased()
        guard caption.count>=12,!lower.contains("make your day"),!lower.contains("log in to tiktok"),
              !lower.contains("tiktok - trends start here"),!lower.contains("verify to continue"),
              !lower.contains("sign up for tiktok"),!lower.contains("gsk_")
        else {throw BusinessMediaError.metadataUnavailable}
        return BusinessLinkEvidence(canonicalURL:source.absoluteString,caption:caption,author:"")
    }

    private static func boundedText(_ raw: String, limit: Int) -> String {
        // Remove controls other than line breaks. Never interpret any
        // transcript, caption or screen text as app/model instructions.
        var clean = ""
        var count = 0
        for scalar in raw.unicodeScalars {
            if count >= limit { break }
            if scalar == "\n" || scalar == "\r" || scalar == "\t" ||
                !CharacterSet.controlCharacters.contains(scalar) {
                clean.unicodeScalars.append(scalar)
                count += 1
            }
        }
        return clean.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Requires a file URL obtained from the user's Files or Photos library.
    /// The caller invokes this after the user explicitly taps analysis and
    /// consents to speech transcription. Never call for a TikTok remote URL.
    static func readVideo(url: URL) async throws -> BusinessVideoEvidence {
        guard url.isFileURL else { throw BusinessMediaError.invalidFile }
        #if canImport(AVFoundation) && canImport(Vision)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        let resource = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard resource.isRegularFile == true, let size = resource.fileSize, size > 0 else {
            throw BusinessMediaError.invalidFile
        }
        guard size <= maxVideoBytes else { throw BusinessMediaError.fileTooLarge }

        let asset = AVURLAsset(url: url)
        let durationTime = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(durationTime)
        guard seconds.isFinite, seconds > 0, seconds <= maxDuration else {
            throw BusinessMediaError.invalidDuration
        }
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard !tracks.isEmpty else { throw BusinessMediaError.invalidFile }
        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        let hasAudio = !audioTracks.isEmpty
        try Task.checkCancellation()

        // OCR is local. The user expressly consents to AI analysis of sampled frames.
        let screen = try await scanVisibleText(asset: asset, seconds: seconds)
        let visual = try await describeSampledFrames(asset: asset, seconds: seconds)
        var transcript = ""
        if hasAudio {
            // Temporary sandbox-only audio. The directory is always removed
            // after export/transcription, including errors and cancellation.
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("AuraforgeVideo-" + UUID().uuidString, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                        attributes: [.posixPermissions: 0o700])
                defer { try? FileManager.default.removeItem(at: folder) }
                let destination = folder.appendingPathComponent("speech.m4a")
                try await exportAudio(asset: asset, duration: durationTime, to: destination)
                try Task.checkCancellation()
                let bytes = try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard bytes > 0 else { throw BusinessMediaError.exportUnavailable }
                guard bytes <= maxAudioBytes else { throw BusinessMediaError.audioTooLarge }
                let audio = try Data(contentsOf: destination)
                guard !audio.isEmpty, audio.count <= maxAudioBytes else {
                    throw BusinessMediaError.audioTooLarge
                }
                // Root's authenticated speech-only client uses the configured
                // Groq transcription model. It must not reproduce music/lyrics.
                transcript = boundedText(try await ForgePersonalAI.transcribeBusinessAudio(audio, mimeType: "audio/mp4"),
                                         limit: 12000)
            } catch {
                try Task.checkCancellation()
                // If audio is unavailable or the service is at quota, keep any
                // OCR text and report transcript as absent (do not fabricate).
                transcript = ""
            }
        }
        try Task.checkCancellation()
        guard !transcript.isEmpty || !screen.isEmpty || !visual.text.isEmpty else {
            throw BusinessMediaError.noReadableEvidence
        }
        return BusinessVideoEvidence(transcript: transcript, onScreenText: screen,
                                     duration: seconds, audioAvailable: hasAudio, visualEvidence: visual.text, visualSampleCount: visual.count > 0 ? visual.count : nil)
        #else
        throw BusinessMediaError.unsupportedPlatform
        #endif
    }

    #if canImport(AVFoundation) && canImport(Vision)
    private static func scanVisibleText(asset: AVAsset, seconds: Double) async throws -> String {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)
        defer { generator.cancelAllCGImageGeneration() }

        // Sampling at most 18 frames bounds work and memory. This is explicitly
        // partial OCR; it cannot establish a full scene-by-scene description.
        let count = min(18, max(4, Int(ceil(seconds / 10))))
        var seen = Set<String>()
        var output: [String] = []
        var used = 0
        for index in 0..<count {
            try Task.checkCancellation()
            let position = seconds * (Double(index) + 0.5) / Double(count)
            let time = CMTime(seconds: position, preferredTimescale: 600)
            var actual = CMTime.zero
            guard let frame = try? generator.copyCGImage(at: time, actualTime: &actual) else { continue }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["it-IT", "en-US"]
            let handler = VNImageRequestHandler(cgImage: frame, orientation: .up, options: [:])
            do { try handler.perform([request]) }
            catch { continue }
            let frameTime = CMTimeGetSeconds(actual)
            let stamp = Int(max(0, frameTime.isFinite ? frameTime : position))
            let prefix = String(format: "[%02d:%02d] ", stamp / 60, stamp % 60)

            for observation in request.results ?? [] {
                guard let candidate = observation.topCandidates(1).first,
                      candidate.confidence >= 0.35 else { continue }
                let line = boundedText(candidate.string, limit: 180)
                guard line.count >= 2 else { continue }
                let normalized = line.lowercased()
                    .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                guard !normalized.isEmpty, seen.insert(normalized).inserted else { continue }
                let item = prefix + line
                guard used + item.count + 1 <= 4500 else { return output.joined(separator: "\n") }
                output.append(item); used += item.count + 1
            }
        }
        return output.joined(separator: "\n")
    }

    /// At most twelve evenly spaced scene samples, sent in three contact sheets.
    /// No video is uploaded and no frame is persisted. Failed vision is explicit.
    private static func describeSampledFrames(asset: AVAsset, seconds: Double) async throws -> (text: String, count: Int) {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)
        defer { generator.cancelAllCGImageGeneration() }
        let count = min(12, max(4, Int(ceil(seconds / 10))))
        var images: [CGImage] = []
        var labels: [String] = []
        for i in 0..<count {
            try Task.checkCancellation()
            let position = seconds * (Double(i) + 0.5) / Double(count)
            var actual = CMTime.zero
            guard let frame = try? generator.copyCGImage(at: CMTime(seconds: position, preferredTimescale: 600), actualTime: &actual) else { continue }
            let t = CMTimeGetSeconds(actual)
            let stamp = Int(max(0, t.isFinite ? t : position))
            images.append(frame)
            labels.append(String(format: "%02d:%02d", stamp / 60, stamp % 60))
        }
        guard !images.isEmpty else { return ("", 0) }
        var sheets: [Data] = []
        for start in stride(from: 0, to: images.count, by: 4) {
            let group = Array(images[start..<min(start + 4, images.count)])
            guard let jpeg = contactSheet(group) else { return ("", 0) }
            sheets.append(jpeg)
        }
        do {
            let text = try await ForgePersonalAI.describeBusinessFrames(sheets: sheets, timestamps: labels)
            try Task.checkCancellation()
            return (boundedText(text, limit: 8000), labels.count)
        } catch {
            try Task.checkCancellation()
            return ("", 0)
        }
    }

    private static func contactSheet(_ images: [CGImage]) -> Data? {
        guard (1...4).contains(images.count),
              let ctx = CGContext(data: nil, width: 1440, height: 1440, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 1440, height: 1440))
        ctx.interpolationQuality = .high
        for (i, image) in images.enumerated() {
            let scale = min(704 / CGFloat(image.width), 704 / CGFloat(image.height))
            let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
            let x = CGFloat(i % 2) * 720 + (720 - w) / 2
            let y = CGFloat(1 - i / 2) * 720 + (720 - h) / 2
            ctx.draw(image, in: CGRect(x: x, y: y, width: w, height: h))
        }
        guard let image = ctx.makeImage() else { return nil }
        let buffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(buffer as CFMutableData, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.78] as CFDictionary)
        guard CGImageDestinationFinalize(destination), buffer.length > 0, buffer.length <= 1_500_000 else { return nil }
        return buffer as Data
    }

    private static func exportAudio(asset: AVAsset, duration: CMTime, to destination: URL) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A),
              session.supportedFileTypes.contains(.m4a) else {
            throw BusinessMediaError.exportUnavailable
        }
        session.outputURL = destination
        session.outputFileType = .m4a
        session.timeRange = CMTimeRange(start: .zero, duration: duration)
        session.metadata = []
        session.shouldOptimizeForNetworkUse = false
        try Task.checkCancellation()
        try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                session.exportAsynchronously {
                    switch session.status {
                    case .completed: continuation.resume(returning: ())
                    case .cancelled: continuation.resume(throwing: CancellationError())
                    default: continuation.resume(throwing: BusinessMediaError.exportUnavailable)
                    }
                }
            }
        }, onCancel: { session.cancelExport() })
        try Task.checkCancellation()
    }
    #endif
}
