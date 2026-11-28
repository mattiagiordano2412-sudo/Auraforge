# AuraForge 2.4.1 · Build 77

- Allenamento attivo, recupero, cardio e riepilogo in SwiftUI su iOS 26 e successivi. GIF originali con un decoder condiviso con la mascotte.
- Controlli nativi per serie, carico e durata del recupero. Pausa, ripresa e modifiche del timer calcolate su una scadenza assoluta.
- Il motore esistente gestisce salvataggio della sessione, record, XP, correzioni Trainer e servizi iOS per i timer. I comandi delle viste native sono verificati rispetto alla fase corrente della seduta.
- La pipeline verifica anche il recupero in pausa dopo un riavvio e il percorso da cardio al salvataggio nello storico.
- Il progetto si genera con XcodeGen dalla directory src. I comandi hanno la stessa struttura della Build 76. Per il pacchetto usare il nome AuraForge_2.4.1-Build77-Workout.ipa.

# AuraForge 2.4.0 · Build 76

- Home, Cibo, Palestra, Studio e Trainer hanno una superficie SwiftUI e usano la stessa persistenza e gli stessi servizi della Build 75. I flussi di dettaglio conservano l’implementazione esistente durante la migrazione.
- Preferenza del vetro salvata in iOS e sincronizzata con le schermate WebKit. Impostazioni di aspetto in una sheet iOS, progressione e missioni SwiftUI, con controlli di accessibilità. Il dock resta utilizzabile con l’opzione vetro disattivata.
- Lente mobile in UIGlassEffect clear, con deformazione e inerzia governata da CADisplayLink. Rimossa la dipendenza del dock dagli snapshot WebKit.
- Player nativo con GIF originali, cambio posa al termine del ciclo, ripresa dal fotogramma in pausa, gestione Reduce Motion e decodifica fuori dal thread UI.
- Trainer con due scorciatoie illustrate, bozza SwiftUI, storico e percorso allegati esistenti. La Home lascia il coach in silenzio.
- Muscle Ranked acquisisce le figure anteriore e posteriore e nove stemmi bitmap generati con ImageGen. L’XP continua a derivare dall’intero archivio con il fallback accumulato della Build 75.
- Disattivati i nuovi riconoscimenti XP per obiettivi proteici. I punti già registrati sono preservati.
- Chiave Groq migrata dal JSON al Keychain sullo stesso dispositivo, con esclusione dalla copia iCloud.
- Pipeline macOS per IPA arm64, controlli di provenienza, XCTest con conteggio vincolante, allegati e registrazione del simulatore.

## Compilazione riproducibile

Da macOS con Xcode 26 e XcodeGen, eseguire nella directory src:

```sh
xcodegen generate
xcodebuild -project AuraForge.xcodeproj -scheme AuraForge -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ARCHS=arm64 build
mkdir -p Payload
cp -R build/Build/Products/Release-iphoneos/AuraForge.app Payload/
ditto -c -k --keepParent Payload AuraForge_2.4.0-Build76-Native.ipa
```

L’IPA richiede rifirma per l’iPhone. App e widget richiedono profili compatibili. La configurazione HealthRelease attiva HealthKit e richiede la relativa capability. Per mantenere l’accesso all’archivio di un’installazione esistente usare lo stesso identificatore e una firma con accesso ai gruppi e al Keychain originali. Esportare il backup prima di sostituire l’installazione.

Per i test usare lo scheme AuraForge su un simulatore iOS 26. Il workflow di questo branch conserva screenshot, video e riepilogo xcresult. Le integrazioni dipendenti dalla firma richiedono iPhone fisico.
