# AuraForge 2.4.0 — build 78
## Prima integrazione e doppia revisione indipendente
Identificatore `it.auraforge.personal` conservato. Baseline di sviluppo più recente 86319e8 (2.3.5/74); la branch main originale non è stata modificata. Versione 2.4.0, build 78. Il nuovo progetto è stato sviluppato senza reimpostare l'archivio utente.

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
