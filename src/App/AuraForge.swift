import UIKit
import WebKit
import UserNotifications
import CoreMotion
import HealthKit
import CoreLocation
import MapKit
import AVFoundation
import Photos
import PDFKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = ForgeController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

final class ForgeController: UIViewController, WKScriptMessageHandlerWithReply, WKNavigationDelegate, UNUserNotificationCenterDelegate, CLLocationManagerDelegate {
    private var web: WKWebView!
    private let pedometer = CMPedometer()
    private let location = CLLocationManager()
    private var locationReply: ((Any?, String?) -> Void)?
    private var locationSearching = false
    private var locationPermissionReply: ((Any?, String?) -> Void)?
    private var locationTimeout: DispatchWorkItem?
    private var locationToken = UUID()
    private var bestFix: CLLocation?
    private var locationDiagnostic = false
    private let geocoder = CLGeocoder()
    private var activeSearches: [MKLocalSearch] = []
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private let lightFeedback = UIImpactFeedbackGenerator(style: .light)
    private let notificationFeedback = UINotificationFeedbackGenerator()

    private let health = HKHealthStore()
    private let notifications = UNUserNotificationCenter.current()
    private var persistedState: String? { try? String(contentsOf: stateURL, encoding: .utf8) }
    private var directory: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AuraForge", isDirectory: true) }
    private var stateURL: URL { directory.appendingPathComponent("state.json") }
    private var sessionURL: URL { directory.appendingPathComponent("session.json") }
    private var webDirectory: URL { Bundle.main.resourceURL!.appendingPathComponent("Web", isDirectory: true) }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.035, blue: 0.045, alpha: 1)
        notifications.delegate = self
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.distanceFilter = kCLDistanceFilterNone
        location.activityType = .other
        selectionFeedback.prepare(); lightFeedback.prepare(); notificationFeedback.prepare()

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let controller = config.userContentController
        controller.addScriptMessageHandler(self, contentWorld: .page, name: "forge")
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.isOpaque = false
        web.backgroundColor = view.backgroundColor
        web.scrollView.backgroundColor = view.backgroundColor
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
        ])
        loadApp()
        NotificationCenter.default.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(background), name: UIApplication.willResignActiveNotification, object: nil)
    }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    private func quote(_ string: String?) -> String {
        guard let string = string, let data = try? JSONEncoder().encode(string), let value = String(data: data, encoding: .utf8) else { return "null" }
        return value
    }
    private func loadApp() {
        let scripts = web.configuration.userContentController
        scripts.removeAllUserScripts()
        let session = try? String(contentsOf: sessionURL, encoding: .utf8)
        #if HEALTHKIT
        let healthAvailable = "true"
        #else
        let healthAvailable = "false"
        #endif
        let source = "window.__forgeState=\(quote(persistedState));window.__forgeSession=\(quote(session));window.__forgeHealth=\(healthAvailable);"
        scripts.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web.loadFileURL(webDirectory.appendingPathComponent("index.html"), allowingReadAccessTo: webDirectory)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loadApp() }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        if url.isFileURL && url.standardizedFileURL.path.hasPrefix(webDirectory.standardizedFileURL.path + "/") { decisionHandler(.allow); return }
        if url.scheme == "about" { decisionHandler(.allow); return }
        decisionHandler(.cancel)
        if navigationAction.navigationType == .linkActivated, url.scheme == "https" { UIApplication.shared.open(url) }
    }
    @objc private func resume() { selectionFeedback.prepare(); lightFeedback.prepare(); notificationFeedback.prepare(); web?.evaluateJavaScript("window.forgeResume?.()", completionHandler: nil) }
    @objc private func background() { if locationReply != nil { finishLocation(nil, "Ricerca sospesa") }; web?.evaluateJavaScript("window.forgePersist?.()", completionHandler: nil) }
    private func persist(_ string: String, at url: URL) throws {
        guard let data = string.data(using: .utf8), data.count <= 50_000_000 else { throw NSError(domain: "AuraForge", code: 1, userInfo: [NSLocalizedDescriptionKey: "Archivio troppo grande"]) }
        _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.isFileURL == true,
              let m = message.body as? [String: Any], let type = m["type"] as? String else { replyHandler(nil, "Richiesta non valida"); return }
        switch type {
        case "save", "session":
            guard let string = m["json"] as? String else { replyHandler(nil, "Dati non validi"); return }
            do { try persist(string, at: type == "save" ? stateURL : sessionURL); replyHandler(true, nil) }
            catch { replyHandler(nil, "Salvataggio non riuscito: \(error.localizedDescription)") }
        case "groq":
            guard let key = m["key"] as? String, key.hasPrefix("gsk_"), let body = m["body"] as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: body), data.count < 8_000_000 else { replyHandler(nil,"Richiesta AI non valida"); return }
            var request = URLRequest(url: URL(string: "https://api.groq.com/openai/v1/chat/completions")!)
            request.httpMethod = "POST"; request.httpBody = data; request.timeoutInterval = 22
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: request) { data, response, error in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let payload = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? ["error": ["message": error?.localizedDescription ?? "Risposta non valida"]]
                DispatchQueue.main.async { replyHandler(["status": status, "data": payload], nil) }
            }.resume()
        case "haptic":
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { replyHandler(nil,"App non disponibile"); return }
                switch m["style"] as? String {
                case "success": self.notificationFeedback.notificationOccurred(.success); self.notificationFeedback.prepare()
                case "light": self.lightFeedback.impactOccurred(); self.lightFeedback.prepare()
                default: self.selectionFeedback.selectionChanged(); self.selectionFeedback.prepare()
                }
                replyHandler(true,nil)
            }
        case "mediaPermission":
            if m["kind"] as? String == "camera" {
                guard UIImagePickerController.isSourceTypeAvailable(.camera) else { replyHandler(nil,"Fotocamera non disponibile"); return }
                AVCaptureDevice.requestAccess(for:.video) { granted in DispatchQueue.main.async { replyHandler(["granted":granted],nil) } }
            } else if m["kind"] as? String == "photos" {
                PHPhotoLibrary.requestAuthorization(for:.readWrite) { status in DispatchQueue.main.async { replyHandler(["granted":status == .authorized,"limited":status == .limited],nil) } }
            } else { replyHandler(nil,"Permesso non valido") }
        case "locationPermission":
            guard locationPermissionReply == nil else { replyHandler(nil,"Richiesta in corso"); return }
            if location.authorizationStatus == .notDetermined {
                locationPermissionReply = replyHandler
                location.requestWhenInUseAuthorization()
            } else { replyHandler(locationPermissionStatus(),nil) }
        case "permissions": requestNotifications(replyHandler)
        case "notificationStatus": notificationStatus(replyHandler)
        case "openSettings":
            guard let url = URL(string: UIApplication.openSettingsURLString) else { replyHandler(false,nil); return }
            UIApplication.shared.open(url,options:[:]) { opened in replyHandler(opened,nil) }
        case "pdfText":
            guard let encoded = m["base64"] as? String, encoded.count < 12_000_000, let data = Data(base64Encoded:encoded), let pdf = PDFDocument(data:data) else { replyHandler(nil,"PDF non leggibile"); return }
            let text = (0..<min(pdf.pageCount,30)).compactMap { pdf.page(at:$0)?.string }.joined(separator:"\n")
            replyHandler(["text":String(text.prefix(12000))],nil)
        case "rest":
            notifications.removePendingNotificationRequests(withIdentifiers: ["forge.rest"])
            guard let ms = m["end"] as? Double, ms/1000 > Date().timeIntervalSince1970 else { replyHandler(true,nil); return }
            let content = UNMutableNotificationContent(); content.title = "Recupero terminato"; content.body = "Prossima serie."; if m["sound"] as? Bool != false { content.sound = .default }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, ms/1000-Date().timeIntervalSince1970), repeats: false)
            scheduleNotification(UNNotificationRequest(identifier:"forge.rest", content:content, trigger:trigger),reply:replyHandler)
        case "reminders":
            let ids = (0...6).map { "forge.workout.\($0)" }
            notifications.removePendingNotificationRequests(withIdentifiers:ids)
            guard let days = m["days"] as? [Int], let hour = m["hour"] as? Int, let minute = m["minute"] as? Int, (0...23).contains(hour), (0...59).contains(minute) else { replyHandler(true,nil); return }
            let group = DispatchGroup()
            var allScheduled = true
            for day in Set(days.filter { (0...6).contains($0) }) {
                var date = DateComponents(); date.weekday = day+1; date.hour = hour; date.minute = minute
                let content = UNMutableNotificationContent(); content.title="AURAFORGE"; content.body="È il momento di allenarti."; if m["sound"] as? Bool != false { content.sound = .default }
                group.enter(); scheduleNotification(UNNotificationRequest(identifier: "forge.workout.\(day)",content:content,trigger:UNCalendarNotificationTrigger(dateMatching:date,repeats:true))) { result,_ in if result as? Bool != true { allScheduled = false }; group.leave() }
            }
            group.notify(queue:.main) { replyHandler(allScheduled,nil) }
        case "nearbyPlaces", "currentAddress":
            guard locationReply == nil else { replyHandler(nil,"Ricerca già in corso"); return }
            guard location.authorizationStatus == .authorizedWhenInUse || location.authorizationStatus == .authorizedAlways else { replyHandler(nil,"Attiva la posizione nelle impostazioni"); return }
            guard location.accuracyAuthorization == .fullAccuracy else { replyHandler(nil,"Attiva Posizione precisa in Impostazioni iPhone"); return }
            locationReply = replyHandler
            locationDiagnostic = type == "currentAddress"
            bestFix = nil
            locationToken = UUID()
            let token = locationToken
            let timeout = DispatchWorkItem { [weak self] in
                guard let self = self, self.locationToken == token, self.locationReply != nil else { return }
                if !self.locationSearching, let best = self.bestFix, best.horizontalAccuracy <= 100 {
                    self.processFix(best)
                } else { self.finishLocation(nil,"Segnale GPS insufficiente. Riprova vicino a una finestra o all’aperto.") }
            }
            locationTimeout = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 18, execute: timeout)
            location.startUpdatingLocation()
        case "weeklyCheckReminder":
            var date = DateComponents(); date.weekday = 1; date.hour = 18; date.minute = 0
            let content = UNMutableNotificationContent(); content.title = "AuraForge · Check-in"; content.body = "Se vuoi, registra il tuo percorso della settimana."; content.sound = .default
            scheduleNotification(UNNotificationRequest(identifier:"forge.checkin",content:content,trigger:UNCalendarNotificationTrigger(dateMatching:date,repeats:true)),reply:replyHandler)
        case "steps": readSteps(useHealth:m["health"] as? Bool == true, reply: replyHandler)
        case "share":
            guard let json = m["json"] as? String else { replyHandler(nil,"Backup non valido"); return }
            do {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("AuraForge-backup.json")
                try Data(json.utf8).write(to:url,options:.atomic)
                let share = UIActivityViewController(activityItems:[url], applicationActivities:nil)
                share.popoverPresentationController?.sourceView = view; share.popoverPresentationController?.sourceRect = CGRect(x:view.bounds.midX,y:view.bounds.midY,width:1,height:1)
                present(share,animated:true); replyHandler(true,nil)
            } catch { replyHandler(nil,error.localizedDescription) }
        default: replyHandler(nil,"Funzione non disponibile")
        }
    }
    private func locationPermissionStatus() -> [String:Bool] {
        let granted = location.authorizationStatus == .authorizedAlways || location.authorizationStatus == .authorizedWhenInUse
        return ["granted":granted,"precise":granted && location.accuracyAuthorization == .fullAccuracy]
    }
    private func finishLocation(_ result: Any?, _ error: String?) {
        let callback = locationReply
        locationReply = nil; locationSearching = false; bestFix = nil
        locationToken = UUID(); locationTimeout?.cancel(); locationTimeout = nil
        location.stopUpdatingLocation()
        activeSearches.forEach { $0.cancel() }; activeSearches.removeAll(); geocoder.cancelGeocode()
        callback?(result,error)
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus != .notDetermined, let callback = locationPermissionReply {
            locationPermissionReply = nil; callback(locationPermissionStatus(),nil)
        }
        if locationReply != nil && (manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted || manager.accuracyAuthorization == .reducedAccuracy) {
            finishLocation(nil,"Posizione precisa non autorizzata")
        }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard locationReply != nil, !locationSearching else { return }
        if (error as? CLError)?.code == .locationUnknown { return }
        finishLocation(nil,error.localizedDescription)
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard locationReply != nil, !locationSearching else { return }
        for fix in locations where fix.horizontalAccuracy >= 0 && abs(fix.timestamp.timeIntervalSinceNow) <= 10 {
            if bestFix == nil || fix.horizontalAccuracy < bestFix!.horizontalAccuracy { bestFix = fix }
        }
        if let best = bestFix, best.horizontalAccuracy <= 15 { processFix(best) }
    }
    private func processFix(_ center: CLLocation) {
        guard locationDiagnostic else { searchPlaces(at:center); return }
        guard locationReply != nil, !locationSearching else { return }
        locationSearching = true; location.stopUpdatingLocation(); locationTimeout?.cancel()
        let token = locationToken
        let timeout = DispatchWorkItem { [weak self] in
            guard let self = self, self.locationToken == token, self.locationReply != nil else { return }
            self.finishLocation(self.fixPayload(center, address:nil),nil)
        }
        locationTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline:.now()+10,execute:timeout)
        geocoder.reverseGeocodeLocation(center, preferredLocale: Locale(identifier:"it_IT")) { [weak self] marks,_ in
            DispatchQueue.main.async {
                guard let self = self, self.locationToken == token, self.locationReply != nil else { return }
                let p = marks?.first
                let street = [p?.thoroughfare,p?.subThoroughfare].compactMap{$0}.joined(separator:" ")
                let city = [p?.postalCode,p?.locality].compactMap{$0}.joined(separator:" ")
                let address = [street,city,p?.country ?? ""].filter{!$0.isEmpty}.joined(separator:", ")
                self.finishLocation(self.fixPayload(center,address:address.isEmpty ? nil : address),nil)
            }
        }
    }
    private func fixPayload(_ fix: CLLocation, address:String?) -> [String:Any] {
        ["latitude":fix.coordinate.latitude,"longitude":fix.coordinate.longitude,"accuracy":fix.horizontalAccuracy,"timestamp":fix.timestamp.timeIntervalSince1970*1000,"address":address ?? ""]
    }
    private func scheduleNotification(_ request: UNNotificationRequest,reply: @escaping (Any?,String?)->Void) {
        notifications.getNotificationSettings { settings in
            let status = settings.authorizationStatus
            guard status == .authorized || status == .provisional || status == .ephemeral else { DispatchQueue.main.async { reply(false,nil) }; return }
            self.notifications.add(request) { error in DispatchQueue.main.async { reply(error == nil,nil) } }
        }
    }
    private func notificationPayload(_ status: UNAuthorizationStatus) -> [String:Any] {
        let granted = status == .authorized || status == .provisional || status == .ephemeral
        return ["granted":granted,"status":granted ? "authorized" : status == .denied ? "denied" : "notDetermined"]
    }
    private func notificationStatus(_ reply: @escaping (Any?,String?)->Void) {
        notifications.getNotificationSettings { settings in DispatchQueue.main.async { reply(self.notificationPayload(settings.authorizationStatus),nil) } }
    }
    private func requestNotifications(_ reply: @escaping (Any?,String?)->Void) {
        notifications.getNotificationSettings { settings in
            DispatchQueue.main.async {
                guard settings.authorizationStatus == .notDetermined else { reply(self.notificationPayload(settings.authorizationStatus),nil); return }
                self.notifications.requestAuthorization(options:[.alert,.sound,.badge]) { granted,error in
                    DispatchQueue.main.async {
                        if let error = error as NSError? { reply(["granted":false,"status":"unavailable","code":error.code,"domain":error.domain],nil) }
                        else { reply(["granted":granted,"status":granted ? "authorized" : "denied"],nil) }
                    }
                }
            }
        }
    }
    private func searchPlaces(at center: CLLocation) {
        guard locationReply != nil, !locationSearching else { return }
        locationSearching = true
        location.stopUpdatingLocation()
        locationTimeout?.cancel()
        let token = locationToken
        let timeout = DispatchWorkItem { [weak self] in
            guard let self = self, self.locationToken == token, self.locationReply != nil else { return }
            var result = self.fixPayload(center,address:nil); result["places"] = [[String:Any]](); result["mapsUnavailable"] = true; self.finishLocation(result,nil)
        }
        locationTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline:.now()+15,execute:timeout)
        let region = MKCoordinateRegion(center:center.coordinate,latitudinalMeters:1200,longitudinalMeters:1200)
        let group = DispatchGroup()
        var places: [[String:Any]] = []
        var succeeded = false
        for (query,kind) in [("Palestra","gym"),("Fast food","food")] {
            let request = MKLocalSearch.Request(); request.naturalLanguageQuery = query; request.region = region; request.resultTypes = .pointOfInterest
            let search = MKLocalSearch(request:request); activeSearches.append(search)
            group.enter()
            search.start { [weak self] result,error in
                DispatchQueue.main.async {
                    defer { group.leave() }
                    guard let self = self, self.locationToken == token, self.locationReply != nil else { return }
                    if let result = result {
                        succeeded = true
                        for item in result.mapItems {
                            guard let name = item.name, let point = item.placemark.location else { continue }
                            let distance = center.distance(from:point)
                            guard distance <= 600 else { continue }
                            let id = "\(kind)|\(name.lowercased())|\(Int((point.coordinate.latitude*10000).rounded()))|\(Int((point.coordinate.longitude*10000).rounded()))"
                            places.append(["id":id,"name":name,"kind":kind,"distance":Int(distance.rounded()),"latitude":point.coordinate.latitude,"longitude":point.coordinate.longitude])
                        }
                    }
                }
            }
        }
        group.notify(queue:.main) { [weak self] in
            guard let self = self, self.locationToken == token, self.locationReply != nil else { return }
            if !succeeded { var result = self.fixPayload(center,address:nil); result["places"] = [[String:Any]](); result["mapsUnavailable"] = true; self.finishLocation(result,nil); return }
            var seen = Set<String>()
            let sorted = places.sorted { ($0["distance"] as? Int ?? 0) < ($1["distance"] as? Int ?? 0) }.filter { seen.insert($0["id"] as? String ?? "").inserted }
            var result = self.fixPayload(center,address:nil); result["places"] = Array(sorted.prefix(12)); self.finishLocation(result,nil)
        }
    }
    private func readSteps(useHealth: Bool, reply: @escaping (Any?, String?) -> Void) {
        let start = Calendar.current.startOfDay(for: Date())
        #if HEALTHKIT
        if useHealth {
            guard HKHealthStore.isHealthDataAvailable(), let type = HKQuantityType.quantityType(forIdentifier:.stepCount) else { reply(nil,"Apple Salute non disponibile"); return }
            health.requestAuthorization(toShare: [], read:[type]) { [weak self] success, error in
                guard let self = self, success else { DispatchQueue.main.async { reply(nil,error?.localizedDescription ?? "Accesso non disponibile") }; return }
                let predicate = HKQuery.predicateForSamples(withStart:start,end:Date(),options:.strictStartDate)
                let query = HKStatisticsQuery(quantityType:type,quantitySamplePredicate:predicate,options:.cumulativeSum) { _,result,error in
                    DispatchQueue.main.async { if let count = result?.sumQuantity()?.doubleValue(for:.count()) { reply(["steps":Int(count),"source":"health"],nil) } else { reply(nil,error?.localizedDescription ?? "Nessun dato disponibile") } }
                }; self.health.execute(query)
            }; return
        }
        #else
        if useHealth { reply(nil,"La firma non include Apple Salute. Usa i passi iPhone."); return }
        #endif
        guard CMPedometer.isStepCountingAvailable() else { reply(nil,"Contapassi non disponibile"); return }
        pedometer.queryPedometerData(from:start,to:Date()) { result,error in
            DispatchQueue.main.async { if let result = result { reply(["steps":result.numberOfSteps.intValue,"source":"motion"],nil) } else { reply(nil,error?.localizedDescription ?? "Accesso al movimento non disponibile") } }
        }
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter, willPresent notification:UNNotification, withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void) {
        // Rest timer already has a visible in-app countdown; avoid duplicate banners.
        completionHandler(notification.request.identifier == "forge.rest" ? [] : [.banner,.sound])
    }
}
