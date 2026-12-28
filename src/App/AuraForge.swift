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
import Security
import WidgetKit
import ActivityKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--axios-keychain-write") || ProcessInfo.processInfo.arguments.contains("--axios-keychain-read") {
            let service="it.auraforge.axios.qa"
            let fixture=["school":"00000000000","user":"fixture-only","password":"fixture-not-a-real-password"]
            let write=ProcessInfo.processInfo.arguments.contains("--axios-keychain-write")
            if write { AxiosCredentials.clear(service:service) }
            let passed = write ? AxiosCredentials.save(fixture,service:service) && AxiosCredentials.load(service:service)==fixture : AxiosCredentials.load(service:service)==fixture
            print("AXIOS_KEYCHAIN_QA passed=\(passed) status=\(AxiosCredentials.lastStatus)")
            if !write { AxiosCredentials.clear(service:service) }
            let controller=UIViewController()
            controller.view.backgroundColor = .systemBackground
            let label=UILabel();label.text=passed ? "KEYCHAIN_OK" : "KEYCHAIN_FAILED"
            label.accessibilityIdentifier="axios.keychain.result"
            label.translatesAutoresizingMaskIntoConstraints=false
            controller.view.addSubview(label)
            NSLayoutConstraint.activate([label.centerXAnchor.constraint(equalTo:controller.view.centerXAnchor),label.centerYAnchor.constraint(equalTo:controller.view.centerYAnchor)])
            window.rootViewController=controller;window.makeKeyAndVisible();self.window=window
            return true
        }
        #endif
        window.rootViewController = ForgeController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

// WKUserContentController retains its registered handlers for the lifetime
// of the web view. The controller owns that view, so use a weak forwarding hop.
@MainActor
private final class ForgeMessageHandler: NSObject, WKScriptMessageHandlerWithReply {
    weak var owner: ForgeController?
    init(_ owner: ForgeController) { self.owner = owner; super.init() }
    func userContentController(_ content: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard let owner else { replyHandler(nil,"App non disponibile"); return }
        owner.userContentController(content, didReceive: message, replyHandler: replyHandler)
    }
}

final class ForgeController: UIViewController, WKNavigationDelegate, UNUserNotificationCenterDelegate, CLLocationManagerDelegate {
    private var web: WKWebView!
    private var glassDock: UIView?

    private var axiosWorker: AxiosAutoController?
    private let pedometer = CMPedometer()
    private let location = CLLocationManager()
    private let backgroundLocation = CLLocationManager()
    private var backgroundFix: CLLocation?
    private var backgroundRequested: Bool {
        get { UserDefaults.standard.bool(forKey:"forge.backgroundGPS") }
        set { UserDefaults.standard.set(newValue,forKey:"forge.backgroundGPS") }
    }
    private var backgroundPlaceAlerts: Bool {
        get { UserDefaults.standard.bool(forKey:"forge.backgroundPlaceAlerts") }
        set { UserDefaults.standard.set(newValue,forKey:"forge.backgroundPlaceAlerts") }
    }
    private let homeRegionPrefix = "forge.zone.home."
    private let gymRegionPrefix = "forge.zone.gym."
    private let homeNoticePrefix = "forge.home."
    private var homeEntries: [String:Date] = UserDefaults.standard.dictionary(forKey:"forge.homeEntries") as? [String:Date] ?? [:] {
        didSet { UserDefaults.standard.set(homeEntries,forKey:"forge.homeEntries") }
    }
    private var gymInside: Set<String> = []
    private var lastGymNotice: Date = .distantPast

    private var homeEntered: Date? { homeEntries.values.min() }
    private struct CoachZone {
        let id: String
        let name: String
        let kind: String
        let center: CLLocationCoordinate2D
        var regionID: String { "forge.zone." + kind + "." + id }
    }
    private var coachZones: [CoachZone] {
        (UserDefaults.standard.array(forKey:"forge.coachZones") as? [[String:Any]] ?? []).compactMap { row in
            guard let id = row["id"] as? String, let name = row["name"] as? String,
                  let kind = row["kind"] as? String, ["home","gym"].contains(kind),
                  let lat = row["latitude"] as? Double, let lon = row["longitude"] as? Double else { return nil }
            let center = CLLocationCoordinate2D(latitude:lat,longitude:lon)
            guard CLLocationCoordinate2DIsValid(center) else { return nil }
            return CoachZone(id:id,name:name,kind:kind,center:center)
        }
    }
    private var foodCandidate: (key: String, since: Date)?
    private var foodAlerts: Bool { UserDefaults.standard.bool(forKey:"forge.foodAlerts") }
    private var lastPlaceScan = Date.distantPast
    private var backgroundSearch: MKLocalSearch?
    private var locationReply: ((Any?, String?) -> Void)?
    private var locationSearching = false
    private var locationPermissionReply: ((Any?, String?) -> Void)?
    private enum ReminderScope: Hashable {
        case rest, life, weekly, home, gym, food
        var owns: (String) -> Bool {
            switch self {
            case .rest: return { $0 == "forge.rest" }
            case .life: return { $0.hasPrefix("forge.life.") }
            case .weekly: return { $0.hasPrefix("forge.workout.") }
            case .home: return { $0.hasPrefix("forge.home.") }
            case .gym: return { $0 == "forge.knownGym" || $0 == "forge.nearbyGym" }
            case .food: return { $0 == "forge.foodCheckin" }
            }
        }
    }
    private struct ReminderBatch {
        let requests: [UNNotificationRequest]
        let reply: (Any?, String?) -> Void
    }
    private var reminderBatches = ForgeLatestBatchQueue<ReminderScope, ReminderBatch>()
    private var locationTimeout: DispatchWorkItem?
    private var locationToken = UUID()
    private var bestFix: CLLocation?
    private enum LocationRequest { case nearby, address, coordinates }
    private var locationRequest = LocationRequest.nearby
    private var workoutNotificationRoute: String?
    private let geocoder = CLGeocoder()
    private var activeSearches: [MKLocalSearch] = []
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private let lightFeedback = UIImpactFeedbackGenerator(style: .light)
    private let notificationFeedback = UINotificationFeedbackGenerator()

