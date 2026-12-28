#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp App/ForgeWebUpdater.swift "$work/Updater.swift"
cat > "$work/Test.swift" <<'SWIFT'
import Foundation
import CryptoKit

final class FixtureProtocol: URLProtocol {
    static var files: [String:Data] = [:]
    override class func canInit(with request:URLRequest)->Bool { true }
    override class func canonicalRequest(for request:URLRequest)->URLRequest { request }
    override func startLoading() {
        let path = request.url!.absoluteString
        let key = String(path.dropFirst(ForgeWebUpdater.source.absoluteString.count))
        guard let data=Self.files[key] else { client?.urlProtocol(self,didFailWithError:URLError(.notConnectedToInternet));return }
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:"HTTP/1.1",headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:data);client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
@main struct Test {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let bundled=root.appendingPathComponent("bundled")
        let cache=root.appendingPathComponent("updates")
        let config=URLSessionConfiguration.ephemeral
        config.protocolClasses=[FixtureProtocol.self]
        let session=URLSession(configuration:config)
        func fixture(_ build:Int, min:Int=83, corrupt:Bool=false) throws -> ForgeWebUpdater.Manifest {
            let paths=["index.html","auraforge-ui-state.js","auraforge-update.js"]
            let entries=paths.map{ path -> ForgeWebUpdater.Entry in
                let data=Data("\(path)-\(build)".utf8)
                FixtureProtocol.files["src/App/Web/"+path]=corrupt&&path=="index.html" ? Data("bad".utf8):data
                return ForgeWebUpdater.Entry(path:path,size:data.count,sha256:SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined())
            }
            let m=ForgeWebUpdater.Manifest(schema:1,version:"2.4.2",build:build,minNativeBuild:min,files:entries)
            FixtureProtocol.files["updates/web-manifest.json"]=try JSONEncoder().encode(m)
            return m
        }
        let u=ForgeWebUpdater(root:cache,bundled:bundled,nativeVersion:"2.4.1",nativeBuild:83,transport:session)
        let m=try fixture(84)
        try ForgeWebUpdater.validate(m)
        let bad=ForgeWebUpdater.Manifest(schema:1,version:"2.4.2",build:84,minNativeBuild:83,files:m.files+[.init(path:"../bad.js",size:5,sha256:String(repeating:"0",count:64))])
        precondition((try? ForgeWebUpdater.validate(bad)) == nil)
        let available=await u.check();precondition(available["state"] as? String=="available")
        try await u.install();precondition(u.trial != nil && u.active == nil)
        u.rejectTrial();precondition(u.webDirectory==bundled && u.build==83)
        let next=await u.check();precondition(next["state"] as? String=="available")
        try await u.install();try u.confirmTrial();precondition(u.build==84 && u.trial==nil)
        let restarted=ForgeWebUpdater(root:cache,bundled:bundled,nativeVersion:"2.4.1",nativeBuild:83,transport:session)
        precondition(restarted.build==84)
        _=try fixture(85,corrupt:true)
        let corrupt=await restarted.check();precondition(corrupt["state"] as? String=="available")
        do { try await restarted.install();fatalError("corrupt file installed") } catch {}
        precondition(restarted.build==84 && restarted.trial==nil)
        _=try fixture(86,min:86)
        let native=await restarted.check();precondition(native["state"] as? String=="native")
        do {try await restarted.install();fatalError("incompatible installed")} catch {}
        FixtureProtocol.files.removeAll()
        let offline=await restarted.check();precondition(offline["state"] as? String=="error" && restarted.build==84)
        print("NATIVE_WEB_UPDATE_OK complete package, activation, rollback, persistence, invalid path, corruption, offline, native gate")
    }
}
SWIFT
swiftc -swift-version 5 "$work/Updater.swift" "$work/Test.swift" -o "$work/test"
"$work/test"
