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
