## 2.4.1 (83) — Aggiornamenti personali in-app

- Indicatore aggiornamenti nelle impostazioni: rosso disponibile, verde verificato, grigio offline.
- Sostituzione integrale del pacchetto Web mediante manifesto HTTPS, SHA-256, staging e attivazione dopo avvio riuscito.
- Ripristino automatico della versione precedente in caso di caricamento fallito; nessuna modifica al contenitore dati durante il trial.
- Gate di compatibilità con il binario nativo: modifiche Swift o alle autorizzazioni richiedono un aggiornamento iOS firmato.

# AuraForge 2.4.0 — build 82
## Prima integrazione, cinque revisioni complete e una correzione nativa mirata
Identificatore `it.auraforge.personal` conservato. Baseline di sviluppo più recente 86319e8 (2.3.5/74); la branch main originale non è stata modificata. Versione 2.4.0, build 82. Il nuovo progetto è stato sviluppato senza reimpostare l'archivio utente.

### Design, navigazione e accessibilità
- Design system condiviso tra Home, palestra, cibo, studio e Coach con gerarchia e controlli più coerenti, safe area, contrasto, focus, riduzione movimento e adattamento su larghezze iPhone.
- Timer palestra con area di tocco di almeno 44 px; etichette accessibili per input Coach, invio, rimozione foto e navigazione.
- Coach con presentazione semplificata, mantenendo identità e mascotte. Campi e fogli più leggibili, con focus visibile e supporto Escape nei test browser.
- Impostazioni: validazione prima di modificare qualunque campo; rifiuto di peso negativo, quantità d'acqua fuori intervallo o passi frazionari. Macronutrienti derivati esplicitamente in sola lettura.

### Allenamento e progressione
- Mappa muscolare interattiva fronte/retro con gruppi, serie senza doppio conteggio, livello, XP, esercizi e date. Il grafico di progressione include tutto lo storico datato in periodi aggregati, non solo otto settimane. Le serie senza data rimangono nel totale e sono indicate a parte.
- Record più chiari: massimo carico, ripetizioni associate a quel carico, massimo numero di ripetizioni e massimo volume di una serie sono registri distinti con data, quando presente; carico ignoto e cardio non generano record di forza.
- Nessun limite di 250 allenamenti; paginazione nello storico e nel diario. Il volume registrato non è una misura diretta di crescita muscolare.
- Verificati workout completo, pause/recupero dopo reload e salvataggio singolo dell'allenamento parziale con piano originale preservato.

### Coach AI e alimentazione
- Contesto esplicito, memoria persistente con consenso, dati registrati e stime distinti, limiti alle richieste, convalida strutturata di azioni, anteprima, conferma, salvataggio e annullamento.
- Rifiuto di payload non validi, scope per giorno ed esercizio, richieste puramente consultive non trattate come mutazioni. Stime pasti: anteprima di ingredienti/quantità e conferma prima di registrare.
- Retry limitato anche per risposte incomplete o non decodificabili; operazioni ambigue non vengono registrate arbitrariamente.
- Contesto fitness: volume datato degli ultimi 28 giorni e ultimi carichi effettivamente registrati nell'intero storico; disponibilità cardio e protezioni conservative per età sconosciuta.
- Nessuna chiamata a provider reale nei test; chiavi non esposte.

### Brain Forge e registro
- Mappe e flashcard validate, citazioni testuali, contrasto ai duplicati, conservazione di oltre 350 flashcard; rilevazione di risposte duplicate, ripasso offline e chiavi distinte per segni matematici diversi.
- Trasmissione automatica del testo dei compiti al provider rimossa: consenso esplicito per richiesta di sintesi, materiale non citato escluso dal testo presentato come fondato.
- Sincronizzazione registro Axios preserva stato e metadati locali di completamento; non fonde compiti distinti solo perché hanno prefissi o punteggiatura simili.
- Verifiche con fixture sintetiche, non con accesso ad account scolastici reali.

