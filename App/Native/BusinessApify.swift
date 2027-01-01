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
        case .unconfigured: return "Collega Apify una sola volta per analizzare i video."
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
    #if canImport(Security)
    private static let query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"it.auraforge.personal.apify",kSecAttrAccount as String:"video-free"]
    static func read()->String? {
        var request=query
        request[kSecReturnData as String]=true
        request[kSecMatchLimit as String]=kSecMatchLimitOne
        var item:CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary,&item)==errSecSuccess,let data=item as? Data,let key=String(data:data,encoding:.utf8),valid(key) else{return nil}
        return key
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
    static func decode(_ data:Data,expectedID:String)throws->BusinessApifyEvidence {
        guard data.count<=1_000_000,let rows=try JSONSerialization.jsonObject(with:data) as? [[String:Any]],rows.count==1,let row=rows.first,
              row["platform"] as? String=="tiktok",let raw=row["url"] as? String,let source=BusinessInput.canonicalTikTokURL(raw),
              videoID(source)==expectedID else{throw BusinessApifyIssue.unverifiedSource}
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
        var c=URLComponents(string:"https://api.apify.com/v2/actors/tactful_anvil~tiktok-video-analyzer-ai/run-sync-get-dataset-items")!
        c.queryItems=[URLQueryItem(name:"maxTotalChargeUsd",value:"0.020"),URLQueryItem(name:"timeout",value:"180"),URLQueryItem(name:"memory",value:"2048"),
                      URLQueryItem(name:"fields",value:"url,platform,status,durationSec,transcript,onScreenText,scenes,videoDescription")]
        var request=URLRequest(url:c.url!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:195)
        request.httpMethod="POST"
        request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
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
    private static func get(_ url:URL,key:String?=nil)->URLRequest {
        var r=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:15)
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
        let evidence=try await read(try runRequest(source:source,key:key),limit:1_000_000)
        return try decode(evidence,expectedID:id)
    }
}