    #if HEALTHKIT
    private let health = HKHealthStore()
    #endif
    private let notifications = UNUserNotificationCenter.current()
    #if DEBUG
    /// XCTest-only isolated archive. Require a UUID to avoid reusing fixtures
    /// from another test run; invalid or missing IDs never select this mode.
    private static let persistenceQAToken: UUID? = {
        let prefix = "--forge-persistence-qa="
        guard let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }) else { return nil }
        return UUID(uuidString:String(arg.dropFirst(prefix.count)))
    }()
    #endif
    private var isSyntheticUIFixture: Bool {
        #if DEBUG
        return ForgeController.persistenceQAToken != nil || ProcessInfo.processInfo.arguments.contains("--forge-ui-qa")
        #else
        return false
        #endif
    }
    private let archive: ForgeArchive = {
        var name = "AuraForge"
        #if DEBUG
        if let token = ForgeController.persistenceQAToken {
            name = "AuraForge-UITest-Persistence-" + token.uuidString
        } else if ProcessInfo.processInfo.arguments.contains("--forge-ui-qa") { name = "AuraForge-UITest" }
        #endif
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if DEBUG
        if ForgeController.persistenceQAToken != nil || ProcessInfo.processInfo.arguments.contains("--forge-ui-qa") {
            let fixtureVault = ForgeVault(insert:{ _ in throw CocoaError(.fileWriteNoPermission) },lookup:{ _ in nil },remove:{ _ in })
            return ForgeArchive(directory:folder.appendingPathComponent(name,isDirectory:true),vault:fixtureVault)
        }
        #endif
        return ForgeArchive(directory: folder.appendingPathComponent(name, isDirectory: true), vault: .device)
    }()
    private var directory: URL { archive.directory }
    private var loadRevision = 0
    private var restoring = false
    private let aiSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 25
        return URLSession(configuration: config)
    }()
    private var bundledWebDirectory: URL { Bundle.main.resourceURL!.appendingPathComponent("Web", isDirectory: true) }
    private lazy var webUpdater = ForgeWebUpdater(
        root: FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("AuraForgeWebUpdates",isDirectory:true),
        bundled: bundledWebDirectory,
        nativeVersion: Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "2.4.1",
        nativeBuild: Int(Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "") ?? 83
    )
    private var webDirectory: URL { isSyntheticUIFixture ? bundledWebDirectory : webUpdater.webDirectory }
    private var updateTrialTimer: DispatchWorkItem?
    private func rejectUpdateTrial() {
        guard !isSyntheticUIFixture, webUpdater.trial != nil else { return }
        updateTrialTimer?.cancel(); updateTrialTimer=nil
        webUpdater.rejectTrial()
        loadApp()
        if presentedViewController == nil {
            let alert = UIAlertController(title:"Aggiornamento non applicato",message:"La versione precedente e i tuoi dati sono stati conservati.",preferredStyle:.alert)
            alert.addAction(UIAlertAction(title:"OK",style:.default));present(alert,animated:true)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.035, blue: 0.045, alpha: 1)
        if !isSyntheticUIFixture {
        notifications.delegate = self
        let open = UNNotificationAction(identifier:"FORGE_OPEN_WORKOUT",title:"Apri scheda",options:.foreground)
        let snooze = UNNotificationAction(identifier:"FORGE_SNOOZE",title:"Rimanda di 30 min",options:[])
        let replan = UNNotificationAction(identifier:"FORGE_REPLAN",title:"Riprogramma",options:.foreground)
        notifications.setNotificationCategories([UNNotificationCategory(
            identifier:"FORGE_WORKOUT",actions:[open,snooze,replan],intentIdentifiers:[],options:[]
        )])
        location.delegate = self
        backgroundLocation.delegate = self
        backgroundLocation.desiredAccuracy = kCLLocationAccuracyHundredMeters
        backgroundLocation.distanceFilter = 100
        backgroundLocation.activityType = .other
        backgroundLocation.pausesLocationUpdatesAutomatically = true
        backgroundLocation.showsBackgroundLocationIndicator = true
        updateBackgroundLocation()
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.distanceFilter = kCLDistanceFilterNone
        location.activityType = .other
        }
        selectionFeedback.prepare(); lightFeedback.prepare(); notificationFeedback.prepare()

        let config = WKWebViewConfiguration()
        #if DEBUG
        // Relaunch cannot recover the fixture from WebKit storage; only the
        // native archive can carry the test edit into a new app process.
        config.websiteDataStore = ForgeController.persistenceQAToken == nil ? .default() : .nonPersistent()
        #else
        config.websiteDataStore = .default()
        #endif
        let controller = config.userContentController
        controller.addScriptMessageHandler(ForgeMessageHandler(self), contentWorld: .page, name: "forge")
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.isOpaque = false
        web.backgroundColor = view.backgroundColor
        web.scrollView.backgroundColor = view.backgroundColor
        web.scrollView.bounces = false
        web.scrollView.keyboardDismissMode = .interactive
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
        ])
        if #available(iOS 26.0, *) {
            let dock = ForgeGlassDock(iconDirectory: webDirectory.appendingPathComponent("icons"))
            dock.isHidden = true
            dock.onSelection = { [weak self] id in
                guard let self = self else { return }
                self.web.evaluateJavaScript("window.forgeNativeDockSelect?.(\(self.quote(id)))")
            }
            dock.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(dock)
            NSLayoutConstraint.activate([
                dock.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                dock.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                dock.topAnchor.constraint(equalTo: view.topAnchor),
                dock.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            dock.install(in: self)
            glassDock = dock
        }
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
        loadRevision += 1
        let revision = loadRevision
        glassDock?.isHidden = true
        let store = archive
        store.queue.async {
            let result = Result { try store.load() }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.loadRevision == revision else { return }
                switch result {
                case let .success(pair):
                    self.startWebApp(state: pair.0, savedSession: pair.1)
                case .failure:
                    let alert = UIAlertController(title:"Archivio non disponibile", message:"I dati esistenti sono protetti. Sblocca iPhone e riprova. Se il problema persiste, conserva l’app e il backup.", preferredStyle:.alert)
                    alert.addAction(UIAlertAction(title:"Riprova",style:.default) { [weak self] _ in self?.loadApp() })
                    self.present(alert, animated: true)
                }
            }
        }
    }

    private func startWebApp(state: String?, savedSession: String?) {
        let scripts = web.configuration.userContentController
        scripts.removeAllUserScripts()
        var session = savedSession
        #if HEALTHKIT
        let healthAvailable = "true"
        #else
        let healthAvailable = "false"
        #endif
        let nativeGlass = glassDock != nil ? "true" : "false"
        glassDock?.isHidden = true
        var initialState = state
        var uiQA = false
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--forge-ui-qa") {
            uiQA = true
            session = nil
            initialState = #"{"schema":1,"onboardingCompleted":true,"meals":[],"targets":{"kcal":2100,"protein":170,"carbs":225,"fat":58},"settings":{"liquidGlass":true,"locationConsent":false,"coachLocationConsent":false,"sound":false,"vibration":false},"life":{"reminderPermissionAskedV211":true},"steps":4230}"#
            if ProcessInfo.processInfo.arguments.contains("--forge-ui-qa-long-workout"),
               let bytes = initialState?.data(using: .utf8),
               var fixture = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any] {
                let day = Calendar.current.component(.weekday, from: Date()) - 1
                let exercises: [[String: Any]] = (1...15).map { index in
                    ["name": "Panca piana serie \(index)", "sets": 3, "reps": 8, "weight": 0, "rest": 90, "icon": "bench"]
                }
                let session: [String: Any] = ["id": "qa-panca", "name": "Allenamento di prova", "duration": "60 min", "ex": exercises]
                fixture["gymPlan"] = ["days": [day], "place": "palestra", "minutes": 60, "daysMap": [String(day): session]]
                if let data = try? JSONSerialization.data(withJSONObject: fixture) {
                    initialState = String(data: data, encoding: .utf8)
                }
            }
        }
        if ForgeController.persistenceQAToken != nil,
           state == nil, ProcessInfo.processInfo.arguments.contains("--forge-persistence-seed") {
            // Only initial launch can seed. A failed/missing native archive on
            // relaunch uses normal onboarding and will fail the persistence test.
            initialState = #"{"schema":1,"name":"","onboardingCompleted":true,"meals":[],"targets":{"kcal":2100,"protein":170,"carbs":225,"fat":58},"settings":{"liquidGlass":true,"locationConsent":false,"coachLocationConsent":false,"sound":false,"vibration":false,"autoSteps":false,"reminders":false},"life":{"reminderPermissionAskedV211":true},"steps":4230}"#
            session = nil
        }
        #endif
        let trial = !isSyntheticUIFixture && webUpdater.trial != nil
        let source = "window.__forgeUpdater=true;window.__forgeUpdateTrial=\(trial);window.__forgeUIQA=\(uiQA);window.__forgeNativeGlass=\(nativeGlass);window.__forgeState=\(quote(initialState));window.__forgeSession=\(quote(session));window.__forgeHealth=\(healthAvailable);window.__forgeNativeExtras=true;window.__forgeLiquidNativeV2=true;window.__forgeSystemTabBar=true;"
        scripts.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web.loadFileURL(webDirectory.appendingPathComponent("index.html"), allowingReadAccessTo: webDirectory)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { deliverWorkoutRoute() }
    private func deliverWorkoutRoute() {
        guard let route = workoutNotificationRoute, let web = web else { return }
        web.evaluateJavaScript("(typeof window.forgeNotificationAction === 'function') && window.forgeNotificationAction(\(quote(route)))") { [weak self] result, _ in
            guard result as? Bool == true, self?.workoutNotificationRoute == route else { return }
            self?.workoutNotificationRoute = nil
        }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { if !isSyntheticUIFixture && webUpdater.trial != nil { rejectUpdateTrial() } else { loadApp() } }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showWebLoadError(error)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showWebLoadError(error)
    }
    private func showWebLoadError(_ error: Error) {
        // The delegate intentionally cancels non-app navigations and reloads.
        // Cancellation must not present a fatal-load alert.
        let failure = error as NSError
        if !(failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled), !isSyntheticUIFixture, webUpdater.trial != nil { rejectUpdateTrial(); return }
        guard !(failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled),
              presentedViewController == nil else { return }
        glassDock?.isHidden = true
        let alert = UIAlertController(title:"Impossibile aprire AuraForge", message:"I dati non sono stati eliminati. Riprova a caricare l’app.", preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:"Riprova",style:.default) { [weak self] _ in self?.loadApp() })
        present(alert,animated:true)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        if navigationAction.targetFrame?.isMainFrame == true && isAppDocument(url) {
            // A plain reload would reinject the original launch snapshot.
            if navigationAction.navigationType == .reload {
                decisionHandler(.cancel)
                loadApp()
                return
            }
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        if navigationAction.navigationType == .linkActivated, url.scheme == "https" { UIApplication.shared.open(url) }
    }
    private func isAppDocument(_ url: URL?) -> Bool {
        guard let url, url.isFileURL else { return false }
        return url.standardizedFileURL.path == webDirectory.appendingPathComponent("index.html").standardizedFileURL.path
    }
    @objc private func resume() { if !isSyntheticUIFixture { updateBackgroundLocation() };  selectionFeedback.prepare(); lightFeedback.prepare(); notificationFeedback.prepare(); web?.evaluateJavaScript("window.forgeResume?.()", completionHandler: nil); deliverWorkoutRoute() }
    @objc private func background() { if locationReply != nil { finishLocation(nil, "Ricerca sospesa") }; web?.evaluateJavaScript("window.forgePersist?.()", completionHandler: nil) }
    private func persist(_ string: String, at url: URL) throws {
        guard let data = string.data(using: .utf8), data.count <= 50_000_000 else { throw NSError(domain: "AuraForge", code: 1, userInfo: [NSLocalizedDescriptionKey: "Archivio troppo grande"]) }
        _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, isAppDocument(message.frameInfo.request.url),
              let m = message.body as? [String: Any], let type = m["type"] as? String else { replyHandler(nil, "Richiesta non valida"); return }
        // Fixture mode tests normal app rendering and the real native save/session
        // bridge, not actual accounts or system permissions. Refuse all
        // external/native side effects other than the two isolated disk writes
        // and native navigation. Release builds cannot enter fixture mode.
        if isSyntheticUIFixture {
            switch type {
            case "save","session","nativeGlassDock": break
            case "appUpdateCheck": replyHandler(["state":"current","version":"2.4.1","build":83],nil);return
            case "axiosDiagnostics": replyHandler(["linked":false,"credentialsSaved":false],nil);return
            case "axiosConnect","axiosRefresh": replyHandler(["status":"cancelled","linked":false,"credentialsSaved":false],nil);return
            case "backgroundGPSStatus": replyHandler(["enabled":false,"granted":false,"alerts":false,"precise":false],nil);return
            case "notificationStatus","permissions": replyHandler(["granted":false,"status":"denied"],nil);return
            case "locationPermission","mediaPermission": replyHandler(["granted":false,"precise":false],nil);return
            default: replyHandler(false,nil);return
            }
        }
        // A trial web release cannot mutate the native archive, Keychain,
        // reminders, or other native state before successful startup.
        if !isSyntheticUIFixture && webUpdater.trial != nil && !["appUpdateReady","nativeGlassDock"].contains(type) {
            replyHandler(false,nil); return
        }
        switch type {
        case "appUpdateCheck":
            Task { @MainActor in replyHandler(await webUpdater.check(),nil) }
        case "appUpdateInstall":
            guard !restoring, !webUpdater.busy else { replyHandler(nil,"Aggiornamento o salvataggio in corso"); return }
            Task { @MainActor in
                do {
                    try await webUpdater.install()
                    replyHandler(true,nil)
                    let timeout = DispatchWorkItem { [weak self] in self?.rejectUpdateTrial() }
                    updateTrialTimer = timeout
                    DispatchQueue.main.asyncAfter(deadline:.now()+20,execute:timeout)
                    // Reload with the confirmed native archive, not the old JS snapshot.
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.15) { [weak self] in self?.loadApp() }
                } catch { replyHandler(nil,error.localizedDescription) }
            }
        case "appUpdateReady":
            guard webUpdater.trial != nil else { replyHandler(true,nil); return }
            do {
                try webUpdater.confirmTrial()
                updateTrialTimer?.cancel(); updateTrialTimer=nil
                replyHandler(true,nil)
            } catch { replyHandler(nil,"Attivazione non riuscita");rejectUpdateTrial() }
        case "nativeGlassDock":
            guard #available(iOS 26.0, *), let dock = glassDock as? ForgeGlassDock else { replyHandler(false,nil); return }
            let visible = m["visible"] as? Bool == true
            dock.setHaptics(m["haptics"] as? Bool != false)
            dock.setIntensity(m["intensity"] as? Double ?? 55)
            dock.setSelected(m["selected"] as? String ?? "home")
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--forge-ui-qa"), let audit = m["glassAudit"] as? [String:Any] {
                dock.setGlassAudit(painted: audit["painted"] as? Int ?? 0, total: audit["total"] as? Int ?? 0, bubbleClean: audit["bubbleClean"] as? Bool ?? false)
            }
            #endif
            dock.setVisible(visible)
            if visible { view.bringSubviewToFront(dock) }
            replyHandler(true,nil)
        case "axiosConnect", "axiosRefresh":
            if type=="axiosConnect", m["credentials"] != nil, m["saveConsent"] as? Bool != true { replyHandler(nil,"Consenso necessario per il Portachiavi"); return }
            guard axiosWorker == nil, presentedViewController == nil else { replyHandler(nil,"Sincronizzazione già in corso"); return }
            let supplied = type == "axiosConnect" ? m["credentials"] as? [String:String] : nil
            let interactive = type == "axiosConnect" && supplied == nil
            if let supplied=supplied {
                guard AxiosCredentials.save(supplied), AxiosCredentials.load()==supplied else {
                    replyHandler(["status":"credentialStorageFailed","credentialsSaved":false,"linked":false,"issues":["Portachiavi (\(AxiosCredentials.lastStatus))"]],nil);return
                }
                // A newly supplied account must not reuse a previous user's portal URL.
                UserDefaults.standard.removeObject(forKey:"forge.axios.home")
                UserDefaults.standard.removeObject(forKey:"forge.axios.student")
            }
            guard interactive || UserDefaults.standard.string(forKey:"forge.axios.home") != nil || AxiosCredentials.load() != nil else { replyHandler(["status":"disconnected","credentialsSaved":false,"linked":false],nil); return }
            let worker = AxiosAutoController(interactive:interactive, credentials:supplied) { [weak self] value in
                guard let self=self else { return }
                if let current=self.axiosWorker, current.parent === self {
                    current.willMove(toParent:nil); current.view.removeFromSuperview(); current.removeFromParent()
                }
                self.axiosWorker=nil
                replyHandler(value,nil)
            }
            axiosWorker=worker
            if interactive {
                let nav=UINavigationController(rootViewController:worker)
                nav.modalPresentationStyle = .fullScreen
                present(nav,animated:true)
            } else {
                addChild(worker)
                worker.view.frame=view.bounds
                worker.view.autoresizingMask=[.flexibleWidth,.flexibleHeight]
                view.insertSubview(worker.view,belowSubview:web)
                worker.didMove(toParent:self)
            }
        case "axiosDisconnect":
            guard axiosWorker == nil else { replyHandler(nil,"Sincronizzazione in corso"); return }
            AxiosCredentials.clear()
            UserDefaults.standard.removeObject(forKey:"forge.axios.home")
            UserDefaults.standard.removeObject(forKey:"forge.axios.student")
            let data=WKWebsiteDataStore.default()
            data.fetchDataRecords(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes()) { records in
                let axios=records.filter { $0.displayName=="axioscloud.it" || $0.displayName.hasSuffix(".axioscloud.it") }
                data.removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),for:axios) { replyHandler(true,nil) }
            }
        case "axiosOpen":
            guard presentedViewController == nil else { replyHandler(nil,"Chiudi la finestra precedente"); return }
            let portal = AxiosPortalController(reply: replyHandler)
            let nav = UINavigationController(rootViewController: portal)
            nav.modalPresentationStyle = .fullScreen
            present(nav,animated:true)
        case "widgetSnapshot":
            DispatchQueue.main.async { replyHandler(ForgeNativeExtras.shared.widget(m),nil) }
        case "liveTimer":
            DispatchQueue.main.async { ForgeNativeExtras.shared.timer(m,reply:replyHandler) }
        case "reloadArchive":
            guard !restoring else { replyHandler(nil,"Ripristino in corso"); return }
            replyHandler(true,nil)
            DispatchQueue.main.async { [weak self] in self?.loadApp() }
        case "cloudStatus":
            DispatchQueue.main.async { ForgeNativeExtras.shared.cloudStatus(replyHandler) }
        case "cloudBackup":
            DispatchQueue.main.async { ForgeNativeExtras.shared.cloudBackup(m,reply:replyHandler) }
        case "cloudDisable":
            DispatchQueue.main.async { ForgeNativeExtras.shared.stopCloud(replyHandler) }
        case "cloudRestore":
            DispatchQueue.main.async { ForgeNativeExtras.shared.restoreCloud(replyHandler) }
        case "cloudRestoreCommit", "save", "session":
            guard !restoring, let string = m["json"] as? String else {
                replyHandler(nil,"Dati mancanti o ripristino in corso"); return
            }
            let restore = type == "cloudRestoreCommit"
            restoring = restore
            let store = archive
            var backgroundTask = UIBackgroundTaskIdentifier.invalid
            @MainActor func finishSave() {
                if backgroundTask != .invalid {
                    UIApplication.shared.endBackgroundTask(backgroundTask)
                    backgroundTask = .invalid
                }
            }
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName:"AuraForge.persist",expirationHandler:{ DispatchQueue.main.async { finishSave() } })
            store.queue.async {
                do {
                    let bytes = Data(string.utf8)
                    if type == "session" { try store.saveSession(bytes) }
                    else { try store.saveState(bytes, restore: restore) }
                    DispatchQueue.main.async {
                        finishSave()
                        if restore { self.restoring = false }
                        if type == "save" && !self.isSyntheticUIFixture { ForgeNativeExtras.shared.autoBackup(string) }
                        replyHandler(true, nil)
                    }
                } catch {
                    DispatchQueue.main.async {
                        finishSave()
                        if restore { self.restoring = false }
                        replyHandler(nil, "Salvataggio non riuscito: " + error.localizedDescription)
                    }
                }
            }
        case "groq":
            guard let supplied = m["key"] as? String, supplied.hasPrefix("gsk_"),
                  let body = m["body"] as? [String: Any], JSONSerialization.isValidJSONObject(body),
                  let data = try? JSONSerialization.data(withJSONObject: body), data.count < 8_000_000 else { replyHandler(nil,"Richiesta AI non valida"); return }
            let resolved = supplied.hasPrefix(ForgeVault.prefix) ? ForgeVault.fetch(supplied) : supplied
            guard let key = resolved, key.range(of: #"^gsk_[A-Za-z0-9_-]+$"#, options:.regularExpression) != nil else {
                replyHandler(["status":401,"data":["error":["message":"Reinserisci la chiave nelle impostazioni."]]],nil); return
            }
            var request = URLRequest(url: URL(string: "https://api.groq.com/openai/v1/chat/completions")!)
            request.httpMethod = "POST"; request.httpBody = data; request.timeoutInterval = 22
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            aiSession.dataTask(with: request) { data, response, _ in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let payload = forgeAIResponse(status: status, data: data)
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
                PHPhotoLibrary.requestAuthorization(for:.readWrite) { status in DispatchQueue.main.async { replyHandler(["granted":status == .authorized || status == .limited,"limited":status == .limited],nil) } }
            } else { replyHandler(nil,"Permesso non valido") }
        case "locationPermission":
            guard locationPermissionReply == nil else { replyHandler(nil,"Richiesta in corso"); return }
            if location.authorizationStatus == .notDetermined {
                locationPermissionReply = replyHandler
                location.requestWhenInUseAuthorization()
            } else { replyHandler(locationPermissionStatus(),nil) }
        case "backgroundGPS":
            let enable = m["enabled"] as? Bool == true
            backgroundRequested = enable
            backgroundPlaceAlerts = enable && m["alerts"] as? Bool == true
            if !enable {
                updateBackgroundLocation()
                replyHandler(backgroundGPSStatus(),nil)
            } else {
                updateBackgroundLocation()
                if backgroundLocation.authorizationStatus == .notDetermined || backgroundLocation.authorizationStatus == .authorizedWhenInUse {
                    backgroundLocation.requestAlwaysAuthorization()
                }
                replyHandler(backgroundGPSStatus(),nil)
            }
        case "coachZoneSearch":
            guard backgroundRequested, let raw = m["query"] as? String else { replyHandler(nil,"Attiva il coach in background"); return }
            let query = String(raw.trimmingCharacters(in:.whitespacesAndNewlines).prefix(160))
            guard query.count >= 3 else { replyHandler(nil,"Inserisci un indirizzo o nome"); return }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.resultTypes = [.address,.pointOfInterest]
            if let fix = backgroundFix, abs(fix.timestamp.timeIntervalSinceNow)<300 {
                request.region = MKCoordinateRegion(center:fix.coordinate,latitudinalMeters:50000,longitudinalMeters:50000)
            }
            let search = MKLocalSearch(request:request)
            search.start { [weak self] response,error in
                DispatchQueue.main.async {
                    guard let self = self, self.backgroundRequested else { replyHandler(nil,"Coach disattivato"); return }
                    if let error = error { replyHandler(nil,error.localizedDescription); return }
                    let results: [[String:Any]] = (response?.mapItems ?? []).prefix(10).compactMap { item in
                        let coordinate = item.placemark.coordinate
                        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
                        return ["name":item.name ?? "Luogo","address":item.placemark.title ?? "",
                                "latitude":coordinate.latitude,"longitude":coordinate.longitude]
                    }
                    replyHandler(results,nil)
                }
            }
        case "persistenceProbe":
            let probe = directory.appendingPathComponent("diagnostic-"+UUID().uuidString+".json")
            defer { try? FileManager.default.removeItem(at:probe) }
            do {
                let value = "{\"probe\":true}"
                try persist(value,at:probe)
                let verified = try String(contentsOf:probe,encoding:.utf8) == value
                replyHandler(verified,nil)
            } catch { replyHandler(nil,error.localizedDescription) }
        case "axiosDiagnostics":
            let linked = UserDefaults.standard.string(forKey:"forge.axios.home") != nil || AxiosCredentials.load() != nil
            replyHandler(["linked":linked,"credentialsSaved":AxiosCredentials.load() != nil],nil)
        case "contextualCoach":
            let defaults = UserDefaults.standard
            let incoming = Array((m["zones"] as? [[String:Any]] ?? []).prefix(16))
            var valid: [[String:Any]] = []
            var seen = Set<String>()
            let previous = coachZones
            for row in incoming {
                guard let id = row["id"] as? String, !id.isEmpty, id.count <= 80,
                      let name = row["name"] as? String, !name.isEmpty,
                      let kind = row["kind"] as? String, ["home","gym"].contains(kind),
                      let lat = row["latitude"] as? Double, let lon = row["longitude"] as? Double,
                      CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude:lat,longitude:lon)),
                      seen.insert(id).inserted else { continue }
                valid.append(["id":id,"name":String(name.prefix(80)),"kind":kind,"latitude":lat,"longitude":lon])
            }
            defaults.set(valid,forKey:"forge.coachZones")
            let unchanged = Set(coachZones.filter { zone in previous.contains { old in
                old.regionID == zone.regionID && abs(old.center.latitude-zone.center.latitude)<0.00001 && abs(old.center.longitude-zone.center.longitude)<0.00001
            }}.map { $0.regionID })
            homeEntries = homeEntries.filter { unchanged.contains($0.key) }
            gymInside = gymInside.intersection(unchanged)
            defaults.set(m["days"] as? [Int] ?? [],forKey:"forge.contextDays")
            defaults.set(m["completedDate"] as? String ?? "",forKey:"forge.contextCompleted")
            defaults.set(m["foodAlerts"] as? Bool == true,forKey:"forge.foodAlerts")
            let time = (m["homeStart"] as? String ?? "15:30").split(separator:":").compactMap { Int($0) }
            let minute = time.count == 2 && (12...19).contains(time[0]) && (0...59).contains(time[1]) ? time[0]*60+time[1] : 15*60+30
            defaults.set(minute,forKey:"forge.homeStart")
            defaults.set(max(15,min(180,m["homeStay"] as? Int ?? 60)),forKey:"forge.homeStay")
            defaults.set(m["sound"] as? Bool != false,forKey:"forge.contextSound")
            if !foodAlerts {
                foodCandidate = nil
                replaceReminders(.food,requests:[]) { _,_ in }
            }
            updateBackgroundLocation()
            replyHandler(true,nil)
        case "backgroundGPSStatus": replyHandler(backgroundGPSStatus(),nil)
        case "testNotification":
            let content = UNMutableNotificationContent()
            content.title = "AuraForge · Test notifiche"
            content.body = "Notifica nativa ricevuta."
            content.sound = .default
            scheduleNotification(UNNotificationRequest(identifier:"forge.test",content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:5,repeats:false)),reply:replyHandler)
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
            var requests: [UNNotificationRequest] = []
            if let ms = m["end"] as? Double, ms.isFinite {
                let delay = ms/1000 - Date().timeIntervalSince1970
                if delay > 0, delay <= 14400 {
                    let content = UNMutableNotificationContent()
                    let cardio = m["cardio"] as? Bool == true
                    content.title = cardio ? "Cardio terminato" : "Recupero terminato"
                    content.body = cardio ? "Sessione cardio completata." : "Prossima serie."
                    content.userInfo = ["cardio":cardio]
                    if m["sound"] as? Bool != false { content.sound = .default }
                    requests.append(UNNotificationRequest(identifier:"forge.rest",content:content,trigger:UNCalendarNotificationTrigger(dateMatching:Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second],from:Date(timeIntervalSince1970:ms/1000)),repeats:false)))
                }
            }
            replaceReminders(.rest, requests:requests, reply:replyHandler)
        case "lifeReminders":
            let entries = m["items"] as? [[String:Any]] ?? []
            var requests: [UNNotificationRequest] = []
            var seen = Set<String>()
            for item in entries.prefix(40) {
                guard let id = item["id"] as? String, !id.isEmpty, id.count <= 100,
                      let title = item["title"] as? String, let body = item["body"] as? String,
                      seen.insert(id).inserted else { continue }
                let trigger: UNNotificationTrigger
                if let ms = item["at"] as? Double {
                    let delay = ms / 1000 - Date().timeIntervalSince1970
                    guard ms.isFinite, delay > 0 else { continue }
                    // Calculate an absolute calendar trigger so queue delays do not shift events.
                    let components = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second],from:Date(timeIntervalSince1970:ms/1000))
                    trigger = UNCalendarNotificationTrigger(dateMatching:components,repeats:false)
                } else {
                    guard let hour = item["hour"] as? Int, let minute = item["minute"] as? Int, (0...23).contains(hour), (0...59).contains(minute) else { continue }
                    var components = DateComponents(); components.hour = hour; components.minute = minute
                    trigger = UNCalendarNotificationTrigger(dateMatching:components,repeats:true)
                }
                let content = UNMutableNotificationContent()
                content.title = String(title.prefix(100)); content.body = String(body.prefix(250))
                if id.hasPrefix("gym@") { content.categoryIdentifier = "FORGE_WORKOUT" }
                if m["sound"] as? Bool != false { content.sound = .default }
                requests.append(UNNotificationRequest(identifier:"forge.life."+id,content:content,trigger:trigger))
            }
            replaceReminders(.life, requests:requests, reply:replyHandler)
        case "reminders":
            var requests: [UNNotificationRequest] = []
            if let days = m["days"] as? [Int], let hour = m["hour"] as? Int, let minute = m["minute"] as? Int, (0...23).contains(hour), (0...59).contains(minute) {
                for day in Set(days.filter { (0...6).contains($0) }).sorted() {
                    var date = DateComponents(); date.weekday = day+1; date.hour = hour; date.minute = minute
                    let content = UNMutableNotificationContent(); content.title="AURAFORGE"; content.body="È il momento di allenarti."; if m["sound"] as? Bool != false { content.sound = .default }
                    requests.append(UNNotificationRequest(identifier:"forge.workout.\(day)",content:content,trigger:UNCalendarNotificationTrigger(dateMatching:date,repeats:true)))
                }
            }
            replaceReminders(.weekly, requests:requests, reply:replyHandler)
        case "nearbyPlaces", "currentAddress", "currentCoordinates":
            guard locationReply == nil else { replyHandler(nil,"Ricerca già in corso"); return }
            guard location.authorizationStatus == .authorizedWhenInUse || location.authorizationStatus == .authorizedAlways else { replyHandler(nil,"Attiva la posizione nelle impostazioni"); return }
            guard location.accuracyAuthorization == .fullAccuracy else { replyHandler(nil,"Attiva Posizione precisa in Impostazioni iPhone"); return }
            locationReply = replyHandler
            locationRequest = type == "currentAddress" ? .address : type == "currentCoordinates" ? .coordinates : .nearby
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
        case "shareText":
            guard let text = m["text"] as? String, text.hasPrefix("AFR1."), text.count <= 420 else {
                replyHandler(nil, "Codice sfida non valido"); return
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.presentedViewController == nil else {
                    replyHandler(nil, "Condivisione non disponibile"); return
                }
                let share = UIActivityViewController(activityItems: [text], applicationActivities: nil)
                share.popoverPresentationController?.sourceView = self.view
                share.popoverPresentationController?.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.midY, width: 1, height: 1)
                self.present(share, animated: true)
                replyHandler(true, nil)
            }
        case "share":
            guard presentedViewController == nil, let json = m["json"] as? String,
                  let backup = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String:Any],
                  let state = backup["state"] as? [String:Any], let settings = state["settings"] as? [String:Any],
                  (settings["apiKey"] as? String ?? "").isEmpty else { replyHandler(nil,"Backup non valido"); return }
            do {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("AuraForge-" + UUID().uuidString + ".json")
                try Data(json.utf8).write(to:url,options:[.atomic, .completeFileProtection])
                let share = UIActivityViewController(activityItems:[url], applicationActivities:nil)
                share.completionWithItemsHandler = { _,_,_,_ in try? FileManager.default.removeItem(at:url) }
                share.popoverPresentationController?.sourceView = view; share.popoverPresentationController?.sourceRect = CGRect(x:view.bounds.midX,y:view.bounds.midY,width:1,height:1)
                present(share,animated:true); replyHandler(true,nil)
            } catch { replyHandler(nil,error.localizedDescription) }
        default: replyHandler(nil,"Funzione non disponibile")
        }
    }
    private func backgroundGPSStatus() -> [String:Any] {
        let allowed = backgroundLocation.authorizationStatus == .authorizedAlways
        var status: [String:Any] = ["enabled":backgroundRequested,"granted":allowed,"alerts":backgroundPlaceAlerts,"precise":backgroundLocation.accuracyAuthorization == .fullAccuracy]
        if backgroundRequested && allowed, let fix = backgroundFix {
            status["accuracy"] = fix.horizontalAccuracy
            status["timestamp"] = fix.timestamp.timeIntervalSince1970 * 1000
        }
        return status
    }
    private func updateBackgroundLocation() {
        if backgroundRequested && backgroundLocation.authorizationStatus == .authorizedAlways && backgroundLocation.accuracyAuthorization == .fullAccuracy {
            backgroundLocation.allowsBackgroundLocationUpdates = true
            if backgroundPlaceAlerts && foodAlerts { backgroundLocation.startUpdatingLocation() }
            else { backgroundLocation.stopUpdatingLocation() }
            if CLLocationManager.significantLocationChangeMonitoringAvailable() { backgroundLocation.startMonitoringSignificantLocationChanges() }
        } else {
            backgroundLocation.stopUpdatingLocation()
            backgroundLocation.stopMonitoringSignificantLocationChanges()
            backgroundLocation.allowsBackgroundLocationUpdates = false
            backgroundFix = nil
            backgroundSearch?.cancel()
            backgroundSearch = nil
            foodCandidate = nil
            homeEntries = [:]; gymInside.removeAll()
        }
        // Consent can be withdrawn while the background GPS feature stays on.
        // Drain the same scheduling queues used by producers, so an earlier
        // asynchronous add cannot restore a notification after cancellation.
        if !backgroundRequested || !backgroundPlaceAlerts || backgroundLocation.authorizationStatus != .authorizedAlways ||
            backgroundLocation.accuracyAuthorization != .fullAccuracy {
            replaceReminders(.gym,requests:[]) { _,_ in }
            replaceReminders(.food,requests:[]) { _,_ in }
            backgroundSearch?.cancel(); backgroundSearch = nil; foodCandidate = nil
        } else if !foodAlerts {
            replaceReminders(.food,requests:[]) { _,_ in }
            backgroundSearch?.cancel(); backgroundSearch = nil; foodCandidate = nil
        }
        configureCoachRegions()
        reconcileHomeNotices()
    }
    private func configureCoachRegions() {
        let existing = backgroundLocation.monitoredRegions.filter { $0.identifier.hasPrefix("forge.zone.") || $0.identifier == "forge.home" }
        guard backgroundRequested, backgroundPlaceAlerts, backgroundLocation.authorizationStatus == .authorizedAlways, backgroundLocation.accuracyAuthorization == .fullAccuracy,
              CLLocationManager.isMonitoringAvailable(for:CLCircularRegion.self) else {
            existing.forEach { backgroundLocation.stopMonitoring(for:$0) }
            homeEntries = [:]; gymInside.removeAll()
            return
        }
        let zones = coachZones
        for old in existing {
            guard let zone = zones.first(where:{ $0.regionID == old.identifier }), let circular = old as? CLCircularRegion,
                  abs(circular.center.latitude-zone.center.latitude)<0.00001,
                  abs(circular.center.longitude-zone.center.longitude)<0.00001 else {
                backgroundLocation.stopMonitoring(for:old); continue
            }
        }
        for zone in zones {
            if backgroundLocation.monitoredRegions.contains(where:{ $0.identifier == zone.regionID }) { continue }
            let region = CLCircularRegion(center:zone.center,radius:zone.kind == "home" ? 150 : 100,identifier:zone.regionID)
            region.notifyOnEntry = true; region.notifyOnExit = true
            backgroundLocation.startMonitoring(for:region)
        }
    }
    func locationManager(_ manager: CLLocationManager, didStartMonitoringFor region: CLRegion) {
        if region.identifier.hasPrefix("forge.zone.") { manager.requestState(for:region) }
    }
    func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        if state == .inside { handleZoneState(region.identifier,inside:true,notifyGym:false) }
        else if state == .outside { handleZoneState(region.identifier,inside:false,notifyGym:false) }
    }
    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        handleZoneState(region.identifier,inside:true,notifyGym:true)
    }
    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        handleZoneState(region.identifier,inside:false,notifyGym:false)
    }
    private func handleZoneState(_ id: String, inside: Bool, notifyGym: Bool) {
        guard backgroundRequested, backgroundPlaceAlerts, backgroundLocation.authorizationStatus == .authorizedAlways,
              backgroundLocation.accuracyAuthorization == .fullAccuracy,
              let zone = coachZones.first(where:{ $0.regionID == id }) else { return }
        if zone.kind == "home" {
            if inside && homeEntries[id] == nil { homeEntries[id] = Date(); reconcileHomeNotices() }
            else if !inside && homeEntries.removeValue(forKey:id) != nil { reconcileHomeNotices() }
        } else {
            if !inside { gymInside.remove(id); reconcileHomeNotices(); return }
            let inserted = gymInside.insert(id).inserted
            if inserted { reconcileHomeNotices() }
            let now = Date(), defaults = UserDefaults.standard
            let previous = defaults.object(forKey:"forge.lastKnownGymNotice") as? Date ?? lastGymNotice
            guard inserted, notifyGym, now.timeIntervalSince(previous) > 7200,
                  (8..<22).contains(Calendar.current.component(.hour,from:now)) else { return }
            let content = UNMutableNotificationContent()
            content.title = "AuraForge · Palestra"
            content.body = "Sei vicino a una delle tue palestre. Vuoi aprire la scheda?"
            content.categoryIdentifier = "FORGE_WORKOUT"
            if defaults.object(forKey:"forge.contextSound") as? Bool != false { content.sound = .default }
            lastGymNotice = now
            replaceReminders(.gym,requests:[UNNotificationRequest(identifier:"forge.knownGym",content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:1,repeats:false))]) { result,_ in
                if result as? Bool == true { defaults.set(now,forKey:"forge.lastKnownGymNotice") }
            }
        }
    }
    private func reconcileHomeNotices() {
        let calendar = Calendar.current
        let defaults = UserDefaults.standard
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier:"en_US_POSIX")
        dateFormatter.calendar = calendar
        dateFormatter.timeZone = calendar.timeZone
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let now = Date()
        let days = defaults.array(forKey:"forge.contextDays") as? [Int] ?? []
        let completed = defaults.string(forKey:"forge.contextCompleted") ?? ""
        let start = defaults.object(forKey:"forge.homeStart") as? Int ?? 15*60+30
        let dwell = defaults.object(forKey:"forge.homeStay") as? Int ?? 60
        var desired: [String:Date] = [:]
        if backgroundRequested, backgroundPlaceAlerts, backgroundLocation.authorizationStatus == .authorizedAlways,
           backgroundLocation.accuracyAuthorization == .fullAccuracy,
           gymInside.isEmpty, let entered = homeEntered {
            for offset in 0..<7 {
                guard let day = calendar.date(byAdding:.day,value:offset,to:calendar.startOfDay(for:now)),
                      days.contains(calendar.component(.weekday,from:day)-1),
                      dateFormatter.string(from:day) != completed,
                      let afternoon = calendar.date(bySettingHour:start/60,minute:start%60,second:0,of:day),
                      let cutoff = calendar.date(bySettingHour:20,minute:0,second:0,of:day) else { continue }
                let fire = max(afternoon,entered.addingTimeInterval(Double(dwell*60)))
                if fire > now, fire < cutoff { desired[homeNoticePrefix+dateFormatter.string(from:day)] = fire }
            }
        }
        let requests = desired.map { id,fire in
            let content = UNMutableNotificationContent()
            content.title = "AuraForge · Allenamento"
            content.body = "Hai una sessione in programma."
            content.categoryIdentifier = "FORGE_WORKOUT"
            if defaults.object(forKey:"forge.contextSound") as? Bool != false { content.sound = .default }
            let components = calendar.dateComponents([.year,.month,.day,.hour,.minute,.second],from:fire)
            return UNNotificationRequest(identifier:id,content:content,trigger:UNCalendarNotificationTrigger(dateMatching:components,repeats:false))
        }
        replaceReminders(.home,requests:requests) { _,_ in }
    }
    private func handleBackgroundFix(_ fix: CLLocation) {
        guard backgroundRequested, backgroundLocation.authorizationStatus == .authorizedAlways, backgroundLocation.accuracyAuthorization == .fullAccuracy,
              fix.horizontalAccuracy >= 0, abs(fix.timestamp.timeIntervalSinceNow) < 120 else { return }
        backgroundFix = fix
        if backgroundPlaceAlerts, fix.horizontalAccuracy <= 60 {
            for zone in coachZones {
                let radius = zone.kind == "home" ? 150.0 : 100.0
                let distance = fix.distance(from:CLLocation(latitude:zone.center.latitude,longitude:zone.center.longitude))
                if distance + fix.horizontalAccuracy <= radius { handleZoneState(zone.regionID,inside:true,notifyGym:true) }
                else if distance - fix.horizontalAccuracy > radius { handleZoneState(zone.regionID,inside:false,notifyGym:false) }
            }
        }
        guard backgroundPlaceAlerts, foodAlerts, fix.horizontalAccuracy <= 40,
              Date().timeIntervalSince(lastPlaceScan) > 120, backgroundSearch == nil else { return }
        lastPlaceScan = Date()
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = "Ristorante"
        request.region = MKCoordinateRegion(center:fix.coordinate,latitudinalMeters:350,longitudinalMeters:350)
        request.resultTypes = .pointOfInterest
        let search = MKLocalSearch(request:request)
        backgroundSearch = search
        search.start { [weak self] response,_ in
            DispatchQueue.main.async {
                guard let self = self, self.backgroundSearch === search else { return }
                self.backgroundSearch = nil
                guard self.backgroundRequested, self.backgroundPlaceAlerts, self.foodAlerts,
                      self.backgroundLocation.authorizationStatus == .authorizedAlways,
                      self.backgroundLocation.accuracyAuthorization == .fullAccuracy,
                      let current = self.backgroundFix, abs(current.timestamp.timeIntervalSinceNow) < 120,
                      current.distance(from:fix) <= 75,
                      let item = response?.mapItems.first(where: { item in
                          guard item.pointOfInterestCategory == .restaurant, let point = item.placemark.location else { return false }
                          return current.distance(from:point) + current.horizontalAccuracy <= 65
                      }), let name = item.name else { self.foodCandidate = nil; return }
                let key = name + "|" + String(item.placemark.coordinate.latitude) + "|" + String(item.placemark.coordinate.longitude)
                let now = Date()
                guard let candidate = self.foodCandidate, candidate.key == key,
                      now.timeIntervalSince(candidate.since) < 600 else {
                    self.foodCandidate = (key,now); return
                }
                guard now.timeIntervalSince(candidate.since) >= 120 else { return }
                let defaults = UserDefaults.standard
                if let last = defaults.object(forKey:"forge.lastFoodCheckin") as? Date, now.timeIntervalSince(last)<7200 { return }
                guard (8..<22).contains(Calendar.current.component(.hour,from:now)) else { return }
                let content = UNMutableNotificationContent()
                content.title = "AuraForge · Check-in"
                content.body = "Se ti va, puoi annotare questa sosta nel diario."
                if defaults.object(forKey:"forge.contextSound") as? Bool != false { content.sound = .default }
                self.replaceReminders(.food,requests:[UNNotificationRequest(identifier:"forge.foodCheckin",content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:1,repeats:false))]) { result,_ in
                    if result as? Bool == true { defaults.set(now,forKey:"forge.lastFoodCheckin") }
                }
            }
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
        if manager === backgroundLocation { updateBackgroundLocation(); return }
        if manager.authorizationStatus != .notDetermined, let callback = locationPermissionReply {
            locationPermissionReply = nil; callback(locationPermissionStatus(),nil)
        }
        if locationReply != nil && (manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted || manager.accuracyAuthorization == .reducedAccuracy) {
            finishLocation(nil,"Posizione precisa non autorizzata")
        }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if manager === backgroundLocation { return }
        guard locationReply != nil, !locationSearching else { return }
        if (error as? CLError)?.code == .locationUnknown { return }
        finishLocation(nil,error.localizedDescription)
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if manager === backgroundLocation { if let fix = locations.last { handleBackgroundFix(fix) }; return }
        guard locationReply != nil, !locationSearching else { return }
        for fix in locations where fix.horizontalAccuracy >= 0 && abs(fix.timestamp.timeIntervalSinceNow) <= 10 {
            if bestFix == nil || fix.horizontalAccuracy < bestFix!.horizontalAccuracy { bestFix = fix }
        }
        if let best = bestFix, best.horizontalAccuracy <= 15 { processFix(best) }
    }
    private func processFix(_ center: CLLocation) {
        if locationRequest == .coordinates { finishLocation(fixPayload(center,address:nil),nil); return }
        guard locationRequest == .address else { searchPlaces(at:center); return }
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
    // Process replacements serially per scope. Removing identifiers before an
    // older asynchronous add finishes can resurrect cancelled timers/reminders.
    private func replaceReminders(_ scope: ReminderScope, requests:[UNNotificationRequest], reply:@escaping(Any?,String?)->Void) {
        if let replaced = reminderBatches.enqueue(ReminderBatch(requests:requests,reply:reply),for:scope) {
            replaced.reply(false,nil)
        }
        drainReminderBatch(scope)
    }

    private func drainReminderBatch(_ scope: ReminderScope) {
        guard let batch = reminderBatches.begin(scope) else { return }
        notifications.getPendingNotificationRequests { pending in
            DispatchQueue.main.async {
                // In-flight getPending may have taken arbitrarily long. Avoid
                // scheduling a superseded request, especially a cancelled timer.
                if self.reminderBatches.isSuperseded(scope) {
                    _ = self.reminderBatches.complete(scope)
                    batch.reply(false,nil)
                    self.drainReminderBatch(scope)
                    return
                }
                let eligible = batch.requests.filter { request in
                    guard let trigger = request.trigger as? UNCalendarNotificationTrigger else { return true }
                    return trigger.nextTriggerDate() != nil
                }
                let identifiers = Set(eligible.map(\.identifier))
                self.notifications.removePendingNotificationRequests(withIdentifiers:pending.filter { scope.owns($0.identifier) &&
                    !identifiers.contains($0.identifier) }.map(\.identifier))
                let group = DispatchGroup()
                var ok = eligible.count == batch.requests.count
                for request in eligible {
                    if scope == .home, let old = pending.first(where: { $0.identifier == request.identifier }),
                       let oldDate = (old.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate(),
                       let nextDate = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate(),
                       abs(oldDate.timeIntervalSince(nextDate)) < 1,
                       (old.content.sound == nil) == (request.content.sound == nil) { continue }
                    group.enter()
                    self.scheduleNotification(request) { result,_ in
                        if result as? Bool != true { ok = false }
                        group.leave()
                    }
                }
                group.notify(queue:.main) {
                    let superseded = self.reminderBatches.complete(scope)
                    batch.reply(ok && !superseded,nil)
                    self.drainReminderBatch(scope)
                }
            }
        }
    }

    private func scheduleNotification(_ request: UNNotificationRequest,reply: @escaping (Any?,String?)->Void) {
        notifications.getNotificationSettings { settings in
            let status = settings.authorizationStatus
            guard status == .authorized || status == .provisional || status == .ephemeral else { DispatchQueue.main.async { reply(false,nil) }; return }
            self.notifications.add(request) { error in DispatchQueue.main.async { if let error = error { reply(nil,error.localizedDescription) } else { reply(true,nil) } } }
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
                    DispatchQueue.main.async { if let count = result?.sumQuantity()?.doubleValue(for:.count()), count.isFinite, count >= 0, count < Double(Int.max) { reply(["steps":Int(count),"source":"health"],nil) } else { reply(nil,error?.localizedDescription ?? "Nessun dato disponibile") } }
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
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let request = response.notification.request
        guard request.content.categoryIdentifier == "FORGE_WORKOUT" else { done(); return }
        switch response.actionIdentifier {
        case "FORGE_SNOOZE":
            let id = request.identifier.hasSuffix(".snooze") ? request.identifier : request.identifier+".snooze"
            let retry = UNNotificationRequest(identifier:id,content:request.content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:1800,repeats:false))
            scheduleNotification(retry) { _,_ in done() }
        case "FORGE_REPLAN", "FORGE_OPEN_WORKOUT", UNNotificationDefaultActionIdentifier:
            DispatchQueue.main.async {
                self.workoutNotificationRoute = response.actionIdentifier == "FORGE_REPLAN" ? "replan" : "workout"
                self.deliverWorkoutRoute()
                done()
            }
        default: done()
        }
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter, willPresent notification:UNNotification, withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void) {
        // Rest timer already has a visible in-app countdown; avoid duplicate banners.
        if notification.request.identifier == "forge.rest", notification.request.content.userInfo["cardio"] as? Bool != true {
            completionHandler(notification.request.content.sound == nil ? [] : [.sound])
        } else {
            completionHandler([.banner,.list,.sound])
        }
    }
}


// Isolated official portal: no Forge message handlers, no credential collection.
final class AxiosPortalController: UIViewController, WKNavigationDelegate {
    private let portal: WKWebView
    private var reply: ((Any?,String?)->Void)?
    private var captured: [[[String:Any]]] = []
    private let status = UILabel()
    init(reply: @escaping (Any?,String?)->Void) {
        self.reply = reply
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()
        portal = WKWebView(frame:.zero, configuration:c)
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder:NSCoder) { fatalError("init(coder:) unavailable") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Axios · Registro"
        view.backgroundColor = .systemBackground
        portal.navigationDelegate = self
        portal.translatesAutoresizingMaskIntoConstraints = false
        status.text = "Accedi sul sito ufficiale, scegli il tuo profilo e apri Voti o Compiti e Verifiche. Seleziona più righe per pagina."
        status.numberOfLines = 0; status.font = .systemFont(ofSize:13)
        let importButton = UIButton(type:.system)
        importButton.setTitle("Acquisisci pagina",for:.normal)
        importButton.addTarget(self,action:#selector(capture),for:.touchUpInside)
        let back = UIButton(type:.system); back.setTitle("Indietro",for:.normal)
        back.addTarget(self,action:#selector(goBack),for:.touchUpInside)
        let toolbar = UIStackView(arrangedSubviews:[back,importButton])
        toolbar.distribution = .fillEqually
        let stack = UIStackView(arrangedSubviews:[status,toolbar,portal])
        stack.axis = .vertical; stack.spacing = 6; stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([stack.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor,constant:8), stack.bottomAnchor.constraint(equalTo:view.safeAreaLayoutGuide.bottomAnchor), stack.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:8), stack.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-8)])
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem:.cancel,target:self,action:#selector(cancel))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title:"Fine",style:.done,target:self,action:#selector(finish))
        portal.load(URLRequest(url:URL(string:"https://scuoladigitale.axioscloud.it/Pages/SD/SD_Login.aspx")!))
    }
    private func allowed(_ url:URL?) -> Bool {
        guard let url=url, url.scheme?.lowercased()=="https", let host=url.host?.lowercased() else { return false }
        return host=="axioscloud.it" || host.hasSuffix(".axioscloud.it")
    }
    func webView(_ webView:WKWebView,decidePolicyFor navigationAction:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
        decisionHandler(allowed(navigationAction.request.url) ? .allow : .cancel)
    }
    @objc private func goBack() { if portal.canGoBack { portal.goBack() } }
    @objc private func cancel() { complete(nil) }
    @objc private func finish() { complete(captured) }
    private func complete(_ value:Any?) {
        let callback=reply; reply=nil
        dismiss(animated:true) { callback?(value,nil) }
    }
    @objc private func capture() {
        guard allowed(portal.url), !(portal.url?.path.lowercased().contains("login") ?? true) else { status.text="Accedi e apri prima una tabella del registro."; return }
        let script = """
        (()=>Array.from(document.querySelectorAll('table')).slice(0,50).map(t=>{
        const clean=e=>(e.innerText||'').trim().slice(0,4000);
        const rows=Array.from(t.rows).filter(r=>r.getClientRects().length&&r.closest('table')===t).slice(0,500);
        if(!rows.length)return null;
        const headers=Array.from(rows[0].cells).map(clean);
        if(!headers.some(h=>/materia/i.test(h))||!headers.some(h=>/data/i.test(h))||!headers.some(h=>/valutaz|voto|compit|verific|argoment/i.test(h)))return null;
        return {headers,rows:rows.slice(1).map(r=>Array.from(r.cells).map(clean))};
        }).filter(Boolean))()
        """
        portal.evaluateJavaScript(script,in:nil,in:.defaultClient) { [weak self] result in
            guard let self=self else{return}
            switch result {
            case .success(let value):
                guard let tables=value as? [[String:Any]], !tables.isEmpty else { self.status.text="Nessuna tabella riconosciuta. Apri Voti (Elenco) oppure Compiti e Verifiche."; return }
                guard self.captured.count<20 else { self.status.text="Premi Fine e importa prima le pagine acquisite."; return }
                self.captured.append(tables)
                self.status.text="Pagina acquisita. Totale: \(self.captured.count). Apri un’altra pagina o premi Fine."
            case .failure:
                self.status.text="Impossibile leggere la pagina. Riprova dopo il caricamento."
            }
        }
    }
}