### Native e affidabilità dei dati
- Scrittura archivio seriale, migrazione Keychain, controlli formato/sessione e backup dello stato precedente prima del ripristino.
- Importazione locale/iCloud con conferma esplicita, validazione schema e salvataggio verificato prima di sostituire i dati in memoria; quota esaurita o import rifiutato non distruggono l'archivio precedente. Credenziali e autorizzazioni luogo isolate.
- Corrette race condition nei promemoria: serializzazione per categoria, richieste obsolete scartate, cancellazione e sostituzione ordinate; callback geografiche obsolete/precisione limitata filtrate. Ripristino WebView su errore di navigazione.
- Opzione HealthRelease separata per firma con entitlement HealthKit. La variante Release standard non include la lettura Salute; entrambe richiedono firma e autorizzazioni adeguate. Nessuna pubblicazione App Store.

## Verifiche eseguite localmente sulla build 77 (integrazione)
Sei suite Node, due suite Swift/Foundation (archivio e coda promemoria), parsing Swift con DEBUG+HEALTHKIT, nove suite Python/Chromium: tutte superate nel ciclo integrato. Dettagli e limiti in QA_REPORT.md. Una asserzione immediata della schermata di recupero era risultata intermittente in una prova isolata del revisore; il successivo ciclo integrato è riuscito. I test sintetici non dimostrano funzionamento fisico dei servizi, 60 FPS o qualità AI reale. Il rapporto CI separato attesta la compilazione e i test effettivamente eseguiti sulla Mac runner.

## Secondo ciclo — build 78
- **Schede salvate**: nuova libreria di copie indipendenti delle sedute, nome univoco, rinomina e applicazione con conferma a un solo giorno già programmato, cancellazione della sola copia; storico, altri giorni e originali non vengono toccati. Impedisce applicazione automatica a luogo incompatibile; richiede verifica di attrezzatura e limitazioni. Modifica manuale: tutti i valori convalidati prima di salvare; nessuna mutazione parziale, vuoti rifiutati, serie/ripetizioni/recupero interi, zero kg legittimo.
- **Accessibilità**: etichette dei pulsanti allenamento e selezione delle opzioni, campi foto opzionali accessibili via tastiera, recupero con area di tocco adeguata; onboarding più leggibile a 320 px, zoom 1,5× in Chromium; nessun overflow nei flussi testati.
- **Foto/pasti**: annullare la selezione durante lettura/compressione non riapre il foglio e non salva immagine né attribuisce XP. L'AI per foto richiede azione/consenso esplicito, modalità manuale disponibile offline, valori/porzioni convalidati e risposte tardive non sovrascrivono altre schermate o giornate.
- **Brain Forge**: compiti in scadenza oggi visibili anche dopo l'orario scolastico; migrazione parziale delle preferenze promemoria, mappa accessibile senza controlli annidati, evidenza significativa e criteri concettuali per le interrogazioni. Fallimento salvataggio locale non fa avanzare il ripasso o attribuire progressi.
- **Integrità e privacy**: protezione da markup attraverso backup non fidati e chiavi JSON pericolose; immagini non locali non caricate; attribuzione XP/reward di foto e allenamento inclusa nella stessa transazione con rollback su quota o salvataggio fallito. Reset bloccato se attività attiva e confermato dopo scrittura.
- **iOS**: coda Live Activity seriale, cancellazione contestuale GPS/gym/cibo anche dopo ritiro consenso, accesso foto limitato gestito correttamente. Fix del selettore accessibilità nel test di scrolling: il filmato del run 34 aveva mostrato correttamente la lunga scheda e la successiva mappa, ma l'asserzione del primo esercizio non soddisfatta. Il test nuovo richiede sia l'acknowledgment della route sia l'esercizio nel tree accessibilità e prova scrolling; esito da CI del commit finale.
- **Verifiche locali build 78**: 7 suite Node, 2 Foundation, parsing Swift, 16 Chromium, tutte superate nel ciclo integrato. Nessuna chiamata a provider reali, nessun accesso ad account o archivio utente reale. La compilazione e i test iOS sono tracciati separatamente.

