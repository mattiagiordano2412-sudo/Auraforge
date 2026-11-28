# AuraForge · revisione nativa iOS

## Baseline e ripristino

Il binario dell’IPA 75 distribuita coincide byte per byte con quello del workflow 46075109772, commit 15723f1. Le risorse Web dell’IPA differiscono da GitHub in quattro file e aggiungono 23 file tra moduli, stili e asset. Il branch QA a3bcfa3 ha compilato su macOS 26 ma ha eseguito un solo XCTest, fallito in attesa del frame Metal. main contiene la Build 40. Le Build 74 e 75 originali rimangono riferimenti immutati. Il branch dedicato parte da a3bcfa3 e committa prima il Web della distribuzione per ripristinarlo separatamente da qualsiasi implementazione.

## Inventario e cause

| Area | Funzioni da preservare | Rischio / causa osservata |
| --- | --- | --- |
| Home e dock | onboarding, statistiche, ingresso Coach, priorità e impostazioni | WKWebView produce schermata e tab, UIKit sovrappone dock e attore. Il renderer Metal dipende da WKWebView.takeSnapshot, annullato durante scroll e cambi di schermata. Il clock della lente è separato dal refresh ottico. |
| Palestra | schede, giorni, modifica e spostamento AI, allenamento, cardio, timer, GIF, storico, record, XP | La sessione vive in uno storage separato. La navigazione deve sparire durante set e recupero. Il calcolo degli XP muscolari usa tutto l’archivio con fallback ai totali accumulati. |
| Cibo | diario, foto reali, stime, inserimento, preferiti, storico, piani professionali, tutele per età | La UI deve rispettare i vincoli del dominio e riusare le azioni esistenti. |
| Studio | Axios, voti validi, agenda, compiti, verifiche, calendario, argomenti, flashcard, mappe, aiuto, Focus Mode | Keychain e connettore Axios sono Swift; gli strumenti di studio condividono stato e azioni nel modulo Web. |
| Trainer | chat, allegati, storico, follow-up, cambi alle schede e rollback, scorciatoie e voce | Il loop dell’attore è accoppiato al rimpiazzo DOM e il preloader riparte quando cambia la visibilità; il messaggio è gestito da clock separati. |
| RPG | XP, rank, livelli, missioni, skill, titoli, cosmetici, record, celebrazioni | Esistono già ledger e ID per le ricompense. Riutilizzare quelle regole e mantenere storico e soglie. |
| Servizi iOS | ActivityKit, WidgetKit, iCloud, notifiche, HealthKit con firma, movimento, posizione, fotocamera | App e widget hanno bundle ID distinti. Verifiche di autorizzazione e provisioning su hardware obbligatorie. |

## Approccio

1. Importare la risorsa Web distribuita e preservare i servizi, dati e flussi completi.
2. Usare una superficie Apple clear con campionamento del contenuto a composizione continua. Integrare il movimento e la deformazione nel clock fisico della lente. Eliminare il readback da WKWebView per la navigazione.
3. Spostare una schermata alla volta verso SwiftUI con dati proiettati e azioni applicative reali. Una sola fonte scrivibile, con salvataggio e compatibilità preesistenti. Spostare il player in un componente con ciclo vita indipendente dal DOM per le superfici native.
4. Usare gli asset originali per le parti già illustrate e generare soltanto anatomia e stemmi mancanti. Mantenere gli hotspot anatomici distinti dalle figure.
5. Compilare su macOS, eseguire XCTest con conteggio esplicito, registrare un ciclo di test, esportare screenshot, analizzare e correggere le regressioni, generare l’IPA arm64 dallo stesso commit.

## Ricerca

- Apple [WWDC25, SwiftUI, capitolo Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/323/), [UIGlassEffect clear](https://developer.apple.com/documentation/uikit/uiglasseffect/style/clear), [GlassEffectContainer](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views), [CADisplayLink](https://developer.apple.com/documentation/quartzcore/cadisplaylink/preferredframeraterange) e [transizioni zoom](https://developer.apple.com/documentation/swiftui/zoomnavigationtransition). La composizione di sistema evita la lettura della superficie sorgente in memoria e rispetta le politiche iOS.
- [Kube](https://kube.io/blog/liquid-glass-css-svg/) separa profilo ottico, campionamento e highlight. I displacement SVG applicati al backdrop hanno limiti di compatibilità. [Gentpan](https://github.com/gentpan/liquidglass) (MIT) campiona una texture sorgente e una mappa della lente. [Ybouane](https://github.com/ybouane/liquidglass) carica una rappresentazione del DOM in WebGL. [Cocolayuan](https://github.com/cocolayuan/liquid-glass) clona la scena e riallinea il filtro. [Archisvaze](https://github.com/archisvaze/liquid-glass) (MIT) usa displacement SVG o uno shader Three.js su una texture. Utile come riferimento ottico, ciascuno aggiungerebbe una seconda rappresentazione del contenuto.
- [IchimTeodor](https://github.com/IchimTeodor/LiquidGlassTabBar) usa un SDF, un profilo di ingrandimento fold-free e uno snapshot caricato a inizio trascinamento. È utile per analizzare i profili ottici ma mantiene una texture congelata per la durata del gesto. Non è stata incorporata alcuna di queste librerie.

## Matrice di collaudo

| Verifica | Evidenza attesa |
| --- | --- |
| Avvio, onboarding e Home | fixture persistente isolata, screenshot, metriche reali della fixture |
| Navigazione | cinque sezioni, rientro durante moto, drag da un estremo all’altro, fotogrammi intermedi e deformazione, video |
| Vetro | impostazione persisted on/off, Reduce Transparency, bordo continuo sul contenuto in scroll |
| Mascotte | pixel differenti e posa differente nel tempo, stop e ripresa, Reduce Motion |
| Palestra, cibo, studio, trainer | navigazione, tap delle azioni e ritorno, screenshot, esercizi completi, pasti senza foto, ciclo AI e Axios con un account autorizzato |
| Dati | modifica e riavvio, Keychain, upgrade locale con schema 1, sessione attiva, rollback |
| RPG | nove rank, archivio storico, protezione dalle ricompense duplicate, dati età |
| Integrazioni | HealthKit, GPS in background, Live Activity, Dynamic Island, widget, notifiche, camera e iCloud su dispositivo firmato |
| Prestazioni | Core Animation e memoria su dispositivo, prova prolungata e consumo, dichiarare FPS soltanto se misurati |
| Rilascio | arm64 iPhone, widget nel pacchetto, risorse coerenti con il commit, checksum SHA-256, verifica della firma dopo sideload |