// Axios sync uses only official HTTPS portal pages and explicitly supplied credentials.
// The register is read-only; credentials never enter the app state or AI context.
final class AxiosAutoController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private let portal: WKWebView
    private let interactive: Bool
    private let direct: Bool
    private var credentials: [String:String]?
    private var loginAttempted=false
    private var loginSubmitted=false
    private var triedDirectLogin=false
    private var loginFormSeen=false
    private var reauthenticated=false
    private var lastAuthIssue="login-form-not-found"
    private var gradeRows=0
    private var gradePages=0
    private var latestGradeDate=""
    private var callback: (([String:Any])->Void)?
    private let label=UILabel()
    private let connect=UIButton(type:.system)
    private var running=false
    private var stopped=false
    private var pages=[[[String:Any]]]()
    private var completed=[String]()
    private var stage="accesso"
    private var issues=[String]()
    private var authenticated=false
    private var credentialStored=false
    private var home: URL?
    init(interactive:Bool, credentials: [String:String]? = nil, completion:@escaping ([String:Any])->Void) {
        self.interactive=interactive
        self.direct=credentials != nil
        self.credentials=credentials ?? AxiosCredentials.load()
        self.callback=completion
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .default()
        portal=WKWebView(frame:.zero,configuration:config)
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder:NSCoder) { fatalError("init(coder:) unavailable") }
    private func allowed(_ url:URL?) -> Bool {
        guard let u=url, u.scheme=="https", let h=u.host?.lowercased() else { return false }
        return h=="axioscloud.it" || h.hasSuffix(".axioscloud.it")
    }
    private func isLoginHost(_ url:URL?) -> Bool {
        guard let u=url,allowed(u),let host=u.host?.lowercased() else{return false}
        return ["registrofamiglie.axioscloud.it","scuoladigitale.axioscloud.it","registro.axioscloud.it"].contains(host) && u.path.lowercased().hasSuffix("/sd_login.aspx")
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        title="Collega Axios"
        view.backgroundColor = .systemBackground
        portal.navigationDelegate=self; portal.uiDelegate=self
        portal.translatesAutoresizingMaskIntoConstraints=false
        label.numberOfLines=0
        label.font = .preferredFont(forTextStyle:.footnote)
        label.adjustsFontForContentSizeCategory = true
        label.text="Accedi sul portale ufficiale e seleziona il tuo registro. Quando vedi Home, Voti o Registro di classe, premi Collega e sincronizza."
        connect.setTitle("Collega e sincronizza",for:.normal)
        connect.addTarget(self,action:#selector(link),for:.touchUpInside)
        let stack=UIStackView(arrangedSubviews:interactive ? [label,connect,portal] : [portal])
        stack.axis = .vertical; stack.spacing=8; stack.translatesAutoresizingMaskIntoConstraints=false
        view.addSubview(stack)
        NSLayoutConstraint.activate([stack.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor),stack.bottomAnchor.constraint(equalTo:view.safeAreaLayoutGuide.bottomAnchor),stack.leadingAnchor.constraint(equalTo:view.leadingAnchor),stack.trailingAnchor.constraint(equalTo:view.trailingAnchor)])
        home=UserDefaults.standard.string(forKey:"forge.axios.home").flatMap(URL.init(string:))
        if direct {credentialStored=true}
        if interactive {
            navigationItem.leftBarButtonItem=UIBarButtonItem(barButtonSystemItem:.cancel,target:self,action:#selector(cancel))
            label.text="Accesso manuale facoltativo al registro ufficiale."
            loadFresh(familyLoginURL())
        } else {
            // Prefer the verified dedicated family endpoint. Saved deep links may
            // belong to a previous session and can redirect to a different login host.
            if direct {
                // New credentials must never be matched to a previous account's cookie.
                Task { @MainActor [weak self] in
                    guard let self=self else{return}
                    await self.clearPortalCookies()
                    guard !self.stopped else{return}
                    self.loadFresh(self.familyLoginURL());self.triedDirectLogin=true;self.start()
                }
            } else if let url=home,allowed(url),!isLoginHost(url) {
                loadFresh(url);start()
            } else if credentials != nil {
                loadFresh(familyLoginURL());triedDirectLogin=true;start()
            } else {DispatchQueue.main.async{self.finish("disconnected")};return}
        }
    }
    private func clearPortalCookies() async {
        let store=portal.configuration.websiteDataStore.httpCookieStore
        let cookies=await withCheckedContinuation { (c:CheckedContinuation<[HTTPCookie],Never>) in store.getAllCookies{c.resume(returning:$0)} }
        for cookie in cookies {
            let host=cookie.domain.trimmingCharacters(in:CharacterSet(charactersIn:".")).lowercased()
            if host=="axioscloud.it" || host.hasSuffix(".axioscloud.it") {
                await withCheckedContinuation { (c:CheckedContinuation<Void,Never>) in store.delete(cookie){c.resume()} }
            }
        }
    }
    private func familyLoginURL() -> URL {
        var parts=URLComponents(string:"https://registrofamiglie.axioscloud.it/Pages/SD/SD_Login.aspx")!
        if let school=credentials?["school"],!school.isEmpty {
            parts.queryItems=[URLQueryItem(name:"Customer_id",value:school)]
        }
        return parts.url!
    }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
        decisionHandler(allowed(action.request.url) ? .allow : .cancel)
    }
    func webView(_ webView:WKWebView,createWebViewWith configuration:WKWebViewConfiguration,for action:WKNavigationAction,windowFeatures:WKWindowFeatures)->WKWebView? {
        if action.targetFrame == nil, allowed(action.request.url) { portal.load(action.request) }
        return nil
    }
    private func loadFresh(_ url: URL) {
        var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:35)
        request.setValue("no-cache",forHTTPHeaderField:"Cache-Control")
        portal.load(request)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard interactive,!running,!stopped,credentials != nil,!loginAttempted else {return}
        Task { @MainActor [weak self] in
            guard let self=self,!self.running,!self.stopped else{return}
            let snap=await self.snapshot()
            if snap["login"] as? Bool == true {
                _ = await self.submitLogin()
            }
        }
    }
    @objc private func cancel() { finish("cancelled") }
    @objc private func link() {
        guard !running, allowed(portal.url), let url=portal.url, !url.path.lowercased().contains("login") else { label.text="Prima accedi e apri la Home del registro."; return }
        home=url
        start()
    }
    private func finish(_ status:String) {
        guard !stopped else { return }
        stopped=true; portal.stopLoading()
        let response:[String:Any]=["status":status,"pages":pages,"complete":completed,"linked":authenticated || home != nil || AxiosCredentials.load() != nil,"stage":stage,"issues":Array(Set(issues)).sorted(),"credentialsSaved":AxiosCredentials.load() != nil,"gradeRows":gradeRows,"gradePages":gradePages,"latestGradeDate":latestGradeDate]
        let cb=callback; callback=nil
        if interactive { dismiss(animated:true) { cb?(response) } } else { cb?(response) }
    }
    private func start() {
        guard !running else { return }; running=true; connect.isEnabled=false
        label.text="Sincronizzazione in corso…"
        Task { @MainActor [weak self] in await self?.run() }
        DispatchQueue.main.asyncAfter(deadline:.now()+240) { [weak self] in self?.finish("timeout") }
    }
    private func eval(_ script:String) async -> Any? {
        guard !stopped, allowed(portal.url) else { return nil }
        return await withCheckedContinuation { continuation in
            portal.evaluateJavaScript(script,in:nil,in:.defaultClient) { result in
                continuation.resume(returning:try? result.get())
            }
        }
    }
    private func pause() async { try? await Task.sleep(nanoseconds:650_000_000) }
    private func norm(_ value:String)->String {
        value.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"it_IT")).lowercased().split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
    }
    private let snapshotScript = #"""
    (()=>{const norm=s=>String(s||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/\s+/g,' ').trim();
    const clean=e=>(e.innerText||e.textContent||'').trim().slice(0,4000);
    const cell=e=>{const clone=e.cloneNode(true);clone.querySelectorAll('b,strong').forEach(x=>{const t=(x.textContent||'').trim();if(/:$/.test(t))x.before(document.createTextNode('\n'));});clone.querySelectorAll('br').forEach(x=>x.replaceWith(document.createTextNode('\n')));return (clone.textContent||'').trim().slice(0,4000);};
    const visible=e=>e.getClientRects().length>0;
    const tables=Array.from(document.querySelectorAll('table')).filter(visible).map(t=>{
    const rows=Array.from(t.rows).filter(r=>visible(r)&&r.closest('table')===t);
    const ix=rows.findIndex(r=>{const h=Array.from(r.cells).map(c=>norm(clean(c)));return h.some(v=>/\bdata\b|^giorno$/.test(v))&&h.some(v=>/materia|disciplina|argomenti delle lezioni/.test(v))&&h.some(v=>/valutaz|vot[oi]|compit|verific|argoment/.test(v))});
    if(ix<0)return null;
    const headers=Array.from(rows[ix].cells).map(clean), dataRows=rows.slice(ix+1,ix+501), gi=headers.findIndex(x=>/valutaz|^vot[oi]\b/.test(norm(x)));
    // Grade meaning is based on the displayed badge, not on the number.
    const colorKind=value=>{let v=String(value||'').trim().toLowerCase(),r,g,b,alpha=1,m;
      if(!v||v==='transparent'||v==='none')return '';
      if((m=v.match(/^#([0-9a-f]{3,8})$/i))){let h=m[1];if(h.length===3||h.length===4)h=h.split('').map(x=>x+x).join('');if(h.length!==6&&h.length!==8)return '';r=parseInt(h.slice(0,2),16);g=parseInt(h.slice(2,4),16);b=parseInt(h.slice(4,6),16);if(h.length===8)alpha=parseInt(h.slice(6,8),16)/255;}
      else if((m=v.match(/^rgba?\(\s*([+\d.]+%?)[,\s]+([+\d.]+%?)[,\s]+([+\d.]+%?)(?:\s*[,/]\s*([+\d.]+%?))?\s*\)$/))){const ch=x=>parseFloat(x)*(x.endsWith('%')?2.55:1);[r,g,b]=m.slice(1,4).map(ch);if(m[4])alpha=parseFloat(m[4])/(m[4].endsWith('%')?100:1);}
      else if((m=v.match(/^color\((?:srgb|display-p3)\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)(?:\s*\/\s*([\d.]+))?\)$/))){[r,g,b]=m.slice(1,4).map(x=>Number(x)*255);if(m[4])alpha=Number(m[4]);}
      else {return /^(blue|dodgerblue|royalblue|deepskyblue|steelblue|cornflowerblue|skyblue|navy|cyan)$/.test(v)?'blue':/^(red|crimson|tomato|firebrick)$/.test(v)?'red':/^(green|lime|seagreen|forestgreen|mediumseagreen)$/.test(v)?'green':'';}
      if(![r,g,b,alpha].every(Number.isFinite)||alpha<.3)return '';
      const max=Math.max(r,g,b),min=Math.min(r,g,b),d=max-min;if(max<45||d<18||d/max<.14)return '';
      let h=max===r?60*((g-b)/d%6):max===g?60*((b-r)/d+2):60*((r-g)/d+4);h=(h+360)%360;
      return h>=175&&h<=270?'blue':h>=65&&h<175?'green':h<=25||h>=325?'red':'';
    };
    const cssClass=e=>{const cl=(e.getAttribute('class')||'').toLowerCase();
      if(/(?:^|[\s_-])(?:blue|blu)(?:$|[\s_-])|(?:^|\s)(?:label-info|label-primary|badge-info|badge-primary|bg-info|bg-primary|text-info|text-primary|btn-info|btn-primary)(?:\s|$)/.test(cl))return 'blue';
      if(/(?:^|[\s_-])(?:green|verde)(?:$|[\s_-])|(?:^|\s)(?:label-success|badge-success|bg-success|text-success|btn-success)(?:\s|$)/.test(cl))return 'green';
      if(/(?:^|[\s_-])(?:red|rosso)(?:$|[\s_-])|(?:^|\s)(?:label-danger|badge-danger|bg-danger|text-danger|btn-danger)(?:\s|$)/.test(cl))return 'red';return '';};
    const gradeEvidence=c=>{try{
      if(!c||!clean(c))return {color:'unknown',method:'empty'};
      const raw=norm(clean(c)), cr=c.getBoundingClientRect();
      // Include descendants containing only the grade and decorative badge layers.
      const nodes=[c,...c.querySelectorAll('*')].filter(e=>{if(!visible(e))return false;const t=norm(clean(e));return !t||raw.includes(t);});
      const candidates=[];
      const offer=(color,score,method,style='')=>{if(color)candidates.push({color,score,method,style:String(style).slice(0,100)});};
      for(const e of nodes){try{
        const cs=getComputedStyle(e),r=e.getBoundingClientRect(),t=norm(clean(e));
        const exact=t===raw, badge=e!==c&&r.width>0&&r.height>0&&r.width<=Math.max(100,cr.width*.9)&&r.height<=Math.max(55,cr.height);
        const bg=cs.backgroundColor, ink=cs.color;
        if(exact||badge||e===c){
          offer(colorKind(bg)||colorKind(e.getAttribute('bgcolor')),badge?110:exact?95:70,'background',bg);
          for(const m of (cs.backgroundImage||'').match(/rgba?\([^)]*\)|#[0-9a-f]{3,8}\b/gi)||[])offer(colorKind(m),badge?105:90,'gradient',m);
          for(const p of ['::before','::after']){const ps=getComputedStyle(e,p);if(ps.content!=='none'&&ps.content!=='normal')offer(colorKind(ps.backgroundColor),badge?108:92,'pseudo-background',ps.backgroundColor);}
          if(cs.borderTopStyle!=='none'&&parseFloat(cs.borderTopWidth)>=2)offer(colorKind(cs.borderTopColor),badge?78:45,'border',cs.borderTopColor);
        }
        if(exact){
          // Explicit portal metadata is accepted only when the field is unambiguous.
          const hint=[e.getAttribute('title'),e.getAttribute('aria-label'),e.getAttribute('data-original-title'),e.getAttribute('data-bs-original-title')].filter(Boolean).join(' ');
          if(/non\s+(?:fa|concorre\s+alla|contribuisce\s+alla)\s+media|non\s+(?:valido|valida|conteggiato|conteggiata)\s+(?:per|nella)\s+(?:la\s+)?media/i.test(hint))offer('blue',150,'explicit-exclusion');
          offer(colorKind(e.getAttribute('color')),85,'font-attribute',e.getAttribute('color'));
          offer(colorKind(ink),e.tagName==='A'?35:badge?80:60,'text',ink);
          offer(cssClass(e),badge?70:50,'class',e.getAttribute('class'));
        }
      }catch(_){}}
      candidates.sort((x,y)=>y.score-x.score);
      const best=candidates[0];if(!best)return {color:'unknown',method:'no-evidence'};
      if(candidates.some(x=>x.score===best.score&&x.color!==best.color))return {color:'unknown',method:'conflict'};
      return best;
    }catch(_){return {color:'unknown',method:'error'};}};
    const evidence=gi>=0?dataRows.map(r=>gradeEvidence(r.cells[gi])):[];
    const gradeColors=evidence.map(x=>x.color);
    return {headers,rows:dataRows.map(r=>Array.from(r.cells).map(c=>cell(c))),gradeColors,gradeEvidence:evidence,gradeColorVersion:37,gradeExcluded:gradeColors.map(v=>v==='blue')}}).filter(Boolean);
    const body=(document.body?.innerText||'').slice(0,120000);
    const pagination=body.match(/(?:totale\s+pagine|pagina)\s*[: ]*(\d+)\s*(?:di|\/)\s*(\d+)/i);
    const entries=body.match(/(?:visualizzazion[ei]|mostr[ao]|visualizzati|showing)\s*(?:da\s*)?(\d+)\s*(?:a|[-–]|to)\s*(\d+)\s*(?:di|su|of)\s*(\d+)/i);
    const pagerNodes=Array.from(document.querySelectorAll('.pagination,.dataTables_paginate,.dt-paging,[class*="pager"],[class*="Pager"],[class*="paginat"],[id*="Pager"],[id*="pager"]')).filter(visible);
    const active=pagerNodes.flatMap(e=>Array.from(e.querySelectorAll('.active,[aria-current=page],.current'))).map(e=>Number((e.innerText||e.textContent||'').trim())).find(n=>Number.isInteger(n)&&n>0)||0;
    const numeric=pagerNodes.flatMap(e=>Array.from(e.querySelectorAll('a,button,span'))).map(e=>Number((e.innerText||e.textContent||'').trim())).filter(n=>Number.isInteger(n)&&n>0);
    const enabled=e=>visible(e)&&!e.disabled&&!e.closest('.disabled,[aria-disabled=true]');
    const nextControls=Array.from(document.querySelectorAll('a,button,input[type=button],input[type=submit],[role=button],[onclick]')).filter(e=>visible(e)&&([e.innerText,e.value,e.getAttribute('aria-label'),e.getAttribute('title'),e.id,e.className].some(v=>v&&/^(successiva|successivo|next|pagina successiva|›|»|>|»»)$|(?:^|[_\s-])(?:next|successiv[ao])(?:$|[_\s-])/i.test(String(v).trim()))));
    const previousControls=Array.from(document.querySelectorAll('a,button,input[type=button],input[type=submit],[role=button],[onclick]')).filter(e=>visible(e)&&[e.innerText,e.value,e.getAttribute('aria-label'),e.getAttribute('title'),e.id,e.className].some(v=>v&&/^(precedente|previous|prev|pagina precedente|‹|«|<)$|(?:^|[_\s-])(?:previous|prev|precedente)(?:$|[_\s-])/i.test(String(v).trim())));
    const numericNext=active>0&&numeric.some(n=>n===active+1);
    const hasNext=nextControls.some(enabled)||numericNext;
    const links=Array.from(document.querySelectorAll('a,button,input[type=button],input[type=submit],[role=button],[onclick]')).filter(visible).flatMap(e=>[clean(e),e.value,e.getAttribute('aria-label'),e.getAttribute('title')].filter(Boolean).map(norm));
    const nbody=norm(body);
    const login=Array.from(document.querySelectorAll('input[type=password]')).some(e=>visible(e)&&getComputedStyle(e).visibility!=='hidden')||/sd_login\.aspx/i.test(location.pathname);
    const authMessage=norm(Array.from(document.querySelectorAll('[role=alert],.alert-danger,.alert-warning,.validation-summary-errors,.field-validation-error,.text-danger,[id*="Error"],[id*="error"]')).filter(visible).map(clean).join(' '));
    const invalidCredentials=/credenziali.{0,40}(errat|invalid|non valid)|(?:utente|password).{0,35}(errat|invalid|non valid)|accesso negato/.test(authMessage);
    const strongAuth=/(?:solo|esclusiv|obbligator|necessari).{0,70}(?:spid|cie)|(?:spid|cie).{0,60}(?:obbligator|esclusiv|necessari)/.test(authMessage)||/accedi con spid\/cie/.test(nbody)&&!Array.from(document.querySelectorAll('input[type=password]')).some(visible)&&login;
    const profilePrompt=/selezion[ae]\s+(?:lo studente|l.alunno|il profilo|un alunno|un profilo|un figlio)|scegli\s+(?:lo studente|l.alunno|il profilo|un figlio)/.test(nbody);
    const familyLink=links.some(x=>/^(?:registro elettronico famiglie|registro famiglie|registro elettronico alunni)(?:$|\s)/.test(x));
    const gradeLink=links.some(x=>/^(valutazioni|voti)(?:\s|$)/.test(x)&&!/griglia|elenco/.test(x));
    const classLink=links.some(x=>/^registro di classe(?:\s|$)/.test(x));
    const ready=tables.length>0||(gradeLink&&classLink)||(/registro di classe/.test(nbody)&&/compiti e verifiche/.test(nbody))||(/valutazioni/.test(nbody)&&/voti \(elenco\)/.test(nbody));
    return {login,ready,invalidCredentials,strongAuth,profilePrompt,familyLink,body:body.slice(0,25000),tables,page:pagination?Number(pagination[1]):active,total:pagination?Number(pagination[2]):0,hasNext,hasPrevious:previousControls.some(enabled)||(active>1),numericNext,pager:!!(pagination||entries||pagerNodes.length||nextControls.length||previousControls.length),entryEnd:entries?Number(entries[2]):0,entryTotal:entries?Number(entries[3]):0,home:gradeLink&&classLink&&!tables.length};
    })()
    """#
    private func snapshot() async -> [String:Any] { (await eval(snapshotScript) as? [String:Any]) ?? [:] }
    private func waitSnapshot(_ predicate: ([String:Any])->Bool) async -> [String:Any]? {
        for _ in 0..<40 {
            if stopped { return nil }
            if !portal.isLoading {
                let d=await snapshot()
                if d["login"] as? Bool == true || predicate(d) { return d }
            }
            await pause()
        }; return nil
    }
    private func click(_ kind:String) async -> Bool {
        let pattern:String
        switch kind {
        case "family": pattern="^(registro elettronico famiglie|registro famiglie|registro elettronico alunni)(?:$|\\s.*)"
        case "grades": pattern="^(valutazioni|voti|vai ai tuoi voti|vai alle tue valutazioni)(?:$|\\s+(?:vai|consulta|visualizza|vedi|accedi).*)"
        case "class": pattern="^(registro di classe|vai agli argomenti, compiti e note)(?:$|\\s+(?:vai|consulta|visualizza|vedi|accedi).*)"
        case "tasks": pattern="^compiti e verifiche$"
        case "topics": pattern="^argomenti$"
        case "list": pattern="^(voti|valutazioni)\\s*(\\(elenco\\)|elenco|in elenco)$"
        case "next": pattern="^(successiva|successivo|next|pagina successiva|›|»|>)$|(?:^|[_\\s-])(?:next|successiv[ao])(?:$|[_\\s-])"
        case "previous": pattern="^(precedente|previous|prev|pagina precedente|‹|«|<)$|(?:^|[_\\s-])(?:previous|prev|precedente)(?:$|[_\\s-])"
        case "home": pattern="^home$"
        case "menu": pattern="^vai a(?:\\s*\\.\\.\\.|…)?$"
        default:return false
        }
        let data=try? JSONEncoder().encode(pattern)
        guard let data=data, let json=String(data:data,encoding:.utf8) else {return false}
        let js = #"""
        (()=>{const norm=s=>String(s||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/\s+/g,' ').trim();const re=new RegExp(
        """# + json + #"""
        );const candidates=Array.from(document.querySelectorAll('a,button,input[type=button],input[type=submit],[role=button],[onclick]')).filter(e=>e.getClientRects().length&&!e.disabled&&!e.closest('.disabled,[aria-disabled=true]')&&[e.innerText,e.value,e.getAttribute('aria-label'),e.getAttribute('title'),e.id,typeof e.className==='string'?e.className:''].some(v=>v&&re.test(norm(v))));const e=candidates.sort((x,y)=>(x.innerText||'').length-(y.innerText||'').length)[0];if(!e)return false;e.click();return true;})()
        """#
        return (await eval(js) as? Bool)==true
    }
    private func matches(_ t:[String:Any],_ kind:String)->Bool {
        let h=(t["headers"] as? [String] ?? []).map(norm)
        switch kind {
        case "grades":return h.contains(where:{$0.contains("valutaz") || $0.hasPrefix("voto") || $0.hasPrefix("voti")})
        case "tasks":return h.contains(where:{$0.contains("compit") || $0.contains("verific")})
        default:return h.contains(where:{$0.contains("argoment")})
        }
    }
    private func clickPagerNumber(_ page:Int) async -> Bool {
        guard page>0 else{return false}
        let script = #"""
        (()=>{const n=
        """# + String(page) + #"""
        ;const p=Array.from(document.querySelectorAll('.pagination,.dataTables_paginate,.dt-paging,[class*="pager"],[class*="Pager"],[class*="paginat"],[id*="Pager"],[id*="pager"]'));const e=p.flatMap(x=>Array.from(x.querySelectorAll('a,button,[role=button]'))).find(x=>x.getClientRects().length&&!x.disabled&&!x.closest('.disabled,[aria-disabled=true]')&&Number((x.innerText||x.textContent||'').trim())===n);if(!e)return false;e.click();return true;})()
        """#
        return (await eval(script) as? Bool)==true
    }
    private func tableKey(_ tables:[[String:Any]]) -> String {
        let rows=tables.map { ["headers":$0["headers"] ?? [],"rows":$0["rows"] ?? []] }
        return ((try? JSONSerialization.data(withJSONObject:rows,options:[.sortedKeys])).flatMap{String(data:$0,encoding:.utf8)} ?? "")
    }
    private func pageTables(_ d:[String:Any],_ kind:String)->[[String:Any]] {
        (d["tables"] as? [[String:Any]] ?? []).filter{matches($0,kind)}
    }
    private func stablePage(_ kind:String, differentFrom old:String? = nil) async -> [String:Any]? {
        var previous=""
        for _ in 0..<40 {
            if stopped{return nil}
            if !portal.isLoading {
                let d=await snapshot()
                if d["login"] as? Bool==true{return nil}
                let tables=pageTables(d,kind),key=tableKey(tables)
                if !tables.isEmpty,key != old {
                    let signature="\(d["page"] ?? 0):"+key
                    if previous==signature{return d}
                    previous=signature
                } else {previous=""}
            }
            await pause()
        }
        return nil
    }
    private func readPages(_ kind:String) async -> Bool {
        var seen=Set<String>()
        _ = await eval(#"""
        (()=>{const sel=Array.from(document.querySelectorAll('select')).filter(e=>e.getClientRects().length).find(e=>{const v=Array.from(e.options).map(o=>Number(o.value));return v.includes(10)&&(v.includes(25)||v.includes(50)||v.includes(100))});if(!sel)return false;const best=Array.from(sel.options).filter(o=>Number(o.value)>0&&Number(o.value)<=100).sort((a,b)=>Number(b.value)-Number(a.value))[0];if(!best||sel.value===best.value)return false;sel.value=best.value;sel.dispatchEvent(new Event('change',{bubbles:true}));return true;})()
        """#)
        await pause();await pause()
        guard var current=await stablePage(kind) else{return false}
        // Rewind using numeric page data when the portal opens a cached later page.
        for _ in 0..<100 {
            let page=current["page"] as? Int ?? 0
            if page<=1 && current["hasPrevious"] as? Bool != true {break}
            let old=tableKey(pageTables(current,kind))
            let previousClicked = await click("previous")
            let movedBack = previousClicked ? true : (page>1 ? await clickPagerNumber(page-1) : false)
            guard movedBack,let prev=await stablePage(kind,differentFrom:old) else{return false}
            current=prev
        }
        for _ in 0..<100 {
            if stopped{return false}
            let tables=pageTables(current,kind),key=tableKey(tables)
            guard !tables.isEmpty,seen.insert(key).inserted else{return false}
            pages.append(tables)
            if kind=="grades" {
                gradePages += 1
                gradeRows += tables.reduce(0){$0+(($1["rows"] as? [[String]])?.count ?? 0)}
            }
            let page=current["page"] as? Int ?? 0,total=current["total"] as? Int ?? 0
            let end=current["entryEnd"] as? Int ?? 0,entries=current["entryTotal"] as? Int ?? 0
            let next=current["hasNext"] as? Bool == true
            if total>0 && page>=total{return true}
            if entries>0 && end>=entries{return true}
            if !next {
                // A full non-paginated table is a valid result. A recognized but
                // ambiguous pager remains partial rather than falsely complete.
                return current["pager"] as? Bool != true || (total==0 && entries==0 && page>0 && current["hasPrevious"] as? Bool != true)
            }
            let nextClicked = await click("next")
            let movedForward = nextClicked ? true : (page>0 ? await clickPagerNumber(page+1) : false)
            guard movedForward,let following=await stablePage(kind,differentFrom:key) else{return false}
            current=following
        }
        return false
    }
    private func hasTable(_ d:[String:Any],_ kind:String)->Bool {
        (d["tables"] as? [[String:Any]] ?? []).contains { matches($0,kind) }
    }
    private func navigate(_ kind:String) async -> Bool {
        if await click(kind) { return true }
        if await click("menu") {
            await pause()
            if await click(kind) { return true }
        }
        if await click("home") {
            await pause()
            _ = await waitSnapshot { $0["home"] as? Bool == true || $0["ready"] as? Bool == true }
            if await click(kind) {return true}
            if await click("menu") {await pause(); return await click(kind)}
        }
        return false
    }
    private func capture(_ kind:String) async {
        stage=kind
        label.text="Sincronizzazione: "+(["grades":"voti","tasks":"compiti e verifiche","topics":"argomenti"][kind] ?? kind)
        if await readPages(kind) { if !completed.contains(kind){completed.append(kind)} }
        else {issues.append(kind)}
    }
    private func submitLogin() async -> String {
        guard !loginAttempted,let c=credentials,isLoginHost(portal.url) else{return "login-host-or-state"}
        guard let url=Bundle.main.url(forResource:"axios-login",withExtension:"js",subdirectory:"Web"),
              let logic=try? String(contentsOf:url,encoding:.utf8),
              let data=try? JSONSerialization.data(withJSONObject:c),let json=String(data:data,encoding:.utf8) else{return "login-resource-unavailable"}
        let result=(await eval("("+logic+")("+json+")") as? String) ?? "login-script-unavailable"
        if result=="submitted"{loginAttempted=true;loginSubmitted=true}
        return result
    }
    private func enterFamily() async -> Bool {
        await click("family")
    }
    private func selectSingleProfile() async -> String {
        // Only choose a unique profile. Never guess between siblings or roles.
        let script = #"""
        (()=>{const norm=x=>String(x||'').toLowerCase().replace(/\s+/g,' ').trim();
        const visible=e=>e.getClientRects().length&&!e.disabled&&getComputedStyle(e).visibility!=='hidden';
        const selects=Array.from(document.querySelectorAll('select')).filter(e=>visible(e)&&/alunn|student|figli|profil/i.test([e.id,e.name,e.getAttribute('aria-label'),...Array.from(e.labels||[]).map(x=>x.textContent)].join(' ')));
        if(selects.length!==1)return 'manual';
        const select=selects[0],options=Array.from(select.options).filter(e=>!e.disabled&&e.value&&e.value!=='0'&&!/selezion|scegli/i.test(e.textContent||''));
        if(options.length!==1)return 'manual';
        select.value=options[0].value;select.dispatchEvent(new Event('input',{bubbles:true}));select.dispatchEvent(new Event('change',{bubbles:true}));
        const controls=Array.from((select.form||document).querySelectorAll('button,input[type=submit],a,[role=button]')).filter(visible);
        const button=controls.find(e=>/^(seleziona|conferma|continua|accedi|entra|ok)$/.test(norm(e.innerText||e.value||e.getAttribute('aria-label'))));
        if(button)button.click();return 'selected';})()
        """#
        return (await eval(script) as? String) ?? "manual"
    }
    private func authenticate() async -> [String:Any]? {
        var familyClicked=false,profileClicked=false
        var submittedAt:Date?
        stage="authentication"
        for _ in 0..<110 {
            if stopped{return nil}
            if portal.isLoading {await pause();continue}
            let d=await snapshot()
            if d.isEmpty{await pause();continue}
            if d["login"] as? Bool != true && d["ready"] as? Bool == true{return d}
            if d["invalidCredentials"] as? Bool==true && loginSubmitted {lastAuthIssue="credentialsRejected";return nil}
            if d["strongAuth"] as? Bool==true{lastAuthIssue="strongAuthRequired";return nil}
            if d["login"] as? Bool==true {
                loginFormSeen=true
                if credentials==nil{lastAuthIssue="credentialsMissing";return nil}
                if !isLoginHost(portal.url){
                    if !triedDirectLogin {triedDirectLogin=true;loadFresh(familyLoginURL());await pause();continue}
                    lastAuthIssue="unrecognizedLoginHost";return nil
                }
                if !loginAttempted {
                    let result=await submitLogin()
                    lastAuthIssue=result
                    if result=="submitted"{submittedAt=Date();stage="authentication-submitted"}
                }else if let submittedAt=submittedAt,Date().timeIntervalSince(submittedAt)>30 {
                    lastAuthIssue="authenticationNotConfirmed";return nil
                }
            }else if d["familyLink"] as? Bool==true && !familyClicked {
                familyClicked=await enterFamily();stage="family-register"
            }else if d["profilePrompt"] as? Bool==true && !profileClicked {
                profileClicked=true
                if await selectSingleProfile() != "selected" {lastAuthIssue="profileRequired";return nil}
                stage="student-profile"
            }
            await pause()
        }
        if loginSubmitted {lastAuthIssue="authenticationNotConfirmed"}
        else if !loginFormSeen {lastAuthIssue="portalNotReady"}
        return nil
    }
    private func run(initialSnapshot:[String:Any]? = nil) async {
        let ready: [String:Any]?
        if let initialSnapshot=initialSnapshot { ready=initialSnapshot } else { ready=await authenticate() }
        guard let initial=ready,!stopped else {
            if stopped{return}
            issues.append(lastAuthIssue)
            let status:String
            switch lastAuthIssue {
            case "credentialsMissing":status="credentialsMissing"
            case "credentialsRejected":status="credentialsRejected"
            case "strongAuthRequired":status="strongAuthRequired"
            case "profileRequired":status="profileRequired"
            default:status="authenticationFailed"
            }
            finish(status);return
        }
        authenticated=true
        if let url=portal.url,allowed(url),!isLoginHost(url) {
            home=url
            UserDefaults.standard.set(url.absoluteString,forKey:"forge.axios.home")
        }
        stage="grades"
        if hasTable(initial,"grades") {
            // Prefer the list view, which exposes every dated assessment.
            if await click("list") {await pause()}
            await capture("grades")
        } else if await navigate("grades") {
            _ = await waitSnapshot { d in self.hasTable(d,"grades") || (d["body"] as? String ?? "").contains("Voti (Elenco)") }
            if !(hasTable(await snapshot(),"grades")) { _ = await click("list"); await pause() }
            await capture("grades")
        } else {issues.append("grades")}
        if stopped{return}
        stage="tasks"
        let current=await snapshot()
        let alreadyClass=(current["body"] as? String ?? "").contains("Compiti e Verifiche")
        let classReady = alreadyClass ? true : await navigate("class")
        if classReady {
            _ = await waitSnapshot { ($0["body"] as? String ?? "").contains("Compiti e Verifiche") || self.hasTable($0,"tasks") }
            if await click("tasks") {await pause();await capture("tasks")}
            else if hasTable(await snapshot(),"tasks"){await capture("tasks")}
            else {issues.append("tasks")}
            if await click("topics") {await pause();await capture("topics")}
            else if hasTable(await snapshot(),"topics"){await capture("topics")}
            else {issues.append("topics")}
        } else {issues.append("tasks");issues.append("topics")}
        if stopped{return}
        let last=await snapshot()
        if last["login"] as? Bool==true {
            if !reauthenticated, credentials != nil, !stopped {
                reauthenticated=true
                let previousPages=pages,previousCompleted=completed,previousIssues=issues
                let previousRows=gradeRows,previousPageCount=gradePages
                // Retry the complete read only once. Keep any valid previous data if the new login fails.
                loginAttempted=false;loginSubmitted=false;loginFormSeen=false;triedDirectLogin=true
                pages=[];completed=[];issues=[];gradeRows=0;gradePages=0
                loadFresh(familyLoginURL())
                if let retry=await authenticate(),!stopped {
                    await run(initialSnapshot:retry)
                    return
                }
                if stopped{return}
                pages=previousPages;completed=previousCompleted;issues=previousIssues
                gradeRows=previousRows;gradePages=previousPageCount
            }
            issues.append("sessionExpiredDuringRead");finish("sessionExpired");return
        }
        finish(completed.count==3 && !issues.contains(where:{$0.hasPrefix("keychain")}) ? "ok" : "partial")
    }
}


private enum AxiosCredentials {
    static let service="it.auraforge.axios"
    private(set) static var lastStatus:OSStatus=errSecSuccess
    static func query(_ service:String)->[String:Any] { [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"family"] }
    static func load(service:String = AxiosCredentials.service)->[String:String]? {
        var q=query(service);q[kSecReturnData as String]=true;q[kSecMatchLimit as String]=kSecMatchLimitOne
        var item:CFTypeRef?
        let result=SecItemCopyMatching(q as CFDictionary,&item);lastStatus=result
        guard result==errSecSuccess,let d=item as? Data else{return nil}
        return (try? JSONSerialization.jsonObject(with:d)) as? [String:String]
    }
    static func save(_ c:[String:String],service:String = AxiosCredentials.service)->Bool {
        guard ["school","user","password"].allSatisfy({ !(c[$0] ?? "").isEmpty }),let d=try? JSONSerialization.data(withJSONObject:c) else{return false}
        let status=SecItemUpdate(query(service) as CFDictionary,[kSecValueData as String:d] as CFDictionary);lastStatus=status
        if status==errSecSuccess{return true}
        guard status==errSecItemNotFound else{return false}
        var q=query(service);q[kSecValueData as String]=d;q[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let added=SecItemAdd(q as CFDictionary,nil);lastStatus=added;return added==errSecSuccess
    }
    static func clear(service:String = AxiosCredentials.service){SecItemDelete(query(service) as CFDictionary)}
}

// MARK: - AI response classification (Foundation only)
private func forgeAIResponse(status: Int, data: Data?) -> [String:Any] {
    let object: [String:Any]? = data.flatMap { bytes in
        guard bytes.count <= 4_000_000 else { return nil }
        return (try? JSONSerialization.jsonObject(with: bytes)) as? [String:Any]
    }
    if (200..<300).contains(status), let object = object { return object }
    // Preserve capacity semantics for the web client's reduced-context retry, not raw provider
    // errors (which may echo sensitive request data). Other HTTP failures remain generic.
    let detail = object?["error"] as? [String:Any]
    let diagnostic = ["code", "type", "message"].compactMap { detail?[$0] as? String }
        .map { String($0.prefix(2048)) }.joined(separator: " ")
    let capacity = status == 413 || diagnostic.range(
        of: #"context.length|context window|too large|maximum context|reduce your message|request.*(?:exceeds|exceeding).*token|request.*tokens.*limit|context_length_exceeded"#,
        options: [.regularExpression, .caseInsensitive]
    ) != nil
    if capacity && ![401, 403].contains(status) {
        return ["error": ["code": "context_length_exceeded", "message": "Richiesta AI troppo grande"]]
    }
    return ["error": ["message": "Risposta non valida (HTTP \(status))"]]
}
// MARK: - End AI response classification

// MARK: - Latest notification batch queue
/// Access only from the main queue. A scope cannot start new work before its
/// old asynchronous write settles; pending work coalesces to the most recent request.
struct ForgeLatestBatchQueue<Scope:Hashable, Batch> {
    private var active = Set<Scope>()
    private var pending: [Scope:Batch] = [:]
    mutating func enqueue(_ value:Batch, for scope:Scope) -> Batch? {
        pending.updateValue(value,forKey:scope)
    }
    mutating func begin(_ scope:Scope) -> Batch? {
        guard !active.contains(scope),let value = pending.removeValue(forKey:scope) else { return nil }
        active.insert(scope)
        return value
    }
    func isSuperseded(_ scope:Scope) -> Bool { pending[scope] != nil }
    /// True if the caller's completed batch was superseded while in flight.
    mutating func complete(_ scope:Scope) -> Bool {
        active.remove(scope)
        return pending[scope] != nil
    }
}

// MARK: - End notification batch queue

// MARK: - Local archive (Foundation only)
// All operations, including web process recovery, execute on one serial queue.
// A missing file means first launch. A locked or malformed file must never
// cause the web client to seed a fresh profile over an existing archive.
private final class ForgeArchive {
    let directory: URL
    let queue = DispatchQueue(label: "it.auraforge.archive", qos: .userInitiated)
    private var state: URL { directory.appendingPathComponent("state.json") }
    private var session: URL { directory.appendingPathComponent("session.json") }
    private let limit = 50_000_000
    private let vault: ForgeVault
    private var reference = ""

    init(directory: URL, vault: ForgeVault) {
        self.directory = directory
        self.vault = vault
    }

    private func read(_ url: URL) throws -> Data? {
        do { return try Data(contentsOf: url, options: .mappedIfSafe) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    private func decode(_ data: Data) throws -> [String:Any] {
        guard data.count <= limit,
              let root = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              let schema = root["schema"] as? NSNumber, schema == 1, String(cString: schema.objCType) != "c",
              root["meals"] is [Any], root["targets"] is [String:Any],
              root["workoutArchive"] == nil || root["workoutArchive"] is [Any],
              root["settings"] == nil || root["settings"] is [String:Any]
        else { throw CocoaError(.fileReadCorruptFile) }
        for name in ["archive","weights","photos","weekly","special","rewarded","customRoutines","trainerChat","trainerMemories","rpgShop","favorites","measurements"] {
            if let value = root[name], !(value is [Any]) { throw CocoaError(.fileReadCorruptFile) }
        }
        if let value = (root["settings"] as? [String:Any])?["apiKey"], !(value is String || value is NSNull) {
            throw CocoaError(.fileReadCorruptFile)
        }
        return root
    }

    private func write(_ data: Data, to url: URL) throws {
        guard data.count <= limit else { throw CocoaError(.fileWriteOutOfSpace) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func validateSession(_ data: Data) throws {
        let value = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
        guard value is NSNull || value is [String:Any] else { throw CocoaError(.fileReadCorruptFile) }
    }

    func load() throws -> (String?, String?) {
        let current = try read(session)
        if let current { try validateSession(current) }
        let workout = current.flatMap { String(data: $0, encoding: .utf8) }
        if current != nil && workout == nil { throw CocoaError(.fileReadCorruptFile) }
        guard let data = try read(state) else { return (nil, workout) }
        let root = try decode(data)
        let userSettings = root["settings"] as? [String:Any]
        let key = userSettings?["apiKey"] as? String ?? ""
        reference = key.hasPrefix(ForgeVault.prefix) ? key : ""
        if !key.isEmpty && !key.hasPrefix(ForgeVault.prefix) {
            // Migrate the previous build before injecting the state into WebKit.
            let migrated = try saveState(data)
            return (String(decoding: migrated, as: UTF8.self), workout)
        }
        guard let json = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        return (json, workout)
    }

    func saveSession(_ data: Data) throws {
        try validateSession(data)
        try write(data, to: session)
    }

    @discardableResult
    func saveState(_ data: Data, restore: Bool = false) throws -> Data {
        var root = try decode(data)
        if restore {
            guard root["workoutArchive"] is [Any] else { throw CocoaError(.fileReadCorruptFile) }
            if let bytes = try read(session),
               !(try JSONSerialization.jsonObject(with: bytes, options: .fragmentsAllowed) is NSNull) {
                throw NSError(domain:"AuraForge",code:26,userInfo:[NSLocalizedDescriptionKey:"Concludi la sessione prima del ripristino."])
            }
            if let previous = try read(state) {
                _ = try decode(previous)
                try write(previous, to: directory.appendingPathComponent("state-before-cloud-restore.json"))
            }
        }
        var settings = root["settings"] as? [String:Any] ?? [:]
        let key = settings["apiKey"] as? String ?? ""
        var next = key
        var output = data
        let replacing = !key.isEmpty && !key.hasPrefix(ForgeVault.prefix)
        if replacing {
            if !reference.isEmpty && vault.lookup(reference) == key {
                next = reference
            } else {
                next = try vault.insert(key)
            }
        } else if !key.isEmpty && key != reference {
            throw CocoaError(.fileReadCorruptFile)
        }
        do {
            if replacing {
                settings["apiKey"] = next
                root["settings"] = settings
                output = try JSONSerialization.data(withJSONObject: root, options: .withoutEscapingSlashes)
            }
            try write(output, to: state)
        } catch {
            if next != reference && !next.isEmpty { vault.remove(next) }
            throw error
        }
        if reference != next && !reference.isEmpty { vault.remove(reference) }
        reference = next
        return output
    }
}

private struct ForgeVault {
    static let prefix = "gsk_forge_ref_"
    let insert: (String) throws -> String
    let lookup: (String) -> String?
    let remove: (String) -> Void
}
// MARK: - Device credentials
private extension ForgeVault {
    static func query(_ id: String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"it.auraforge.groq", kSecAttrAccount as String:id]
    }
    static func fetch(_ id: String) -> String? {
        var request = query(id)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static let device = ForgeVault(insert: { value in
        let id = prefix + UUID().uuidString
        var request = query(id)
        request[kSecValueData as String] = Data(value.utf8)
        request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(request as CFDictionary, nil) == errSecSuccess, fetch(id) == value else {
            SecItemDelete(query(id) as CFDictionary)
            throw NSError(domain: "AuraForge", code: 25, userInfo: [NSLocalizedDescriptionKey:"Portachiavi non disponibile. Sblocca iPhone e riprova."])
        }
        return id
    }, lookup: fetch, remove: { id in
        SecItemDelete(query(id) as CFDictionary)
    })
}
