# AuraForge – aggiornamenti dal telefono

Build 83 introduce il canale personale per l'intero pacchetto Web: HTML, CSS, JS, immagini e risorse, sostituiti insieme e verificati tramite manifesto HTTPS e SHA-256. Non scarica codice Swift, binari, profili o entitlements: iOS richiede una nuova app firmata per tali modifiche. Usare questo canale soltanto per la distribuzione personale compatibile; per App Store/TestFlight distribuire le nuove funzionalità con il normale processo di revisione Apple. Il codice non tenta di aggirare la firma iOS.

Manifesto pubblico sul ramo di rilascio, senza credenziali o dati utente. Per un aggiornamento Web futuro, modificare tutte le risorse necessarie, preservare compatibilità del bridge nativo e schema archivio, eseguire test completi, aumentare monotonamente build e versione del pacchetto Web; generare il manifesto **solo dopo il collaudo**:

    python3 updates/generate_manifest.py --version 2.4.2 --build 84 --min-native-build 83

Il minimo nativo deve corrispondere al requisito effettivo. Se è superiore al binario installato, l'app segnala la necessità di una nuova versione iOS anziché installare codice incompatibile. Pubblicare risorse e manifesto in un unico commit sulla branch di rilascio. Il sistema scarica un pacchetto intero, verifica path, dimensione e hash, non modifica risorse native e non sovrascrive l'archivio. Il precedente pacchetto rimane attivo fino alla conferma del rendering del nuovo; se il primo caricamento non riesce, si ripristina quello precedente. L'icona è verde solo dopo verifica, rossa quando una nuova versione è disponibile e grigia quando il controllo non riesce. Un download interrotto non attiva alcun file. Non incrementare il manifesto per un lavoro non rilasciato.
