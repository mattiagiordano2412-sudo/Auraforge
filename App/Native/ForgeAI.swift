import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct MealProposal:Decodable {let name:String;let kcal,protein,carbs,fat:Double;var meal:Meal{Meal(name:name,kcal:kcal,protein:protein,carbs:carbs,fat:fat,estimated:true)}}
struct WorkoutProposal:Decodable {let routine:String;let sets,reps:Int}
struct SuggestRequest:Encodable {let kind,description:String}
final class NoRedirect: NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void){completionHandler(nil)}
}
struct ForgeConnectionConfig:Codable,Equatable {
    let endpoint:String
    let access:String
    var dictionary:[String:Any] { ["AuraEndpoint":endpoint,"AuraAccess":access] }
    static func parse(_ config:[String:Any]?) -> Self? {
        guard let config=config,let endpoint=config["AuraEndpoint"] as? String,
              let parsed=URLComponents(string:endpoint),parsed.scheme=="https",
              let host=parsed.host,!host.isEmpty,parsed.path=="/suggest",
              parsed.user==nil,parsed.password==nil,parsed.query==nil,parsed.fragment==nil,
              parsed.url != nil,let access=config["AuraAccess"] as? String,
              (32...512).contains(access.utf8.count),!access.lowercased().contains("gsk_"),
              access.utf8.allSatisfy({ (33...126).contains($0) }) else{return nil}
        return .init(endpoint:endpoint,access:access)
    }
}
enum ForgeConnection {
    static func active()->ForgeConnectionConfig? {
        let managed=UserDefaults.standard.dictionary(forKey:"com.apple.configuration.managed")
        if managed?["AuraEndpoint"] != nil || managed?["AuraAccess"] != nil{return ForgeConnectionConfig.parse(managed)}
        #if os(iOS)
        return ForgeCredentialVault.load()
        #else
        return nil
        #endif
    }
    static var managed:Bool {
        let values=UserDefaults.standard.dictionary(forKey:"com.apple.configuration.managed")
        return values?["AuraEndpoint"] != nil || values?["AuraAccess"] != nil
    }
}
struct ForgeAI {
    // Managed HTTPS backend only: the app never stores or sends the Groq provider key.
    static func makeRequest(_ kind:String,description:String,config:[String:Any]?) throws ->URLRequest {
        guard ["meal","workout"].contains(kind), !description.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, description.count<=240, !description.lowercased().contains("gsk_") else {throw ForgeError.invalid}
        guard let checked=ForgeConnectionConfig.parse(config),let url=URL(string:checked.endpoint) else {throw ForgeError.unconfigured};let access=checked.access
        var request=URLRequest(url:url,timeoutInterval:13);request.httpMethod="POST";request.setValue("application/json",forHTTPHeaderField:"Content-Type");request.setValue("application/json",forHTTPHeaderField:"Accept");request.setValue("AuraForge/3.0 (iOS native)",forHTTPHeaderField:"User-Agent");request.setValue("Bearer "+access,forHTTPHeaderField:"Authorization");request.httpBody=try JSONEncoder().encode(SuggestRequest(kind:kind,description:description))
        return request
    }
    static func suggest<T:Decodable>(_ kind:String,description:String,as type:T.Type) async throws ->T {
        if ForgePersonalAI.isConfigured {return try await ForgePersonalAI.suggest(kind,description:description,as:type)}
        let request=try makeRequest(kind,description:description,config:ForgeConnection.active()?.dictionary)
        let session=URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil);defer{session.finishTasksAndInvalidate()}
        let (data,response):(Data,URLResponse)=try await withTaskCancellationHandler(operation:{try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(Data,URLResponse),Error>) in session.dataTask(with:request){data,response,error in if let error=error{continuation.resume(throwing:error)}else if let data=data,let response=response{continuation.resume(returning:(data,response))}else{continuation.resume(throwing:ForgeError.unavailable)}}.resume() }},onCancel:{session.invalidateAndCancel()});guard let http=response as? HTTPURLResponse else{throw ForgeError.unavailable};if http.statusCode==429{throw ForgeError.limit};guard http.statusCode==200,data.count<=65536 else{throw ForgeError.unavailable};return try JSONDecoder().decode(type,from:data)
    }
}
