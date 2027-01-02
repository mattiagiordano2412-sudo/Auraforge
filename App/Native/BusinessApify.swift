import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Security)
import Security
#endif

enum BusinessApifyIssue:LocalizedError {
    case unconfigured,invalidKey,notFree,limit,unavailable,unverifiedSource,incomplete
    var errorDescription:String? {
        switch self {
        case .unconfigured: return "Il servizio video non è ancora attivo. Nessuna chiave da inserire."
        case .invalidKey: return "La chiave Apify non è valida o non ha i permessi necessari."
        case .notFree: return "L’app accetta soltanto un account Apify gratuito, senza costi a consumo."
        case .limit: return "Quota gratuita Apify esaurita o insufficiente. Riprova al rinnovo."
        case .unavailable: return "Apify non ha completato l’analisi. Nessun risultato inventato."
        case .unverifiedSource: return "Non è stato possibile verificare l’identità del video."
        case .incomplete: return "Il servizio non ha restituito scene utilizzabili per questo video."
        }
    }
}

enum BusinessApifyCredential {
    static func valid(_ value:String)->Bool {
        value.hasPrefix("apify_api_") && (24...200).contains(value.count) &&
        value.utf8.allSatisfy{(33...126).contains($0)}
    }
    // Personal builds may include an owner-provisioned, restricted credential.
    // Never commit this file or distribute it publicly. This does not make
    // the bundled token unextractable; prefer a server-side vault long term.
    static func provisioned(from bundle:Bundle = .main)->String? {
        guard let url=bundle.url(forResource:"AuraForge-LocalAI",withExtension:"plist"),
              let data=try? Data(contentsOf:url),
              let values=try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:String],
              let token=values["ApifyAPIKey"],valid(token) else{return nil}
        return token
    }
    #if canImport(Security)
    private static let query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"it.auraforge.personal.apify",kSecAttrAccount as String:"video-free"]
    static func read()->String? {
        var request=query
        request[kSecReturnData as String]=true
        request[kSecMatchLimit as String]=kSecMatchLimitOne
        var item:CFTypeRef?
        if SecItemCopyMatching(request as CFDictionary,&item)==errSecSuccess,let data=item as? Data,let key=String(data:data,encoding:.utf8),valid(key) {return key}
        guard let token=provisioned() else{return nil}
        try? save(token)
        return token
    }
    static func save(_ key:String)throws {
        guard valid(key) else{throw BusinessApifyIssue.invalidKey}
        let data=Data(key.utf8)
        let updated=SecItemUpdate(query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        if updated==errSecSuccess{return}
        guard updated==errSecItemNotFound else{throw BusinessApifyIssue.unavailable}
        var item=query
        item[kSecValueData as String]=data
        item[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary,nil)==errSecSuccess else{throw BusinessApifyIssue.unavailable}
    }
    static func remove(){SecItemDelete(query as CFDictionary)}
    #else
    static func read()->String?{nil}
    static func save(_ key:String)throws{throw BusinessApifyIssue.unavailable}
    static func remove(){}
    #endif
}

private final class ApifyNoRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void){completionHandler(nil)}
}
struct BusinessApifyEvidence:Equatable {
    let sourceURL:String,transcript:String,onScreenText:String,visual:String
    let frames:Int,duration:Double
    func applying(to input:BusinessInput)->BusinessInput {
        var result=input
        result.link=sourceURL
        result.transcript=transcript
        result.onScreenText=onScreenText
        result.visualEvidence=visual
        result.visualSampleCount=frames
        return result
    }
}

