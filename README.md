# AuraForge 2.4.0 — Premium Overhaul (build 82)

Applicazione iPhone ibrida Swift/UIKit + WKWebView. Il bundle identifier resta `it.auraforge.personal`.

## Sorgenti e collaudo

- [`src/`](src/) contiene il progetto XcodeGen, app, widget, risorse, codice Web e test.
- [`src/README.md`](src/README.md) descrive l'architettura, la compilazione e le prove riproducibili.
- [`src/CHANGELOG_PREMIUM.md`](src/CHANGELOG_PREMIUM.md) contiene le modifiche della revisione.
- [`src/QA_REPORT.md`](src/QA_REPORT.md) distingue test realmente eseguiti, fixture e limiti.
- [Workflow di compilazione](.github/workflows/auraforge-test-build.yml): Release standard e HealthRelease (HealthKit), non firmate.

Su macOS con Xcode e XcodeGen: `cd src && xcodegen generate`, poi aprire `AuraForge.xcodeproj`. Per aggiornare un'installazione esistente preservare identificatore, contenitore, App Group e archivi, con firma/provisioning adatti. Non disinstallare l'app come scorciatoia per aggiornare. L'IPA unsigned non è direttamente installabile su iPhone senza una procedura di firma appropriata.

Il pacchetto sorgente di consegna non include cache, prodotti compilati, dipendenze rigenerabili né lo ZIP storico duplicato.
