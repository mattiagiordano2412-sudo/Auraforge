import SwiftUI
import UserNotifications

@MainActor enum RestNotifications {
    private static let key="auraforge.rest-notifications"
    private static let identifier="it.auraforge.rest.finish"
    static var enabled:Bool {UserDefaults.standard.bool(forKey:key)}
    static func enable() async ->Bool {
        do {let permitted=try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]);UserDefaults.standard.set(permitted,forKey:key);return permitted}
        catch{return false}
    }
    static func disable(){UserDefaults.standard.set(false,forKey:key);cancel()}
    static func cancel(){UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:[identifier]);UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:[identifier])}
    static func sync(end:Double?) {
        cancel();guard enabled,let end=end,end.isFinite,end>Date().timeIntervalSince1970+1 else{return}
        let content=UNMutableNotificationContent();content.title="Recupero completato";content.body="Torna alla tua prossima serie.";content.sound = .default
        let trigger=UNTimeIntervalNotificationTrigger(timeInterval:max(1,end-Date().timeIntervalSince1970),repeats:false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:identifier,content:content,trigger:trigger)) { _ in }
    }
}
@MainActor struct RestNotificationSettings:View {
    @EnvironmentObject var store:ForgeStore
    @State private var enabled=RestNotifications.enabled
    @State private var asking=false
    @State private var denied=false
    var body:some View {
        VStack(alignment:.leading,spacing:4){Toggle(isOn:Binding(get:{enabled},set:{new in
            if !new{RestNotifications.disable();enabled=false;denied=false;return}
            guard !asking else{return};asking=true;Task{@MainActor in let ok=await RestNotifications.enable();enabled=ok;asking=false;denied = !ok;if ok{RestNotifications.sync(end:store.data.draft?.restEndsAt)}}
        })){Label("Avviso fine recupero",systemImage:"bell")}.tint(acid).disabled(asking).frame(minHeight:48)
        Text(denied ? "Autorizzazione non concessa. Puoi attivarla da Impostazioni iOS.":"Notifica locale facoltativa, anche con schermo bloccato.").font(.footnote).foregroundColor(subtle)}
    }
}
