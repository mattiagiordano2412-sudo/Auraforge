# AuraForge 2.4.1 (83) · aggiornamento Web integrale

Progetto iPhone XcodeGen, identificatore invariato `it.auraforge.personal`. Base verificata `main` 9ef3c5c1c19afd383ee9c6da428087990c44452f (2.2.8/40). Questa versione prosegue dal suo discendente 86319e829617f5b5c96e36b3644e26c2ce01b176 (2.3.5/74) per includere il registro, le schede, Brain Forge, i widget e la barra UIKit già sviluppati. Usare questi sorgenti modificabili. Lo ZIP storico nella radice Git è obsoleto e non è incluso nel pacchetto sorgente di consegna.

## Mappa del codice e modifiche

- App/AuraForge.swift contiene avvio, WKWebView, bridge, archivi e permessi. Scritture seriali, controllo formato e sessione attiva, salvataggio prima del ripristino, migrazione della chiave Groq in Keychain e restrizioni sull’origine delle richieste. Se la migrazione fallisce, riprovare con dispositivo sbloccato. Conservare il contenitore esistente.
- App/ForgeGlassDock.swift ospita la navigazione UIKit. App/ForgeNativeExtras.swift, Shared e Widgets gestiscono sincronizzazione, widget e Live Activities. La coda web recupera lo stato più recente dopo una risposta tardiva e sospende i tentativi falliti per 30 secondi.
- App/Web/index.html è il punto di ingresso effettivo. Il rendering è ancora ibrido con più estensioni di modal e action. I diversi pannelli condividono auraforge-interface.css. Cambiano gerarchia, controlli, contrasto, tastiera, focus delle finestre, movimento ridotto e leggibilità sugli schermi piccoli. Home mostra valori registrati rispetto al riferimento, con sedute settimanali al posto delle calorie per i minorenni.
- auraforge-history.js aggrega tutte le serie valide senza duplicare i muscoli nella stessa serie. Le sagome SVG esistenti ora rispondono al tocco. Storico giornaliero, otto settimane, esercizi, livello e XP si consultano anche tramite pulsanti. Il dato misura lavoro registrato. Storico allenamenti e diario alimentare vengono caricati a pagine. Eliminato il taglio del diario a 90 giorni, corretto il passaggio da coins ad aura. Nessun recupero automatico di dati già cancellati da versioni precedenti.
- Trainer e auraforge-coach.js separano intenzione, contesto e dati mancanti. Aggiunti consenso e memoria esplicita, limiti alle richieste, convalida e conferma delle modifiche, annullamento e protezioni per minori. I suggerimenti rapidi compilano una bozza. Conferma del salvataggio per chiave e inserimento, modifica e rimozione dal diario.
- Studio e Brain Forge verificano riferimenti al testo, relazioni e cicli nelle mappe, duplicati delle schede, domande incomplete e punteggi. Livelli di spiegazione e ripasso offline. La verifica di una citazione testuale non prova la correttezza semantica. Il riconoscimento delle formulazioni equivalenti richiede il modello.
- Il codice storico comprende percorsi duplicati per navigazione, impostazioni, studio e schede. Le modifiche sono mirate ai percorsi attivi. Una riscrittura completa richiede ulteriori test di compatibilità.

## Riproduzione

Dalla directory che contiene project.yml, con Node, Python Playwright, Chromium e Swift disponibili, eseguire:

```sh
set -e
for t in Tests/*.cjs; do node "$t"; done
for t in Tests/*.sh; do bash "$t"; done
swiftc -frontend -parse -D DEBUG -D HEALTHKIT App/*.swift Shared/*.swift Widgets/*.swift Tests/*.swift
for t in Tests/*.py; do python "$t"; done
```

Per un browser locale impostare CHROMIUM al percorso dell’eseguibile. Impostare SNAPS a una cartella esistente per le immagini di upgrade_ui.py. I test usano dati sintetici. Il test Swift estrae dal sorgente l’archivio Foundation e usa un portachiavi simulato.

Su macOS con Xcode e XcodeGen eseguire `xcodegen generate` e aprire AuraForge.xcodeproj. Il workflow auraforge-test-build.yml compila Release arm64 senza firma e avvia XCTest su simulatore iOS 26. Controllare separatamente il risultato del job e l’artefatto. Per l’installazione su dispositivo servono firma e autorizzazioni adeguate anche per l’estensione.

## Copertura eseguita sul primo ciclo locale

- Quattro suite Node superate per login/registro Axios, voti ripetuti e alias, nutrizione e Ranked, timeout/errori e vincoli del coach.
- Test archivio Swift superato per primo avvio, aggiornamento di 500 allenamenti, migrazione credenziali, riavvio, archivio danneggiato e ripristino protetto. Parsing Swift superato. Nessuna compilazione SDK Apple locale.
- upgrade_ui.py superato con onboarding in sei passi, profilo minorenne, aggiornamento schema 1, 501 allenamenti, 106 giorni di diario, XP, dati precedenti, interazione mappa, paginazione, inserimento e rimozione pasto dopo riavvio, archivio illeggibile. Controllo di larghezza delle cinque sezioni a 320×568, 393×852 e 430×932. Ispezione visiva mirata di Home, Palestra, Cibo, Studio, Trainer, onboarding, mappa, progressi e impostazioni.
- workout_ui.py superato con creazione piano, otto serie, sette recuperi, due timer cardio abbreviati, riepilogo, salvataggio e rilettura. coach-web.py superato con memoria, annullamento, azioni non richieste, offline, duplicati, spazio esaurito, protezioni per minori e consenso. study_ui.py superato con otto risposte simulate.
- Ulteriori verifiche necessarie per piani manuali complessi, record, fotografie e riconoscimento, calendario, missioni, impostazioni, diagnostica e ogni stato di errore. Restano da verificare Groq reale, registro autenticato, accessibilità con VoiceOver e caratteri grandi, GPS, fotocamera e galleria, HealthKit, notifiche negate, iCloud, widget, Dynamic Island, riavvio del processo iOS, consumo memoria e frequenza dei fotogrammi. Il test browser non equivale al collaudo di queste funzioni.


Aggiornamenti personali in-app: [procedura e limiti](../updates/README.md). Il componente Swift rimane firmato e invariato; il canale aggiorna integralmente le risorse Web senza reinstallare.
