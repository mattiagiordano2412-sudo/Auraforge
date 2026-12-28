# Matrice di collaudo AuraForge
Basata su prove con dati sintetici, non su archivi o account reali.

| Area | Verifica locale | Risultato |
|---|---|---|
| Primo avvio, permessi, upgrade | upgrade_ui.py: onboarding, età minore, schema 1, 501 allenamenti, 106 giorni diario, XP/foto/misure/schede/memoria preservati | PASS |
| Home, palestra, cibo, studio, trainer | upgrade_ui.py/accessibility_ui.py: larghezze 320/393/430, navigazione, focus, accessibilità controlli | PASS |
| Workout, recupero, cardio | workout_ui.py: 8 serie, 7 recuperi, 2 cardio; workout_resume_ui.py: sostituzione esercizio, pausa, reload, archivio unico, piano preservato | PASS |
| Mappa muscolare, record, storico | upgrade_ui.py: selezione mappa e 501 allenamenti, progressione intera e paginazione; muscle-chart-test.cjs e strength-records-test.cjs: date, 501 mesi, record separati, carico ignoto/cardio | PASS |
| Cibo e diario | upgrade_ui.py: inserimento, reload, modifica/cancellazione; refinements-test.cjs | PASS |
| AI, memoria, errori, undo | coach-guards.cjs e coach-web.py: memoria/reload, azioni ambigue, preview, salvataggio, undo, offline, errore/quota, minori, retry limitato e risposte mancanti | PASS |
| Brain Forge | study_ui.py: 8 risposte sintetiche; study_privacy_ui.py: consenso, citazioni, 360 carte, segni matematici, assegnazioni distinte | PASS |
| Registro | axios-login-test.cjs e axios-parser-test.cjs: fixture login e parsing, alias, voti ripetuti e pagine; test UI statuizioni/compiti sintetici | PASS |
| Calendario, ricerche, missioni, impostazioni | extended_ui.py: creazione e ricerca impegno, reload/annullamento, missione AI offline, diagnostica, impostazioni invalide, stati vuoti | PASS |
| Archivio, restore e credenziali | native-archive-test.sh (Foundation, Keychain simulato): upgrade 500 workout, corruzione, sessione attiva e checkpoint; archive-restore.py: formato/annullamento/quota, 501 workout e foto, riavvio | PASS |
| Promemoria e Swift | native-reminder-queue-test.sh: coalescenza, cancellazione, scope indipendenti; `swiftc -frontend -parse -D DEBUG -D HEALTHKIT` | PASS, parsing non equivale a compilazione SDK |
| Performance sintetica | Revisore QA: cinque tab su Chromium Linux mobile viewport, dataset 0/501/5000 workout, mediane handler sincroni ~3,8–6,6 ms | campione, non FPS |
| App iOS, simulatori e firma | Separato rapporto di GitHub Actions (verificare run del commit finale) | non attestato dal test locale |
| Provider reale, login Axios reale, foto/GPS/HealthKit, iCloud, notifiche, widget, Dynamic Island su dispositivo | Nessun hardware o account reale utilizzato | NON ESEGUITO |
| VoiceOver/Dynamic Type/FPS reali | Browser e attributi verificati, non dispositivo/accessibilità completa | NON ESEGUITO |

Riprodurre: vedi README.md. Browser con rete esterna disabilitata e fixture sintetiche. Un precedente test immediato per stato di recupero su browser isolato è risultato intermittente ed è riuscito al nuovo tentativo; il ciclo integrato ha superato la stessa prova. Non si presume copertura esaustiva di ogni possibile percorso o dato.

## Secondo ciclo integrato: build 78
Tutte le 7 suite Node, 2 script Foundation, parsing Swift e 16 suite Chromium hanno restituito exit code 0. Sette aggiunte Chromium: archivio/iniezione e quota foto, controllo accessibilità approfondito (320×568 scuro e 430×932 con preferenza di sistema chiara, UI volutamente scura, zoom 1,5×), fitness/PR/foto e cancellazione ritardata, alimentazione con consenso e valori zero, libreria schede/validazione manuale, scuola/promemoria e quota, salvataggio workout transazionale. Il test libreria include annullamento, applicazione confermata, rename e delete senza modificare storia o gli altri giorni.

Native CI storico build 76, run 52191078065: iOS device compile riuscita, packaging IPA unsigned riuscito e contenuto verificato (bundle corretto, binario e widget presenti), XCTest 2/3 superati. Il test di scrolling fallì nella verifica dell'elemento iniziale; filmato e screenshot mostrano la lunga scheda effettivamente visibile e mappa raggiunta. Build 78 aggiunge accessibilità esplicita, verifica route e selettore più robusto; non si considera superato prima di nuova esecuzione. Il rapporto finale di compilazione deve riportare l'esito CI del commit consegnato, non quello del run storico.

## Terzo ciclo integrato: build 79
Nuove prove mirate a rettifica dell'allenamento AI (risposte ostili/non richieste, cancellazione e conferma, undo dopo riavvio), rifiuto e ritardo del bridge nativo simulato (peso, profilo, schede, calendario, missioni, flashcard), concorrenza salvataggi, archivio legacy malformato, peso e cronologia, feedback non bloccante, conservazione draft/caret, invalidazione cache su restore. Il confronto del tempo sincrono di selezione muscolo su Chromium Linux con 5000 workout × 8 serie ha registrato mediane 17,95 ms prima e 10,5 ms dopo su due campioni di 12 selezioni: non è un benchmark FPS su iPhone. La suite performance-report-ui.py registra un campione ripetibile, senza promettere 60 FPS.

**Esito build 79, ciclo locale finale:** 9 suite Node, 2 suite Foundation, 28 suite Chromium/browser inclusa la misura sintetica, parsing Swift con DEBUG+HEALTHKIT: tutti terminati con codice 0. La ripetizione del campione di selezione muscolo sulla build integrata ha riportato 8,55 ms di mediana; varia in funzione del carico della macchina. Il collaudo Apple SDK/XCTest e i relativi artefatti sono separati e devono riferirsi al commit finale. Le prove con ponte simulato consentono di verificare le risposte negate/ritardate, non sostituiscono il dispositivo fisico.
