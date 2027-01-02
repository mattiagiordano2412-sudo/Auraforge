# AuraForge B82: aggiornamenti nativi configurabili

Il menu aggiornamenti è accessibile anche dall'intestazione. Il canale preconfigurato usa un file dati HTTPS nella repository del progetto, senza account, token o password nel client. Il file pubblico contiene soltanto configurazione e media di esercizi: mai credenziali, diari, ricette personali o dati utente. La client app verifica l'origine HTTPS esatta e rifiuta i redirect. Il digest SHA-256 verifica integrità, non è una firma indipendente; le autorizzazioni GitHub controllano chi può pubblicare sul progetto. Il percorso Ed25519 già esistente resta supportato e, se configurato con la chiave pubblica nel bundle o tramite gestione iOS, prevale. Nessuna chiave privata è nel client.

Il formato schema 2 descrive la UI nativa e il comportamento di componenti già compilati:
- ordine delle quattro sezioni Home, cinque sezioni Pasti, sette sezioni Soldi e cinque tab
- dimensioni di titoli, kcal, anello, spazi, schede, tasti, animazioni palestra
- etichette dei cinque comandi frequenti, con testi brevi
- avanzamento automatico al prossimo esercizio dopo una serie realmente registrata, incrementi di carico e recupero, visibilità ultimo carico
- porzioni iniziali delle ricette e tre direttive culinarie predefinite, mantenendo sicurezza e vincoli alimentari
- alimenti aggiuntivi, animazioni GIF sostitutive per ID già presenti nel catalogo.
 
Gli aggiornamenti sono snapshot completi strettamente validati, con numero crescente, applicazione atomica e aggiornamento SwiftUI in memoria. Nessuna cancellazione o sostituzione del diario o delle serie. Nessuna esecuzione di script, binari o librerie scaricati. Non si può aggiungere una nuova API iOS, cambiare entitlements o sostituire codice Mach-O senza reinstallare una build firmata; nuove funzionalità esterne alle primitive compilate richiedono un aggiornamento nativo. Il client non modifica autorizzazioni, credenziali, destinazioni delle API o regole di sicurezza.

## Preparare un pacchetto

Partire da `publish_feed.DEFAULT` per completare tutti i campi della policy. Usare le GIF autorizzate sotto gli ID del catalogo, codificando i byte in base64. Limiti: 2 MB per GIF, 10 MB totali, max 100 frame e 768px per dimensione, budget 24 milioni di pixel per animazione. Il client convalida i media tramite ImageIO. Aumentare sempre `catalogVersion`; conservare tutti i media e gli alimenti che devono rimanere attivi. Preparare con `python3 UpdateDocs/publish_feed.py --payload payload.json --out feed-new.json --previous-version 1`. Controllare tutto prima di sostituire il solo file `UpdateDocs/feed-v2.json` nel branch ci/ios-b73. Un update del solo feed non avvia la ricompilazione iOS.

Test: verifica Python del publisher, controlli Swift sia percorso GitHub sia Ed25519 e prova XCTest di aggiornamento di interfaccia e default ricetta. Il test XCTest usa un pacchetto locale esclusivamente DEBUG, non un download reale. Il primo feed reale applica dimensioni più grandi per titolo e kcal. Il link non richiede credenziali, ma la raggiungibilità va verificata realmente.

## B83: estensione a nuove funzioni senza IPA

Schema 3 aggiunge `features.pages`: schermate native con identità stabile, campi numerici/toggle/testo, risultati calcolati, collegamenti interni, azioni esplicite e condizioni di visibilità. Le espressioni usano uno stack limitato: costante, input, metrica di riepilogo, operazioni aritmetiche, confronti, min/max, arrotondamento, assoluto e scelta condizionale. Nessun loop, chiamata arbitraria, filesystem, rete o permesso. La memoria dei moduli è privata e locale; il tasto Salva la rende persistente. Le azioni possono aprire i flussi nativi ricette, foto pasto, allenamento AI e analisi business (sempre con intervento dell'utente), navigare o cambiare un campo locale. Gli aggregati di dieta e finanza sono letti solo localmente, non inviati al feed. Le pagine compaiono in Profilo → Strumenti solo se pubblicate.

Il feed schema 3 v2 offre un nuovo esempio funzionante di bilancio pre-pasto. B83 necessario per interpretare schema 3; dopo B83 gli strumenti compatibili si possono aggiungere, riorganizzare e cambiare per feed. Restano inevitabili nuove build solo per nuove primitive/API/renderer nativi, non per nuove combinazioni delle primitive già integrate.

## B84: clip native a 50 fps

Aggiunto il renderer video AVFoundation con AVQueuePlayer/AVPlayerLooper, muto e rispettoso di Riduci movimento. Le clip MP4 H.264 in Exercise, prima della firma, hanno priorità rispetto ai vecchi GIF integrati. Lo schema 3 accetta anche `videos` con ID esercizio, MP4 base64, durata 0,25–12s, massimo 60 fps, 1080px e 2 MB per clip, solo una traccia video senza audio. Immagini e video sono mutuamente esclusivi per ID; aggiornamenti totali limitati a 10 MB di media. Il pacchetto privata delle 16 animazioni dell'utente è inserito nell'IPA personale dopo compilazione e prima firma; non è pubblicato nel repository.