## Terzo ciclo — build 79
- **Salvataggi verificati**: flashcard/interrogazioni e missioni attendono la conferma effettiva del ponte iOS, gestiscono doppio tocco, errore e rollback; impostazioni, peso e calendario vengono prima preparati, poi salvati, senza cancellare i campi o attribuire benefici prima dell'ACK.
- **Concorrenza**: test riproduceva un template non salvato che riappariva dopo un secondo salvataggio concorrente. Ora le scritture confermate native non possono interlevarsi con altre azioni mutanti; navigazione/chiusura restano possibili, scrittura in background rinviata a dopo successo o rollback. Rifiuti booleani delle scritture native non vengono più ignorati.
- **AI allenamento**: rettifiche del riepilogo non possono inventare carichi, tempi o serie, né propagare una modifica a tutte le righe. Anteprima con modifiche esatte, conferma richiesta, undo persistente. Piano settimanale a focus invariato mantiene la scheda personalizzata e verifica il contesto prima di applicare.
- **Progressi**: grafico peso cronologico dell'intero storico con campionamento che conserva estremi e primo/ultimo dato, distinta pesata registrata vs valore profilo; minori senza delta/target, colori neutrali. Record e mappa muscolare non riaggregano l'intero archivio a ogni selezione: cache invalidata da sostituzione dell'archivio. Campione Chromium sintetico (5000 sedute, 40.000 serie, 12 selezioni) mediana handler sincrono circa 17,95→10,5 ms; non è misura di FPS o performance hardware.
- **UI/UX e recupero**: messaggi non bloccanti non coprono i pulsanti principali né cambiano layout; ingredienti/quantità prima dei totali stimati; correzioni leggibili su 320 px; disclosure AI precisa. I campi e il cursore vengono preservati nei rerender della stessa schermata solo se il valore sorgente non è cambiato; nessun mantenimento di password/file. Schermata d'errore offre retry, ritorno Home ed esportazione senza azzeramento.
- **Calendario/RPG**: dati legacy non leggibili non fanno scomparire navigazione, né vengono sovrascritti; aggiunta/rimozione transazionali, missioni malformate non generano premi.
- **QA**: nuova diagnostica dell'albero accessibilità se la prova nativa della scheda lunga fallisce, senza rimuovere l'asserzione prevista. Test browser con ponte nativo **simulato** e rifiuto, ritardi, sovrapposizioni e permessi negati. Compilazione Apple e XCTest riportati separatamente a partire dal run del commit finale.

**Collaudo locale build 79:** 39 suite (9 Node, 2 Foundation, 28 browser) concluse con successo e parsing Swift. Non equivale ad attestazione delle integrazioni su iPhone fisico; il collaudo macOS è documentato separatamente.