/// Reads JSON descriptions only. Never downloads video/audio, follows media URLs,
/// makes a paid-plan request, or sends personal notes or credentials to Groq.
enum BusinessApify {
    static let maxCharge:Double=0.020
    static let maxDuration=180
    private static func clean(_ raw:String?,limit:Int)->String{
        let text=(raw ?? "").unicodeScalars.filter{!CharacterSet.controlCharacters.contains($0)||$0=="\n"||$0=="\t"}
        let value=String(String.UnicodeScalarView(text)).trimmingCharacters(in:.whitespacesAndNewlines)
        let lower=value.lowercased()
        if ["apify_api_","gsk_","ghp_","sk-or-v1-"].contains(where:{lower.contains($0)}){return ""}
        return String(value.prefix(limit))
    }
    static func videoID(_ url:URL)->String? {
        guard url.path.contains("/video/"),let last=url.path.split(separator:"/").last,
              last.range(of:"^[0-9]{5,30}$",options:.regularExpression) != nil else{return nil}
        return String(last)
    }
    static func decodeOEmbedID(_ data:Data)throws->String {
        guard data.count<=262144,let row=try JSONSerialization.jsonObject(with:data) as? [String:Any],
            (row["provider_name"] as? String)?.lowercased()=="tiktok", (row["type"] as? String)=="video",
            let id=(row["embed_product_id"] as? String) ?? (row["embed_product_id"] as? NSNumber)?.stringValue,id.range(of:"^[0-9]{5,30}$",options:.regularExpression) != nil else{throw BusinessApifyIssue.unverifiedSource}
        return id
    }
    static func freeCapacity(planData:Data,limitData:Data)throws {
        guard let root=try JSONSerialization.jsonObject(with:planData) as? [String:Any],
              let user=root["data"] as? [String:Any],let plan=user["plan"] as? [String:Any],
              (plan["tier"] as? String)=="FREE",let base=plan["monthlyBasePriceUsd"] as? Double,base==0,
              let credit=plan["monthlyUsageCreditsUsd"] as? Double,credit.isFinite,credit>=maxCharge,
              (user["isPaying"] as? Bool) != true,(plan["isPayingCustomer"] as? Bool) != true
        else{throw BusinessApifyIssue.notFree}
        guard let raw=try JSONSerialization.jsonObject(with:limitData) as? [String:Any],
              let data=raw["data"] as? [String:Any],let limits=data["limits"] as? [String:Any],
              let current=data["current"] as? [String:Any],let limit=limits["maxMonthlyUsageUsd"] as? Double,
              let used=current["monthlyUsageUsd"] as? Double,limit.isFinite,used.isFinite,used>=0,limit>=0
        else{throw BusinessApifyIssue.unavailable}
        guard used+maxCharge<=min(5,credit,limit) else{throw BusinessApifyIssue.limit}
    }
    static func decode(_ data:Data,expectedID:String,expectedSource:URL?=nil)throws->BusinessApifyEvidence {
        guard data.count<=1_000_000,let rows=try JSONSerialization.jsonObject(with:data) as? [[String:Any]],rows.count==1,let row=rows.first,
              row["platform"] as? String=="tiktok",let raw=row["url"] as? String,let source=BusinessInput.canonicalTikTokURL(raw),
              (row["videoId"] as? String ?? videoID(source))==expectedID else{throw BusinessApifyIssue.unverifiedSource}
        if let direct=videoID(source),direct != expectedID {throw BusinessApifyIssue.unverifiedSource}
        // Apify live responses echo the exact short link and provide a separate
        // string videoId. Accept only the independently resolved ID and original link.
        if videoID(source)==nil,source != expectedSource {throw BusinessApifyIssue.unverifiedSource}
        if (row["truncated"] as? Bool)==true {throw BusinessApifyIssue.incomplete}
        let status=row["status"] as? String
        if status=="budget_limit"{throw BusinessApifyIssue.limit}
        guard ["ok","no_speech","no_audio"].contains(status ?? ""),let desc=row["videoDescription"] as? [String:Any],
              desc["status"] as? String=="ok",let frames=desc["framesRead"] as? Int,(1...12).contains(frames),
              let duration=row["durationSec"] as? Double,duration.isFinite,duration>0,duration<=Double(maxDuration),
              let scenes=row["scenes"] as? [[String:Any]],!scenes.isEmpty,scenes.count<=12 else{throw BusinessApifyIssue.incomplete}
        var visual:[String]=[], screen:[String]=[]
        var last:Double=0
        for scene in scenes {
            guard let start=scene["startSec"] as? Double,let end=scene["endSec"] as? Double,
                  start.isFinite,end.isFinite,start>=0,start>=last-0.1,end>start,end<=duration+1 else{throw BusinessApifyIssue.incomplete}
            last=end
            let detail=clean(scene["description"] as? String,limit:500)
            guard !detail.isEmpty else{throw BusinessApifyIssue.incomplete}
            let time=String(format:"[%.1f–%.1fs] ",start,end)
            visual.append(time+detail)
            let text=clean(scene["onScreenText"] as? String,limit:320)
            if !text.isEmpty{screen.append(time+text)}
        }
        let speech=status=="ok" ? clean(row["transcript"] as? String,limit:16000):""
        let extra=clean(row["onScreenText"] as? String,limit:3000)
        if !extra.isEmpty{screen.append(extra)}
        return BusinessApifyEvidence(sourceURL:source.absoluteString,transcript:speech,onScreenText:String(screen.joined(separator:"\n").prefix(8000)),
            visual:String(visual.joined(separator:"\n").prefix(8000)),frames:frames,duration:duration)
    }
    static func runRequest(source:URL,key:String)throws->URLRequest {
        guard BusinessApifyCredential.valid(key) else{throw BusinessApifyIssue.invalidKey}
        guard let canonical=BusinessInput.canonicalTikTokURL(source.absoluteString) else{throw BusinessApifyIssue.unverifiedSource}
        var c=URLComponents(string:"https://api.apify.com/v2/actors/tactful_anvil~tiktok-video-analyzer-ai/runs")!
        c.queryItems=[URLQueryItem(name:"maxTotalChargeUsd",value:"0.020"),URLQueryItem(name:"timeout",value:"600"),URLQueryItem(name:"memory",value:"2048"),URLQueryItem(name:"build",value:"0.1.6"),URLQueryItem(name:"waitForFinish",value:"0")]
        var request=URLRequest(url:c.url!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:25)
        request.httpMethod="POST"
        request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        request.setValue("AuraForge/3.0 personal",forHTTPHeaderField:"User-Agent")
        request.httpBody=try JSONSerialization.data(withJSONObject:["urls":[canonical.absoluteString],"maxVideos":1,"maxDurationSec":maxDuration,"analyze":false,"describeVideo":true,"includeOnScreenText":true,"maxComments":0])
        return request
    }
    private static func read(_ request:URLRequest,limit:Int)async throws->Data {
        try Task.checkCancellation()
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil;config.httpCookieStorage=nil;config.httpShouldSetCookies=false
        let session=URLSession(configuration:config,delegate:ApifyNoRedirect(),delegateQueue:nil)
        defer{session.invalidateAndCancel()}
        let (data,response):(Data,URLResponse)=try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation{(c:CheckedContinuation<(Data,URLResponse),Error>) in
                session.dataTask(with:request){data,response,error in
                    if let error=error{c.resume(throwing:error)}
                    else if let data=data,let response=response{c.resume(returning:(data,response))}
                    else{c.resume(throwing:BusinessApifyIssue.unavailable)}
                }.resume()
            }
        },onCancel:{session.invalidateAndCancel()})
        try Task.checkCancellation()
        guard let http=response as? HTTPURLResponse,http.url?.host==request.url?.host else{throw BusinessApifyIssue.unavailable}
        switch http.statusCode {
        case 401,403:throw BusinessApifyIssue.invalidKey
        case 402,429:throw BusinessApifyIssue.limit
        case 200,201:break
        default:throw BusinessApifyIssue.unavailable
        }
        guard data.count<=limit,http.mimeType?.lowercased()=="application/json" else{throw BusinessApifyIssue.unavailable}
        return data
    }
    private static func get(_ url:URL,key:String?=nil,timeout:Double=15)->URLRequest {
        var r=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:timeout)
        r.setValue("application/json",forHTTPHeaderField:"Accept")
        if let key=key{r.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")}
        return r
    }
    static func validate(key:String) async throws {
        guard BusinessApifyCredential.valid(key) else{throw BusinessApifyIssue.invalidKey}
        let plan=try await read(get(URL(string:"https://api.apify.com/v2/users/me")!,key:key),limit:262144)
        let limits=try await read(get(URL(string:"https://api.apify.com/v2/users/me/limits")!,key:key),limit:262144)
        try freeCapacity(planData:plan,limitData:limits)
    }
    struct Run:Equatable {
        let id:String,status:String,dataset:String
    }
    static func decodeRun(_ payload:Data)throws->Run {
        guard payload.count<=1_000_000,let root=try JSONSerialization.jsonObject(with:payload) as? [String:Any],
            let data=root["data"] as? [String:Any],let id=data["id"] as? String,
            let dataset=data["defaultDatasetId"] as? String,let status=data["status"] as? String,
            id.range(of:"^[A-Za-z0-9]{10,40}$",options:.regularExpression) != nil,
            dataset.range(of:"^[A-Za-z0-9]{10,40}$",options:.regularExpression) != nil,
            ["READY","RUNNING","SUCCEEDED","FAILED","TIMING-OUT","TIMED-OUT","ABORTING","ABORTED"].contains(status)
        else{throw BusinessApifyIssue.unavailable}
        return Run(id:id,status:status,dataset:dataset)
    }
    static func resultURL(_ run:Run)->URL {
        var c=URLComponents(string:"https://api.apify.com/v2/actor-runs/"+run.id+"/dataset/items")!
        c.queryItems=[URLQueryItem(name:"format",value:"json"),URLQueryItem(name:"limit",value:"2"),
            URLQueryItem(name:"fields",value:"url,videoId,platform,status,durationSec,transcript,onScreenText,scenes,videoDescription,truncated")]
        return c.url!
    }
    private static func abort(_ run:Run,key:String) async {
        var request=get(URL(string:"https://api.apify.com/v2/actor-runs/"+run.id+"/abort")!,key:key,timeout:10)
        request.httpMethod="POST"
        _ = try? await read(request,limit:1_000_000)
    }
    static func analyze(link:String,key:String)async throws->BusinessApifyEvidence {
        guard let source=BusinessInput.canonicalTikTokURL(link) else{throw BusinessApifyIssue.unverifiedSource}
        let id:String
        if let direct=videoID(source){id=direct}
        else {
            var c=URLComponents(string:"https://www.tiktok.com/oembed")!
            c.queryItems=[URLQueryItem(name:"url",value:source.absoluteString)]
            id=try decodeOEmbedID(await read(get(c.url!),limit:262144))
        }
        try await validate(key:key)
        // Long clips can take several minutes; avoid the synchronous endpoint's
        // 300-second timeout. Exactly one run is started, no automatic retries.
        var run=try decodeRun(await read(try runRequest(source:source,key:key),limit:1_000_000))
        let initial=run
        do {
            let deadline=Date().addingTimeInterval(630)
            for _ in 0..<126 {
                guard Date()<deadline else{throw BusinessApifyIssue.unavailable}
                try Task.checkCancellation()
                if run.status=="SUCCEEDED" {
                    let evidence=try await read(get(resultURL(run),key:key),limit:1_000_000)
                    return try decode(evidence,expectedID:id,expectedSource:source)
                }
                guard ["READY","RUNNING","TIMING-OUT","ABORTING"].contains(run.status) else{throw BusinessApifyIssue.unavailable}
                var c=URLComponents(string:"https://api.apify.com/v2/actor-runs/"+initial.id)!
                c.queryItems=[URLQueryItem(name:"waitForFinish",value:"15")]
                let next=try decodeRun(await read(get(c.url!,key:key,timeout:25),limit:1_000_000))
                guard next.id==initial.id,next.dataset==initial.dataset else{throw BusinessApifyIssue.unverifiedSource}
                run=next
                if ["READY","RUNNING"].contains(run.status) {try await Task.sleep(nanoseconds:5_000_000_000)}
            }
            throw BusinessApifyIssue.unavailable
        } catch {
            if Task.isCancelled || ["READY","RUNNING"].contains(run.status) {
                // Best-effort abort of this exact owned run only; the fixed
                // server-side timeout and charge cap still apply if offline.
                await Task.detached { await abort(initial,key:key) }.value
            }
            try Task.checkCancellation()
            throw error
        }
    }
}


