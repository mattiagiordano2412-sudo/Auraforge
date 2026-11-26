# Progetto AuraForge

Per la 2.2.20, build 52, consulta [LEGGIMI.md](../LEGGIMI.md) e [COLLAUDO.md](../COLLAUDO.md). Le note qui sotto descrivono le versioni precedenti.

# AuraForge 1.7.3 — Build 11

- Diagnostica GPS nativa indipendente dalla ricerca POI: indirizzo tramite reverse geocoding, coordinate locali, accuratezza e timestamp. Precisione non garantita a livello civico. Coach: consenso separato per categoria di luogo vicino, senza indirizzo o coordinate; doppia conferma per suggerimenti e cooldown. Nessun tracciamento in background.
- Notifiche: rilevazione stato autorizzazione, gestione errore iOS, apertura impostazioni, scheduling condizionato. Non può aggirare restrizioni di iOS o della firma.
- Modali: header fisso, corpo scrollabile, footer per azioni importanti; porzioni espandibili, macro allineate, dettagli palestra compatti.
- Piano professionista: importazione TXT/PDF con testo/foto, analisi via Groq con consenso; verifica e conferma dei valori prescritti per adulti entro limiti applicativi. Minorenni: indicazioni qualitative e documento consultabili, non budget restrittivo.
- Fumetti adattivi, mascotte Home leggermente più grande; animazioni e bundle ID invariati.

Verifiche: node --check, swiftc -frontend -parse (non typecheck iOS), test Chromium 393 × 760 con bridge simulato: navigazione sei sezioni, GPS diagnostico, contesto coach senza indirizzo, notifiche negate, estrazione e salvataggio piano adulto, ricalcolo porzioni, modal allenamento. Groq, CoreLocation, PDFKit e notifiche reali richiedono test su iPhone; IPA da compilare tramite GitHub Actions.

# AuraForge 1.7.0 — Soft Forge (build 8)

Rework visuale del progetto 1.6. Bundle ID invariato. Sorgente XcodeGen, non IPA.
- Home con composizione a due colonne, monete e anello dinamici, mascotte animata, fumetto contestuale, quattro metriche, pulsante pasto e missione.
- Palette piatta corallo/antracite, tipografia di sistema, pannelli arrotondati, navigazione uniforme.
- 16 icone generate con ImageGen e convertite in PNG trasparenti, applicate come maschere tintabili. Controlli secondari senza equivalente mantengono SVG esistenti.
- Funzioni, dati locali, animazioni WebP e integrazioni native esistenti mantenuti. Nessuna modifica ai criteri nutrizionali.
- Chiavi API non incluse nel pacchetto; configurazione già presente nell'app.

Test: Node --check; navigazione delle sei schermate in Chromium con localStorage simulato e atlanti iniziali incorporati nel test; avanzamento fotogrammi Home e Trainer. Il test non è una compilazione Xcode né una verifica su iPhone. Gli storici lunghi possono scorrere. Esportare un backup prima di aggiornare.

### 1.7.1 — iOS rendering repair
- Embedded PNG icons instead of CSS masks; two pre-colored variants for navigation.
- Native looping GIFs, cropped consistently, 180 px for home and 384 px for trainer. Pose changes every 45 seconds.
- Enlarged trainer artwork; adaptive food layout with usable empty state; neutral workout ring has a visible icon.
- Nutrition policy, storage schema and bundle identifier unchanged.
- Chromium UI tests used embedded GIF bytes because local navigation is blocked in the environment. Real WKWebView / Xcode build remains untested.

### 1.7.2 — Navigation, setup and native interactions (build 10)
- Simplified Trainer: animated mascot, speech and chat; auxiliary functions remain in settings or the relevant sections.
- Rounded Aura counter and shorter UI labels. Lightweight page/card transitions, press states and animated progress indicators, with reduced-motion support.
- Onboarding now has six steps, including individually requested iOS permissions and optional Groq API key. Existing users can open the same panel in Settings.
- Core Location requests best available accuracy, accepts fresh readings, rejects imprecise fixes and cancels timed-out searches. Nearby gym matching requires consecutive accurate observations; only foreground use, no movement history sent to AI.
- Native selection, light-impact and success haptics. Haptic test in Settings.
- Existing storage schema, bundle identifier and nutrition settings retained.
- Tested: JS syntax, Swift parser, Chromium navigation and permission/key persistence using a simulated native bridge. GIF bytes embedded only in browser test due to local URL restrictions. Actual iOS GPS, haptic motor, permission prompts, frame rate and Xcode build require on-device validation.
