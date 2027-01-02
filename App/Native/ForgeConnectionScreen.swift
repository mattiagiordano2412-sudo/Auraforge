import SwiftUI
import Foundation
import Security

enum ForgeCredentialVault {
    private static let service="it.auraforge.personal.ai-v1"
    private static let account="private-backend"
    private static var query:[String:Any] {[
        kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:service,
        kSecAttrAccount as String:account
    ]}
    static func load()->ForgeConnectionConfig? {
        var request=query;request[kSecReturnData as String]=true;request[kSecMatchLimit as String]=kSecMatchLimitOne
        var item:CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary,&item)==errSecSuccess,let data=item as? Data,
              let config=try? JSONDecoder().decode(ForgeConnectionConfig.self,from:data) else{return nil}
        return ForgeConnectionConfig.parse(config.dictionary)
    }
    static func save(_ config:ForgeConnectionConfig)throws {
        guard ForgeConnectionConfig.parse(config.dictionary) != nil else{throw ForgeError.invalid}
        let data=try JSONEncoder().encode(config)
        let attrs:[String:Any]=[kSecValueData as String:data,kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status=SecItemUpdate(query as CFDictionary,attrs as CFDictionary)
        if status==errSecItemNotFound{
            let item=query.merging(attrs){_,new in new}
            guard SecItemAdd(item as CFDictionary,nil)==errSecSuccess else{throw ForgeError.unavailable}
        }else if status != errSecSuccess{throw ForgeError.unavailable}
    }
    static func clear()throws {
        let status=SecItemDelete(query as CFDictionary)
        guard status==errSecSuccess || status==errSecItemNotFound else{throw ForgeError.unavailable}
    }
}
@MainActor struct ForgeConnectionScreen:View {
    @Environment(\.dismiss) private var dismiss
    @State private var endpoint=""
    @State private var access=""
    @State private var status=""
    @State private var success=false
    @State private var running=false
    @State private var task:Task<Void,Never>?
    @State private var clear=false
    private var config:ForgeConnectionConfig? {ForgeConnectionConfig.parse(["AuraEndpoint":endpoint.trimmingCharacters(in:.whitespacesAndNewlines),"AuraAccess":access.trimmingCharacters(in:.whitespacesAndNewlines)])}
    var body:some View {
        ScrollView{VStack(alignment:.leading,spacing:16){
            ForgeCard(accent:true){VStack(alignment:.leading,spacing:7){Image(systemName:"lock.shield.fill").font(.largeTitle).foregroundColor(acid);Text("AI privata").font(.title2.bold());Text("Il token di accesso viene conservato nel Portachiavi iOS, non nel backup. La chiave Groq rimane soltanto sul server.").font(.subheadline).foregroundColor(subtle)}}
            if ForgeConnection.managed{Label("Configurazione gestita",systemImage:"checkmark.shield").foregroundColor(acid);Text("L'indirizzo e il token sono amministrati da iOS.").foregroundColor(subtle)}
            else{
                ForgeField(title:"Indirizzo HTTPS del server",value:$endpoint).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                Text("Token privato del server").font(.footnote).foregroundColor(subtle)
                SecureField("Token AuraAccess",text:$access).textInputAutocapitalization(.never).autocorrectionDisabled().padding(13).background(panel,in:RoundedRectangle(cornerRadius:12))
                Text("Non inserire la chiave Groq. Usa il token indipendente del server che controlli.").font(.caption).foregroundColor(subtle)
            }
            Button{check()}label:{if running{ProgressView().tint(.black)}else{Label("Verifica connessione",systemImage:"network")}}.buttonStyle(ForgeButtonStyle(primary:true)).disabled(running || config==nil).opacity(config==nil ? 0.4:1)
            if !status.isEmpty{Label(status,systemImage:success ? "checkmark.circle.fill":"info.circle").font(.subheadline).foregroundColor(success ? acid:subtle).accessibilityIdentifier("connection.status")}
            if !ForgeConnection.managed{
                Button("Salva accesso"){guard let value=config else{return};do{try ForgeCredentialVault.save(value);dismiss()}catch{status="Non è stato possibile salvare l'accesso.";success=false}}.buttonStyle(ForgeButtonStyle()).disabled(config==nil || running)
                if ForgeCredentialVault.load() != nil{Button("Rimuovi accesso"){clear=true}.foregroundColor(subtle).frame(minHeight:44).disabled(running)}
            }
            Text("Verifica connessione controlla il server senza inviare pasti, foto o dati personali e senza consumare una richiesta Groq.").font(.caption).foregroundColor(subtle)
        }.padding(20).frame(maxWidth:510)}.background(obsidian.ignoresSafeArea()).navigationTitle("Connessione AI").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.cancellationAction){Button("Chiudi"){dismiss()}}}
        .onAppear{if let current=ForgeConnection.active(){endpoint=current.endpoint;access=current.access}}
        .onDisappear{task?.cancel();access=""}
        .confirmationDialog("Rimuovere l'accesso AI?",isPresented:$clear){Button("Rimuovi",role:.destructive){do{try ForgeCredentialVault.clear();access="";endpoint="";status="Accesso rimosso.";success=true}catch{status="Rimozione non riuscita.";success=false}}}
    }
    private func check(){
        guard let value=config,!running else{return}
        running=true;status="";success=false
        task=Task{@MainActor in
            defer{running=false}
            do{
                var request=try ForgeAI.makeRequest("meal",description:"Verifica",config:value.dictionary)
                guard let url=request.url,var components=URLComponents(url:url,resolvingAgainstBaseURL:false) else{throw ForgeError.invalid}
                components.path="/health";guard let health=components.url else{throw ForgeError.invalid}
                request.url=health;request.httpMethod="GET";request.httpBody=nil
                let session=URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil);defer{session.finishTasksAndInvalidate()}
                let (data,response)=try await session.data(for:request);try Task.checkCancellation()
                guard let http=response as? HTTPURLResponse,http.statusCode==200,data.count<=2048,
                    let result=try JSONSerialization.jsonObject(with:data) as? [String:Any],result["service"] as? String=="AuraForge",result["version"] as? Int==1 else{throw ForgeError.unavailable}
                let mode=result["mode"] as? String
                success=mode=="live"
                status=success ? "Server raggiungibile. Configurazione AI presente.":mode=="fixture" ? "Server di test: l'AI è simulata.":"Server raggiungibile, chiave del provider assente."
            }catch is CancellationError{}catch{if !Task.isCancelled{status="Connessione non riuscita. Controlla URL, token e disponibilità del server."}}
        }
    }
}