## Quarto ciclo — build 80 (collaudo in corso)
- **Privacy manifest Apple**: dichiarati i motivi d'uso `CA92.1` (preferenze locali all'app) e `1C8F.1` (snapshot tra app ed estensione nell'App Group); inserito manifest anche nel bundle widget, con verifica specifica nel packaging. Riferimento: [documentazione Apple sulle API soggette a motivazione](https://developer.apple.com/documentation/BundleResources/describing-use-of-required-reason-api). Non costituisce approvazione App Store o attestazione delle pratiche di conservazione dei provider esterni: queste vanno verificate prima di un'effettiva pubblicazione.
- **Provider AI nativo**: gli errori di capacità HTTP (es. `context_length_exceeded`) attivano un retry con contesto ridotto, senza riportare al WebView il testo diagnostico potenzialmente sensibile del provider. Gli errori di autenticazione rimangono distinti e non attivano retry.
- **Retrocompatibilità allenamento 2.2.8**: se una versione precedente aveva già scritto il riepilogo ma non ancora chiuso la sessione, il nuovo salvataggio non duplica la seduta e non attribuisce di nuovo XP. Confronto circoscritto alla stessa sequenza di serie, durata e timestamp successivo all'avvio; sedute distinte restano distinte.
- **Revoca del consenso registro**: i messaggi precedenti che potrebbero includere il registro non sono riutilizzati come contesto del Coach dopo la disattivazione; i messaggi locali restano visibili. I nuovi turni registrano la provenienza del contesto, così da mantenere il contesto non scolastico successivo.
- **Transazioni a mezzanotte**: il cambio giorno viene differito mentre un salvataggio confermato è in corso. Riprendere l'app dopo mezzanotte non può più archiviare un pasto in attesa di ACK, né vanificare il rollback se iOS rifiuta la scrittura.
- **Tastiera e fogli**: focus recuperato all'apertura di un foglio annidato, layout adattato quando la tastiera riduce la sola viewport visuale, pulsanti e campi conservati senza confondere lo zoom con la tastiera. Verifica automatizzata della geometria con viewport simulata (non tastiera iOS fisica).
- **XCTest di persistenza**: aggiunto scenario isolato che modifica realmente il nome tramite Impostazioni, aspetta l'ACK dal bridge Swift, termina l'app e riavvia senza fixture, usando un WKWebView non persistente. Le fixture di UI non accedono a portachiavi reali, registro, posizione, notifiche o backup iCloud. Il risultato del nuovo XCTest va attestato dal run macOS della build finale.
- **Contapassi e timer durante salvataggio**: risposte del contapassi divenute obsolete o ricevute durante un ACK non aggiornano il giorno precedente; il tentativo viene ripreso sul giorno corretto. La conclusione automatica del timer di studio aspetta che una scrittura concorrente termini, evitando che il rollback di un workout annulli premi XP/Aura legittimi della sessione studio. Regressioni con esito ACK positivo e negativo.

## Quinto ciclo - build 81
- **Archivio e ripristino**: impedito il salvataggio automatico di uno stato obsoleto mentre il reset o ripristino iCloud attende la conferma Swift. Dopo il commit, il nuovo stato viene applicato prima di attendere ulteriori callback di iCloud; le scritture ordinarie sono differite e riprese soltanto a transazione conclusa. Test riproduceva un archivio cancellato che ricompariva e un backup ripristinato sovrascritto; ora entrambe le situazioni preservano il risultato confermato.
- **Coach e attrezzatura**: dichiarazioni negative («senza manubri», «senza cyclette») e attrezzi distinti (kettlebell, bici da strada) non vengono più interpretati come disponibilità di manubri/cyclette. Vincoli applicati al catalogo, alla generazione settimanale e ai suggerimenti di recupero, senza riscrivere le schede utente.
- **Grafico progressi**: date complete con anno, minimo/massimo registrati anche nella descrizione accessibile, nuova pesata inizializzata dall'ultima misurazione reale se presente. Nessuna modifica dell'archivio fino a conferma.
- **Brain Forge e foto**: impedito l'avvio di una richiesta AI durante la decodifica delle immagini selezionate. Stato di caricamento esplicito, limite di durata e gestione errori; l'analisi di studio e compiti riceve tutte le pagine completate senza invio prematuro.
- **CI**: compilazioni standard e HealthKit serializzate per ridurre la contesa del runner Apple. Entrambe restano separate e la seconda può partire anche se la prima non riesce; i risultati devono essere verificati individualmente.
- **Sessione precedente non leggibile**: all'avvio una sessione legacy danneggiata non viene più cancellata automaticamente. Schermata di recupero con esportazione della copia originale; per continuare, previa conferma, copia del dato raw nell'archivio (`recoveredWorkoutSessions`) e verifica del salvataggio prima di chiudere la sessione. Se una fase fallisce, l'originale rimane disponibile; la riapertura nativa rilegge l'archivio dal disco. Non tenta di inventare le serie mancanti.

## Sesto ciclo - build 82
- **Simulatore e tastiera iOS**: il test reale ha mostrato una zona del foglio Impostazioni tagliata dopo il pan di WKWebView con tastiera aperta. Allineato il contenitore sia all'altezza sia all'offset della visual viewport, aggiornando anche quando cambia solo lo scorrimento. Il test riproduce offset 180→90 px, ripristino e mantenimento del valore; non altera la gestione del pinch zoom.
- **XCTest**: il controllo Palestra usa lo Switch identificato dall'albero accessibilità iOS anziché un Button inesistente; mantenuto il requisito di contenuto renderizzato. Per il test conferma impostazioni, viene chiusa esplicitamente la tastiera e verificata la raggiungibilità del pulsante prima del salvataggio, senza indebolire la verifica del nome dopo il riavvio.
- **Impostazioni sempre raggiungibili**: una sola azione «Salva impostazioni», fissa nel footer del foglio invece di due pulsanti duplicati dentro un contenuto lungo. È lo stesso handler transazionale con le stesse validazioni: dati invalidi non vengono salvati, i campi restano modificabili. Test con 320×568, 402×778 e 430×932 e viewport ridotta/spostata.