enum BusinessKeylessIssue: LocalizedError {
    case unavailable, incomplete, source, quota
    var errorDescription: String? {
        switch self {
        case .unavailable: return "Il servizio gratuito del parlato non risponde."
        case .incomplete: return "Il video non ha una trascrizione completa disponibile."
        case .source: return "Non è stato possibile verificare l’identità del video."
        case .quota: return "Limite del servizio gratuito raggiunto. Riprova dopo il rinnovo."
        }
    }
}

/// Public, documented, keyless tkcaption MCP API. Only speech and caption;
/// never describe this provider as a visual video analysis.
enum BusinessKeylessTranscript {
    struct Evidence {
        let source: URL, transcript: String, caption: String
        func applying(to input: BusinessInput) -> BusinessInput {
            var result=input
            result.link=source.absoluteString
            result.transcript=transcript
            result.caption=caption
            // No prior OCR or scene data is attributed to the remote URL.
            result.onScreenText=""
            result.visualEvidence=""
            result.visualSampleCount=nil
            return result
        }
    }
    static func decode(_ data: Data, expected: URL) throws -> Evidence {
        guard data.count <= 262144,
              let root=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let result=root["result"] as? [String:Any],
              (result["isError"] as? Bool)==false,
              let row=result["structuredContent"] as? [String:Any],
              row["platform"] as? String=="tiktok",
              let raw=row["url"] as? String,
              let source=BusinessInput.canonicalTikTokURL(raw),
              let id=row["videoId"] as? String,
              id.range(of:"^[0-9]{5,30}$",options:.regularExpression) != nil
        else { throw BusinessKeylessIssue.source }
        guard source==expected || (BusinessApify.videoID(source)==id && BusinessApify.videoID(expected)==id),
              BusinessApify.videoID(expected).map({$0==id}) ?? true,
              BusinessApify.videoID(source).map({$0==id}) ?? true
        else { throw BusinessKeylessIssue.source }
        guard (row["truncated"] as? Bool)==false,
              let duration=row["durationSeconds"] as? Double,duration.isFinite,duration>0,duration<=180,
              let body=row["transcript"] as? String,!body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              body.count<=16000
        else { throw BusinessKeylessIssue.incomplete }
        let timestamped=(row["timestampedTranscript"] as? String) ?? ""
        let speech=timestamped.isEmpty || timestamped.count>16000 ? body:timestamped
        let caption=String(((row["caption"] as? String) ?? "").prefix(1600))
        let candidate=Evidence(source:source,transcript:speech,caption:caption)
        guard candidate.applying(to:BusinessInput()).valid else { throw BusinessKeylessIssue.incomplete }
        return candidate
    }
    static func analyze(link: String) async throws -> Evidence {
        guard let source=BusinessInput.canonicalTikTokURL(link) else { throw BusinessKeylessIssue.source }
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil;config.httpCookieStorage=nil;config.httpShouldSetCookies=false
        let session=URLSession(configuration:config,delegate:ApifyNoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var request=URLRequest(url:URL(string:"https://tkcaption.com/api/mcp")!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:60)
        request.httpMethod="POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("application/json, text/event-stream",forHTTPHeaderField:"Accept")
        request.httpBody=try JSONSerialization.data(withJSONObject:["jsonrpc":"2.0","id":1,"method":"tools/call","params":["name":"extract_video_transcript","arguments":["url":source.absoluteString,"includeTimestamps":true]]])
        let (data,response):(Data,URLResponse)=try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation{(c:CheckedContinuation<(Data,URLResponse),Error>) in
                session.dataTask(with:request){data,response,error in
                    if let error=error { c.resume(throwing:error) }
                    else if let data=data,let response=response { c.resume(returning:(data,response)) }
                    else { c.resume(throwing:BusinessKeylessIssue.unavailable) }
                }.resume()
            }
        },onCancel:{session.invalidateAndCancel()})
        try Task.checkCancellation()
        guard let http=response as? HTTPURLResponse,http.url?.host=="tkcaption.com" else { throw BusinessKeylessIssue.unavailable }
        if http.statusCode==429 { throw BusinessKeylessIssue.quota }
        guard http.statusCode==200,http.mimeType?.lowercased()=="application/json",data.count<=262144 else { throw BusinessKeylessIssue.unavailable }
        return try decode(data,expected:source)
    }
}
