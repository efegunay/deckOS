/* Kod haritasının içeriği. index.html bunu okur, denetle.mjs projeyle karşılaştırır.
   Parça kimliği "dosya/yolu#ad". İçinde # olmayan bağlantı dış sistemdir: "macOS: CGEvent".
   kod   : dosyadan aynen alınan satırlar, "…" atlanan yeri gösterir
   akislar.adimlar : [kimlik, açıklama, değer]; kimlik null ise henüz kurulmamış bağ
   gorevler : en yenisi üstte; dosyalar [yol, eklenen, silinen] */
window.HARITA = {
 "proje": {
  "ad": "deckOS",
  "amac": "deckOS, iPad'i veya iPhone'u Mac'in kumandası yapar. Tuşa dokunursun, iş Mac'te yapılır."
 },
 "haric": [
  ".agents/skills/swiftui-expert-skill/",
  ".agents/skills/swiftui-pro/",
  ".claude/skills/swiftui-expert-skill",
  ".claude/skills/swiftui-pro",
  "docs/images/",
  "Apps/DeckRemote/Assets.xcassets/",
  "Packages/DeckCore/Package.resolved",
  "skills-lock.json",
  "LICENSE"
 ],
 "yapi": {
  "yollar": [
   {
    "ad": "Dokunuş",
    "durum": "calisiyor",
    "not": "iPad yalnızca \"şu tuşa basıldı\" der",
    "dosyalar": [
     "Apps/DeckRemote/DeckControls.swift",
     "Apps/DeckRemote/DeckRemoteApp.swift",
     "Apps/DeckRemote/RemoteConnection.swift"
    ],
    "baglar": [
     true,
     true
    ],
    "sistem": "Mac'teki deckOS",
    "sistemAdi": "Şifreli ağ bağlantısı"
   },
   {
    "ad": "Eylem",
    "durum": "calisiyor",
    "not": "HostServer önce HostSession'a sorar, izin çıkarsa çalıştırır",
    "dosyalar": [
     "Apps/DeckHost/HostServer.swift",
     "Apps/DeckHost/ActionRunner.swift"
    ],
    "baglar": [
     true
    ],
    "sistem": "Uygulamalar, klavye, pencereler",
    "sistemAdi": "macOS"
   },
   {
    "ad": "Eşleşme",
    "durum": "calisiyor",
    "not": "QR'daki sır 120 saniye geçerli",
    "dosyalar": [
     "Apps/DeckHost/HostServer.swift",
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift",
     "Packages/DeckCore/Sources/DeckCore/Pairing.swift"
    ],
    "baglar": [
     true,
     true
    ],
    "sistem": "Eşleşmek isteyen cihaz",
    "sistemAdi": "iPad veya iPhone"
   },
   {
    "ad": "Ses",
    "durum": "calisiyor",
    "not": "Sesi Mixr değiştirir, deckOS ondan ister",
    "dosyalar": [
     "Apps/DeckHost/ActionRunner.swift",
     "Apps/DeckHost/MixrClient.swift",
     "Packages/DeckCore/Sources/DeckCore/Mixr.swift"
    ],
    "baglar": [
     true,
     true
    ],
    "sistem": "Uygulama sesleri",
    "sistemAdi": "Mixr"
   },
   {
    "ad": "Müzik programı",
    "durum": "calisiyor",
    "not": "Mesajı DeckCore hazırlar, OutputSender yollar",
    "dosyalar": [
     "Apps/DeckHost/ActionRunner.swift",
     "Apps/DeckHost/OutputSender.swift"
    ],
    "baglar": [
     true
    ],
    "sistem": "FL Studio, Ableton, Logic",
    "sistemAdi": "MIDI ve OSC"
   },
   {
    "ad": "Claude izni",
    "durum": "calisiyor",
    "not": "Claude Code'un sorusu iPad'de kart olarak çıkar",
    "dosyalar": [
     "Apps/DeckHost/ClaudePermissionServer.swift",
     "Apps/DeckHost/HostServer.swift",
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift"
    ],
    "baglar": [
     true,
     true
    ],
    "sistem": "İzin kartı",
    "sistemAdi": "iPad"
   },
   {
    "ad": "Ayarlar",
    "durum": "calisiyor",
    "not": "Düzenleyicideki değişiklik hemen dosyaya yazılır",
    "dosyalar": [
     "Apps/DeckHost/PageEditorView.swift",
     "Apps/DeckHost/DeckHostApp.swift",
     "Apps/DeckHost/HostStore.swift"
    ],
    "baglar": [
     true,
     true
    ],
    "sistem": "config.json",
    "sistemAdi": "Mac'in diski"
   },
   {
    "ad": "Betik tuşu",
    "durum": "bekliyor",
    "not": "config.json'a yazılabiliyor, çalıştıran kod henüz yok",
    "dosyalar": [
     "Packages/DeckCore/Sources/DeckCore/Actions.swift",
     "Apps/DeckHost/ActionRunner.swift"
    ],
    "baglar": [
     false
    ],
    "sistem": "Kabuk ve AppleScript",
    "sistemAdi": "macOS"
   }
  ],
  "ortak": [
   "Packages/DeckCore/Sources/DeckCore/Protocol.swift",
   "Packages/DeckCore/Sources/DeckCore/Messages.swift",
   "Packages/DeckCore/Sources/DeckCore/Input.swift",
   "Packages/DeckCore/Sources/DeckCore/State.swift",
   "Packages/DeckCore/Sources/DeckCore/HostConfig.swift",
   "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift"
  ],
  "ortakNot": "İki uygulamanın da kullandığı tarifler ve iPad tarafının kararları"
 },
 "files": {
  ".agents/agents/hydrogen-worker.md": {
   "kisa": "Yardımcı ajan tarifi",
   "ozet": "Küçük ve sınırları belli kod işlerini temiz bağlamda yapan yardımcı ajanın tarifi.",
   "parcalar": []
  },
  ".agents/skills/bitir/SKILL.md": {
   "kisa": "PR kapatma becerisi",
   "ozet": "`/bitir` komutu: PR kapanmadan önce değişiklik dökümü, son doğrulama ve yerel inceleme adımları.",
   "parcalar": []
  },
  ".agents/skills/deckos-workflow/SKILL.md": {
   "kisa": "Çalışma akışı becerisi",
   "ozet": "deckOS'ta bir işe başlarken kapsamı, güvenlik etkisini ve çalıştırılacak doğrulama komutlarını anlatır.",
   "parcalar": []
  },
  ".agents/skills/devir/SKILL.md": {
   "kisa": "İş devretme becerisi",
   "ozet": "`/devir` komutu: süren bir PR'ı kısa bir nota çevirir, yeni sohbet oradan devam eder.",
   "parcalar": []
  },
  ".claude/agents/reviewer.md": {
   "kisa": "İnceleyici ajan",
   "ozet": "PR açılmadan önce değişikliği bağımsız gözle okuyan, dosya değiştirmeyen ajanın tarifi.",
   "parcalar": []
  },
  ".claude/hooks/pre-commit-check.sh": {
   "kisa": "Commit öncesi denetim",
   "ozet": "Her `git commit` öncesi boşluk hatalarına bakar. DeckCore dosyası değiştiyse derleyip testleri de çalıştırır.",
   "parcalar": []
  },
  ".claude/hooks/test-lock.sh": {
   "kisa": "Test kilidi",
   "ozet": "Mevcut test dosyalarının değiştirilmesini engeller. Yeni test dosyası eklemek serbesttir.",
   "parcalar": []
  },
  ".claude/lead-instructions.md": {
   "kisa": "Koordinatör kuralları",
   "ozet": "İşleri dağıtan Claude'un kuralları: önce brief, model seçimi ve bitti tanımı.",
   "parcalar": []
  },
  ".claude/settings.json": {
   "kisa": "Claude Code ayarları",
   "ozet": "Commit denetimi ve test kilidi kancalarını Claude Code'a bağlayan ayar dosyası.",
   "parcalar": []
  },
  ".claude/skills/onboard/SKILL.md": {
   "kisa": "Repoyu tanıma becerisi",
   "ozet": "Bir işe başlamadan önce repoyu tanıma ve CLAUDE.md'nin güncelliğini kontrol etme adımları.",
   "parcalar": []
  },
  ".claude/skills/ponytail/SKILL.md": {
   "kisa": "En küçük değişiklik",
   "ozet": "İşi çözen en küçük değişikliği yapmayı ve kısa yanıt vermeyi anlatan beceri.",
   "parcalar": []
  },
  ".claude/skills/task-brief/SKILL.md": {
   "kisa": "Brief hazırlama",
   "ozet": "Bir isteği hedefi, riski ve kabul komutu belli bir iş tarifine çevirme becerisi.",
   "parcalar": []
  },
  ".github/workflows/apps-macos.yml": {
   "kisa": "macOS CI",
   "ozet": "Mac ve iPad uygulamalarını GitHub'ın macOS makinesinde derler. Yalnızca uygulama dosyaları değişince çalışır.",
   "parcalar": []
  },
  ".github/workflows/deckcore-linux.yml": {
   "kisa": "Linux CI",
   "ozet": "DeckCore'u Linux'ta derler ve testlerini çalıştırır. Her PR'da çalışır, İngilizce metin denetimini de yapar.",
   "parcalar": []
  },
  ".gitignore": {
   "kisa": "Git'in atladıkları",
   "ozet": "Git'in görmezden geleceği dosyalar: derleme çıktısı ve üretilen Xcode dosyaları gibi.",
   "parcalar": []
  },
  "AGENTS.md": {
   "kisa": "Codex kuralları",
   "ozet": "Codex'in inceleme kuralları ve ajanların ortak çalışma düzeni.",
   "parcalar": []
  },
  "Apps/DeckHost/AbletonScript.swift": {
   "kisa": "Ableton betiğini kurar",
   "ozet": "DeckCore'daki sabit Ableton Live betiğini Live'ın betik klasörüne yazar.",
   "parcalar": []
  },
  "Apps/DeckHost/ActionRunner.swift": {
   "kisa": "Eylemi çalıştırır",
   "ozet": "Denetimden geçen tuş eylemini Mac'te yapan yer: uygulama açar, kısayol gönderir, Mixr'a komut verir.",
   "parcalar": [
    {
     "ad": "ActionRunner.run",
     "tur": "fonksiyon",
     "ne": "Tuşun eylemini başlatır. Tuş Mac'te onay istiyorsa önce soru penceresi açar.",
     "sozde": [
      "eylem yoksa başarısız say",
      "onay istemiyorsa hemen yap",
      "aynı tuş zaten bekliyorsa yok say",
      "Mac'te sor",
      "onaylanırsa ve tuş değişmediyse yap"
     ],
     "kod": [
      "func run(_ control: ControlConfig, current: @escaping (String) -> ControlConfig?,",
      "         completion: @escaping (Bool) -> Void) {",
      "    guard let action = control.action else { return completion(false) }",
      "    guard control.confirmOnMac else { return perform(action, controlID: control.controlID, completion) }",
      "    // \"Confirm on Mac\" (K8): the action runs only after \"Run\" on the Mac.",
      "    guard running.begin(control.controlID) else { return }",
      "    ConfirmPrompt.ask(title: Self.promptTitle(control.title, action)) { [weak self] ok in",
      "        guard let self else { return }",
      "        self.running.end(control.controlID)",
      "        // \"Cancel\" is the user's choice, not a failure; a changed control does not run.",
      "        guard ok, let now = current(control.controlID), now.action == action else { return }",
      "        self.perform(action, controlID: control.controlID, completion)",
      "    }"
     ],
     "cagirir": [
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.perform",
      "Apps/DeckHost/ActionRunner.swift#ConfirmPrompt.ask",
      "Packages/DeckCore/Sources/DeckCore/RunningActions.swift#RunningActions.begin"
     ]
    },
    {
     "ad": "ActionRunner.perform",
     "tur": "fonksiyon",
     "ne": "Eylemin türüne göre Mac'te yapılacak işi seçer.",
     "sozde": [
      "uygulama açmaysa aç",
      "klavye kısayoluysa tuşları gönder",
      "Apple Kestirmesiyse programı çalıştır",
      "ses eylemiyse Mixr'a ilet",
      "MIDI veya OSC ise mesajı yollat",
      "tanımadığı eylemde başarısız dön"
     ],
     "kod": [
      "private func perform(_ action: Action, controlID: String, _ completion: @escaping (Bool) -> Void) {",
      "    switch action {",
      "    case .openApp(let bundleID, let display):",
      "        openApp(bundleID, display: display, completion)",
      "    case .keyboardShortcut(let shortcut):",
      "        if let bundleID = shortcut.bundleID {",
      "            sendShortcut(shortcut, to: bundleID, controlID: controlID, completion)",
      "        } else {",
      "            completion(Self.post(shortcut))",
      "        }",
      "…",
      "case .appleShortcut(let name):",
      "    // argv, no shell; the name is from the Mac's config (security.md 5, K3).",
      "    runProcess(\"/usr/bin/shortcuts\", [\"run\", name], controlID: controlID, completion)",
      "case .system(let system):",
      "…",
      "     .mixrInputMute:",
      "    runMixr(action, event: .key(.down), completion)",
      "case .obs(let a):",
      "…",
      "    // Channel, note, address and arguments come from the Mac's config (K3).",
      "    completion(output?(controlID, .key(.down)) ?? false)",
      "case .claudeNewSession(let folder, let terminal):",
      "…",
      "    }",
      "}",
      ""
     ],
     "cagirir": [
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.openApp",
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.post",
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.runProcess",
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.runMixr",
      "Apps/DeckHost/OutputSender.swift#OutputSender.send"
     ],
     "not": "Hangi uygulamanın açılacağı Mac'teki config'den gelir. Ağdan yalnızca \"basıldı\" bilgisi gelmiştir."
    },
    {
     "ad": "ActionRunner.runInput",
     "tur": "fonksiyon",
     "ne": "Fader veya döner düğme değerini Mixr'a, MIDI'ye ya da OSC'ye verir.",
     "sozde": [
      "eylem sayı almıyorsa başarısız say",
      "MIDI veya OSC ise mesajını yollat",
      "değilse Mixr'a ilet"
     ],
     "kod": [
      "func runInput(_ control: ControlConfig, event: InputEvent, completion: @escaping (Bool) -> Void) {",
      "    guard let action = control.action, action.acceptsValue, !control.confirmOnMac else {",
      "        return completion(false)",
      "    }",
      "    switch action {",
      "    case .midi, .osc:",
      "        completion(output?(control.controlID, event) ?? false)",
      "    default:",
      "        runMixr(action, event: event, completion)",
      "    }",
      "}"
     ],
     "cagirir": [
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.runMixr",
      "Apps/DeckHost/OutputSender.swift#OutputSender.send"
     ]
    },
    {
     "ad": "ActionRunner.runMixr",
     "tur": "fonksiyon",
     "ne": "Eylemi Mixr isteğine çevirtir ve yollar.",
     "sozde": [
      "adımı olmayan ses tuşunda bir şey yapma",
      "isteği hazırlat",
      "Mixr kapalıysa başarısız say",
      "yolla"
     ],
     "kod": [
      "private func runMixr(_ action: Action, event: InputEvent, _ completion: @escaping (Bool) -> Void) {",
      "    // A volume key without `step` does nothing (config.md); that is not a failure.",
      "    switch (action, event) {",
      "    case (.mixrAppVolume(_, nil), .key), (.mixrOutputVolume(nil), .key): return completion(true)",
      "    default: break",
      "    }",
      "    guard let mixr, let request = mixr.state.request(for: action, event: event) else {",
      "        return completion(false)",
      "    }",
      "    mixr.send(request, completion: completion)",
      "}",
      ""
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Mixr.swift#MixrState.request",
      "Apps/DeckHost/MixrClient.swift#MixrClient.send"
     ]
    },
    {
     "ad": "ActionRunner.openApp",
     "tur": "fonksiyon",
     "ne": "Uygulamayı açar veya öne getirir. Ekran seçilmişse pencerelerini oraya taşır.",
     "sozde": [
      "uygulamayı bul, yoksa başarısız say",
      "aç ve öne getir",
      "gizliyse göster",
      "ekran belirtilmişse pencereleri taşı"
     ],
     "kod": [
      "private func openApp(_ bundleID: String, display: String?, _ completion: @escaping (Bool) -> Void) {",
      "    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {",
      "        return completion(false)",
      "    }",
      "    let configuration = NSWorkspace.OpenConfiguration()",
      "    configuration.activates = true",
      "    NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, error in",
      "        DispatchQueue.main.async { [weak self] in",
      "            // Unhide a hidden app so \"switch to\" always shows it.",
      "            _ = app?.unhide()",
      "            completion(error == nil)",
      "            guard let self, let app, let display else { return }"
     ],
     "cagirir": [
      "macOS: NSWorkspace.openApplication"
     ]
    },
    {
     "ad": "ActionRunner.post",
     "tur": "fonksiyon",
     "ne": "Klavye kısayolunu gerçek bir klavyeden gelmiş gibi yollar.",
     "sozde": [
      "Erişilebilirlik izni yoksa başarısız dön",
      "tuşa basma ve bırakma olaylarını kur",
      "⌘ ⌥ ⌃ ⇧ tuşlarını ekle",
      "öndeki uygulamaya veya verilen sürece yolla"
     ],
     "kod": [
      "static func post(_ shortcut: KeyboardShortcut, to pid: pid_t? = nil) -> Bool {",
      "    guard AXIsProcessTrusted(), (0...127).contains(shortcut.keyCode) else { return false }",
      "    let source = CGEventSource(stateID: .hidSystemState)",
      "    let key = CGKeyCode(shortcut.keyCode)",
      "    guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),",
      "          let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else {",
      "        return false",
      "    }",
      "…",
      "if let pid {",
      "    down.postToPid(pid)",
      "    up.postToPid(pid)",
      "} else {",
      "    down.post(tap: .cghidEventTap)",
      "    up.post(tap: .cghidEventTap)",
      "}",
      "return true"
     ],
     "cagirir": [
      "macOS: CGEvent"
     ],
     "not": "Bu adda bir fonksiyon daha var. O, medya tuşlarını yollar."
    },
    {
     "ad": "ActionRunner.runDynamic",
     "tur": "fonksiyon",
     "ne": "Mac'in doldurduğu sayfalardaki eylemi yapar: uygulamayı öne getirir, taşır, kapatır veya müzik programına mesaj yollar.",
     "sozde": [
      "müzik mesajıysa yolla",
      "Final Cut öndeyse kısayolu gönder",
      "uygulama hâlâ aynı mı, bak",
      "öne getir, taşı veya normal yoldan kapat"
     ],
     "kod": [
      "func runDynamic(_ run: DynamicRun, completion: @escaping (Bool) -> Void) {",
      "    switch run {",
      "    case .output(let messages):",
      "        completion(sendMessages?(messages) ?? false)",
      "…",
      "    guard let running = Self.running(app) else { return completion(false) }",
      "    _ = running.unhide()",
      "    completion(running.activate())",
      "case .app(.moveWindows(let app, let display)):",
      "…",
      "    guard let running = Self.running(app), app.bundleID != \"com.apple.finder\" else { return completion(false) }",
      "    quitWhenSafe(app.bundleID) { completion(running.terminate()) }",
      "case .app(.playPause(let playback)):",
      "    // Fixed AppleScript text from DeckCore, argv, no shell (K3, K8)."
     ],
     "cagirir": [
      "Apps/DeckHost/OutputSender.swift#OutputSender.send",
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.post",
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.runMixr",
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.runProcess",
      "macOS: NSRunningApplication"
     ]
    },
    {
     "ad": "ActionRunner.runProcess",
     "tur": "fonksiyon",
     "ne": "Sabit bir programı kabuk kullanmadan çalıştırır, 30 saniyede bitmezse durdurur.",
     "sozde": [
      "aynı tuş için zaten çalışıyorsa yok say",
      "programı ve parametreleri ver",
      "çıktısını at",
      "bitince sonucu bildir",
      "30 saniye sonra hâlâ sürüyorsa durdur"
     ],
     "kod": [
      "guard running.begin(controlID) else { return }",
      "let process = Process()",
      "process.executableURL = URL(fileURLWithPath: path)",
      "process.arguments = arguments",
      "process.standardInput = FileHandle.nullDevice",
      "process.standardOutput = FileHandle.nullDevice",
      "process.standardError = FileHandle.nullDevice",
      "…",
      "process.terminationHandler = { p in",
      "    let ok = p.terminationReason == .exit && p.terminationStatus == 0",
      "    DispatchQueue.main.async { finish(ok) }",
      "}",
      "…",
      "DispatchQueue.main.asyncAfter(deadline: .now() + RunningActions.timeoutSeconds) { [weak self] in",
      "    guard process.isRunning else { return }",
      "    self?.log.notice(\"stopped \\(path, privacy: .public) after 30 s\")",
      "    process.terminate()",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/RunningActions.swift#RunningActions.begin",
      "macOS: Process"
     ]
    },
    {
     "ad": "ConfirmPrompt.ask",
     "tur": "fonksiyon",
     "ne": "Mac'te \"çalıştırılsın mı\" diye sorar. 30 saniye yanıt gelmezse iptal sayar.",
     "sozde": [
      "pencereyi hazırla",
      "Return tuşunu iptale bağla",
      "en önde göster",
      "30 saniye sonra iptal et"
     ],
     "kod": [
      "static func ask(title: String, completion: @escaping (Bool) -> Void) {",
      "    ask(title: \"Run “\\(title)”?\", message: nil, confirmTitle: \"Run\", completion: completion)",
      "}",
      "…",
      "// Return cancels; running takes a click.",
      "cancel.keyEquivalent = \"\\r\"",
      "run.keyEquivalent = \"\"",
      "…",
      "DispatchQueue.main.asyncAfter(deadline: .now() + RunningActions.timeoutSeconds) { [weak self] in",
      "    self?.finish(false)",
      "}"
     ],
     "cagirir": [
      "macOS: NSAlert"
     ]
    }
   ]
  },
  "Apps/DeckHost/AntigravityUsageMonitor.swift": {
   "kisa": "Antigravity limitleri",
   "ozet": "Antigravity hesabının kullanım limitlerini `agy usage --json` ile okur.",
   "parcalar": []
  },
  "Apps/DeckHost/AppIcons.swift": {
   "kisa": "Simgeleri çizer",
   "ozet": "Uygulama simgelerini ve tuş sembollerini iPad'e gidecek PNG'ye çevirir.",
   "parcalar": []
  },
  "Apps/DeckHost/AppUpdater.swift": {
   "kisa": "Uygulama güncellemesi",
   "ozet": "DeckHost'un kendini Sparkle ile güncellemesini sağlar.",
   "parcalar": []
  },
  "Apps/DeckHost/AutoPagesSections.swift": {
   "kisa": "Otomatik sayfa ayarları",
   "ozet": "Ayarlar penceresinde otomatik sayfa kurallarının gösterildiği bölümler.",
   "parcalar": []
  },
  "Apps/DeckHost/BoundedDownloader.swift": {
   "kisa": "Sınırlı indirme",
   "ozet": "Uygulamanın internetten veri indirdiği yer. Yalnızca izin verilen adreslere, boyut sınırıyla gider.",
   "parcalar": []
  },
  "Apps/DeckHost/CalendarMonitor.swift": {
   "kisa": "Takvimi okur",
   "ozet": "Takvim kutusu için önümüzdeki 48 saatin etkinliklerini okur.",
   "parcalar": []
  },
  "Apps/DeckHost/ClaudeChannelHelper.swift": {
   "kisa": "Claude kanal yardımcısı",
   "ozet": "Claude Code'un başlattığı küçük MCP sunucusu. DeckHost'tan gelen metni Claude oturumuna iletir.",
   "parcalar": []
  },
  "Apps/DeckHost/ClaudeChannelServer.swift": {
   "kisa": "Claude kanal soketi",
   "ozet": "Kanal yardımcılarının bağlandığı yerel soket. Karşıdaki programın gerçekten DeckHost yardımcısı olduğunu denetler.",
   "parcalar": []
  },
  "Apps/DeckHost/ClaudeLauncher.swift": {
   "kisa": "Yeni Claude oturumu",
   "ozet": "\"New Session\" tuşu için sabit bir betik yazar ve Terminal'de ya da iTerm'de açar.",
   "parcalar": []
  },
  "Apps/DeckHost/ClaudePermissionServer.swift": {
   "kisa": "Claude izin soketi",
   "ozet": "Claude Code izin kancasının bağlandığı yerel soket. İsteği alır, yanıt gelene kadar bağlantıyı açık tutar.",
   "parcalar": [
    {
     "ad": "ClaudePermissionServer.start",
     "tur": "fonksiyon",
     "ne": "Kancanın bağlanacağı yerel soketi açar. Klasör veya soket başkasına aitse özelliği kapalı bırakır.",
     "sozde": [
      "klasörü yalnızca bu kullanıcıya aç",
      "eski soketin durumuna bak",
      "bayat ise sil, şüpheliyse vazgeç",
      "soketi yalnızca bu kullanıcıya açık oluştur",
      "gelenleri dinle"
     ],
     "kod": [
      "switch ClaudePermission.socketSetup(path: path, state: state) {",
      "case .refuse(let reason):",
      "    return fail(reason)",
      "case .removeStaleThenCreate:",
      "    log.notice(\"removing a stale Claude permission socket\")",
      "    guard unlink(path) == 0 else { return fail(\"Could not delete the old socket.\") }",
      "case .create:",
      "    break",
      "…",
      "listenFD = s",
      "let source = DispatchSource.makeReadSource(fileDescriptor: s, queue: .main)",
      "source.setEventHandler { [weak self] in self?.acceptAll() }",
      "source.setCancelHandler { Darwin.close(s) }",
      "source.resume()",
      "listenSource = source"
     ],
     "cagirir": [
      "Apps/DeckHost/ClaudePermissionServer.swift#ClaudePermissionServer.handleBuffer",
      "macOS: Unix soketi"
     ]
    },
    {
     "ad": "ClaudePermissionServer.handleBuffer",
     "tur": "fonksiyon",
     "ne": "Kancadan gelen isteği okur ve HostServer'a verir. Bozuk istek \"karar yok\" yanıtı alır.",
     "sozde": [
      "istek tamam değilse bekle",
      "sohbet mesajıysa sohbete ver",
      "izin isteği olarak oku",
      "okunamıyorsa \"karar yok\" de",
      "okunduysa bağlantıyı açık tut ve HostServer'a ilet"
     ],
     "kod": [
      "private func handleBuffer(_ id: Int, _ c: Client) {",
      "    switch LocalHTTP.parse(c.buffer) {",
      "    case .incomplete:",
      "        return",
      "    case .reject:",
      "…",
      "c.buffer = Data()",
      "guard ClaudePermission.checkRequest(r) == nil,",
      "      let request = ClaudePermissionRequest.parse(r.body, home: NSHomeDirectory()) else {",
      "    // Malformed input never becomes a prompt (security.md 5.5).",
      "    return reply(id, .noDecision)",
      "}",
      "c.waiting = true",
      "onRequest(id, request)"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/ClaudePermission.swift#ClaudePermissionRequest.parse",
      "Apps/DeckHost/HostServer.swift#HostServer.claudeRequest",
      "Apps/DeckHost/ClaudePermissionServer.swift#ClaudePermissionServer.reply"
     ]
    },
    {
     "ad": "ClaudePermissionServer.reply",
     "tur": "fonksiyon",
     "ne": "Tek kelimelik yanıtı kancaya yazar ve bağlantıyı kapatır.",
     "sozde": [
      "bağlantı gitmişse çık",
      "allow, deny veya none yaz",
      "bağlantıyı kapat"
     ],
     "kod": [
      "func reply(_ client: Int, _ answer: ClaudeHookAnswer) {",
      "    guard let c = clients[client] else { return }",
      "    let data = ClaudePermission.response(answer)",
      "    data.withUnsafeBytes { raw in",
      "        var offset = 0"
     ],
     "cagirir": [
      "Claude Code: izin kancası"
     ]
    }
   ]
  },
  "Apps/DeckHost/ClaudePlanMonitor.swift": {
   "kisa": "Claude plan limitleri",
   "ozet": "Hesabın Claude limitlerini `claude -p /usage` çıktısından okur.",
   "parcalar": []
  },
  "Apps/DeckHost/ClaudeUsageMonitor.swift": {
   "kisa": "Claude kullanımını izler",
   "ozet": "Claude Code'un durum satırından gelen dosyaları okur, kullanım kutularını güncel tutar. Kanca betiklerini de kurar.",
   "parcalar": []
  },
  "Apps/DeckHost/CodexSetup.swift": {
   "kisa": "Codex kancalarını kurar",
   "ozet": "Kurulum penceresinin Codex ve Antigravity bölümü. Gösterilen farkı onaylayınca kanca ayarlarını yazar.",
   "parcalar": []
  },
  "Apps/DeckHost/CodexUsageMonitor.swift": {
   "kisa": "Codex limitleri",
   "ozet": "Kullanıcının `codex app-server` programını çalıştırıp kullanım limitlerini sorar.",
   "parcalar": []
  },
  "Apps/DeckHost/DeckHostApp.swift": {
   "kisa": "Menü ve uygulama durumu",
   "ozet": "Mac uygulamasının başladığı yer. Menü çubuğunu çizer, HostController ile ayar değişikliklerini ve eşleşmeyi yönetir.",
   "parcalar": [
    {
     "ad": "HostController.commitPages",
     "tur": "fonksiyon",
     "ne": "Sayfa düzenleyicideki değişikliği denetler, dosyaya yazar ve iPad'lere yollar.",
     "sozde": [
      "dosyayı diskten yeniden oku",
      "elle değiştirilmişse dur",
      "değişikliği kopyaya uygula",
      "yedek al ve kaydet",
      "geri alma listesine ekle",
      "çalışan config'i değiştir"
     ],
     "kod": [
      "let loaded: HostConfig",
      "do {",
      "    loaded = try HostStore.readConfigFile()",
      "} catch {",
      "    pageEditError = \"Could not read config.json: \\(HostStore.describe(error))\"",
      "    return",
      "}",
      "guard loaded == server.core.config else {",
      "    pageEditError = \"config.json was changed outside the editor. Reload first.\"",
      "    return",
      "}",
      "…",
      "next = try change(loaded)",
      "…",
      "try HostStore.backUpConfigOnce()",
      "try HostStore.saveConfig(next)",
      "…",
      "server.replaceConfig(next)",
      "configReplaced()"
     ],
     "cagirir": [
      "Apps/DeckHost/HostStore.swift#HostStore.readConfigFile",
      "Apps/DeckHost/HostStore.swift#HostStore.saveConfig",
      "Apps/DeckHost/HostServer.swift#HostServer.replaceConfig"
     ]
    },
    {
     "ad": "HostController.editPages",
     "tur": "fonksiyon",
     "ne": "Düzenleyicinin tek bir değişikliğini kaydettirir.",
     "sozde": [
      "değişikliği uygulat ve kaydettir",
      "hata varsa çık",
      "Codex veya Antigravity sayfası silindiyse bunu hatırla"
     ],
     "kod": [
      "func editPages(_ edit: PageEdit) {",
      "    commitPages { try $0.applying(edit, grid: HostStore.grid) }",
      "    guard pageEditError == nil else { return }",
      "    let defaults = UserDefaults.standard",
      "    switch edit {",
      "    case .removePage(let pageID) where pageID == CodexPage.pageID:",
      "        defaults.set(true, forKey: HostStore.codexPageDismissedKey)",
      "    case .removePage(let pageID) where pageID == AntigravityPage.pageID:"
     ],
     "cagirir": [
      "Apps/DeckHost/DeckHostApp.swift#HostController.commitPages",
      "Packages/DeckCore/Sources/DeckCore/PageEditing.swift#HostConfig.applying"
     ]
    },
    {
     "ad": "HostController.reloadConfig",
     "tur": "fonksiyon",
     "ne": "\"Reload\" seçilince config.json'u yeniden okur. Dosya bozuksa eski ayarla devam eder.",
     "sozde": [
      "dosyayı oku ve denetle",
      "bozuksa hatayı göster ve çık",
      "eksik yerleşimleri ekle",
      "çalışan config'i değiştir"
     ],
     "kod": [
      "func reloadConfig() {",
      "    let config: HostConfig",
      "    do {",
      "        config = try HostStore.readConfigFile()",
      "    } catch {",
      "        configError = HostStore.describe(error)",
      "        return",
      "    }",
      "    configError = nil",
      "…",
      "running = try HostStore.addMissingLayouts(to: config).config",
      "…",
      "server?.replaceConfig(running)",
      "configReplaced()"
     ],
     "cagirir": [
      "Apps/DeckHost/HostStore.swift#HostStore.readConfigFile",
      "Apps/DeckHost/HostServer.swift#HostServer.replaceConfig"
     ]
    },
    {
     "ad": "HostController.startPairing",
     "tur": "fonksiyon",
     "ne": "QR kodunu göstermek için yeni bir davet ister.",
     "sozde": [
      "eski isteği temizle",
      "sunucudan davet al"
     ],
     "kod": [
      "func startPairing() {",
      "    pending = nil",
      "    pairedName = nil",
      "    invite = server?.openPairing()",
      "    inviteAddress = server?.vpnAddress",
      "}"
     ],
     "cagirir": [
      "Apps/DeckHost/HostServer.swift#HostServer.openPairing"
     ]
    },
    {
     "ad": "HostController.answer",
     "tur": "fonksiyon",
     "ne": "Bekleyen iPad için \"Add\" veya \"Reject\" seçimini sunucuya iletir.",
     "sozde": [
      "bekleyen istek yoksa çık",
      "sunucuya sonucu ver",
      "gerçekten kaydedildiyse adını göster"
     ],
     "kod": [
      "func answer(accept: Bool) {",
      "    guard let p = pending else { return }",
      "    // Only claim success if the device was really stored (the 60 s confirm may have passed).",
      "    let stored = server?.resolvePairing(deviceID: p.deviceID, accepted: accept) ?? false",
      "    pending = nil",
      "    invite = nil",
      "    pairedName = stored ? p.deviceName : nil",
      "}"
     ],
     "cagirir": [
      "Apps/DeckHost/HostServer.swift#HostServer.resolvePairing"
     ]
    }
   ]
  },
  "Apps/DeckHost/DesktopMonitor.swift": {
   "kisa": "Açık uygulamaları izler",
   "ozet": "Mac'te açık uygulamaları ve bağlı ekranları izler, Apps sayfasını besler.",
   "parcalar": []
  },
  "Apps/DeckHost/FLStudioScript.swift": {
   "kisa": "FL Studio betiğini kurar",
   "ozet": "DeckCore'daki sabit FL Studio betiğini FL'in ayar klasörüne yazar.",
   "parcalar": []
  },
  "Apps/DeckHost/HostIdentity.swift": {
   "kisa": "Mac'in kimliği",
   "ozet": "Mac'in TLS anahtarını ve sertifikasını Keychain'de saklar. iPad Mac'i bu anahtarla tanır.",
   "parcalar": []
  },
  "Apps/DeckHost/HostLaunch.swift": {
   "kisa": "Tek kopya çalışır",
   "ozet": "Aynı anda yalnızca bir DeckHost çalışmasını sağlar.",
   "parcalar": []
  },
  "Apps/DeckHost/HostServer.swift": {
   "kisa": "Bağlantıları yönetir",
   "ozet": "iPad'lerin bağlandığı sunucu. Ağdan geleni HostConnection'a verir, onun kararını uygular ve izleyicilerden gelen veriyi dağıtır.",
   "parcalar": [
    {
     "ad": "HostServer.start",
     "tur": "fonksiyon",
     "ne": "Mac tarafındaki her şeyi başlatır ve birbirine bağlar. İzleyicilerden biri yeni veri getirince bütün iPad'lere haber verilir.",
     "sozde": [
      "saniyelik zamanlayıcıyı kur",
      "dinlemeyi gerekiyorsa aç",
      "Mixr değişince durumu yay",
      "müzik programlarından gelen MIDI'yi işle",
      "Claude izin soketini aç",
      "öteki izleyicileri başlat"
     ],
     "kod": [
      "func start() {",
      "    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }",
      "    // Common modes: keeps ticking while a menu is open.",
      "    RunLoop.main.add(timer, forMode: .common)",
      "    self.timer = timer",
      "    updateListening()",
      "…",
      "mixr.onChange = { [weak self] in",
      "    guard let self else { return }",
      "    self.core.mixr = self.mixr.state",
      "    self.updateMixrInstalled()",
      "    self.loadIcons()",
      "    self.broadcastStates()",
      "}",
      "updateMixrInstalled()",
      "mixr.start()",
      "…",
      "permissions.onRequest = { [weak self] client, request in self?.claudeRequest(client, request) }",
      "permissions.onClosed = { [weak self] client in self?.claudeClientClosed(client) }",
      "permissions.onFailureChange = { [weak self] in self?.onEvent(.claudePermissionsChanged) }",
      "// The chat view: prompts and end-of-turn answers (security.md 5.16 \"Chat view\").",
      "permissions.onChat = { [weak self] pid, body in self?.claudeChatEvent(pid, body) }",
      "permissions.start()"
     ],
     "cagirir": [
      "Apps/DeckHost/HostServer.swift#HostServer.startListener",
      "Apps/DeckHost/HostServer.swift#HostServer.broadcastStates",
      "Apps/DeckHost/HostServer.swift#HostServer.claudeRequest",
      "Apps/DeckHost/ClaudePermissionServer.swift#ClaudePermissionServer.start"
     ]
    },
    {
     "ad": "HostServer.startListener",
     "tur": "fonksiyon",
     "ne": "iPad'lerin bağlanacağı kapıyı açar ve yerel ağda duyurur.",
     "sozde": [
      "yalnızca TLS 1.3 kabul et",
      "Mac'in kimliğini tak",
      "VPN kapalıysa VPN ağlarını yasakla",
      "48590 numaralı kapıyı aç, doluysa rastgele birini",
      "Bonjour ile duyur"
     ],
     "kod": [
      "sec_protocol_options_set_min_tls_protocol_version(sec, .TLSv13)",
      "guard let localIdentity = sec_identity_create(identity.identity) else {",
      "    throw NWError.tls(errSecParam)",
      "}",
      "sec_protocol_options_set_local_identity(sec, localIdentity)",
      "…",
      "params.prohibitedInterfaceTypes = core.config.settings.allowVPN ? [.cellular] : [.other, .cellular]",
      "params.includePeerToPeer = false",
      "…",
      "let usesFixedPort = !fixedPortUnavailable",
      "let l = usesFixedPort ? try NWListener(using: params, on: NWEndpoint.Port(rawValue: DeckProtocol.port)!)",
      "                      : try NWListener(using: params)",
      "l.service = NWListener.Service(name: nil, type: DeckProtocol.bonjourServiceType, domain: nil,",
      "                               txtRecord: NWTXTRecord([\"hid\": core.hostID,",
      "                                                       \"pv\": String(DeckProtocol.version)]))",
      "l.newConnectionHandler = { [weak self] nw in self?.accept(nw) }"
     ],
     "cagirir": [
      "Apps/DeckHost/HostServer.swift#HostServer.accept",
      "macOS: Bonjour duyurusu"
     ],
     "not": "Kapı yalnızca eşleşmiş cihaz varken veya eşleşme açıkken dinler."
    },
    {
     "ad": "HostServer.accept",
     "tur": "fonksiyon",
     "ne": "Yeni gelen bağlantıyı kabul eder veya kapatır. Bu karar şifreleme başlamadan önce verilir.",
     "sozde": [
      "adres ev ağından mı, bak",
      "değilse kapat",
      "kimliği doğrulanmamış bağlantı çoksa kapat",
      "bağlantı için ConnectionDriver oluştur ve başlat"
     ],
     "kod": [
      "let verdict = NetworkInterfaces.peerAddress(nw.endpoint).map {",
      "    NetworkInterfaces.filter(allowVPN: core.config.settings.allowVPN).verdict(for: $0)",
      "} ?? .refused",
      "guard verdict != .refused else {",
      "    log.notice(\"refused \\(endpoint, privacy: .public): source address not allowed\")",
      "    nw.cancel()",
      "    return",
      "}",
      "…",
      "let driver = ConnectionDriver(nw: nw, core: core, runner: runner, log: log, overVPN: verdict == .vpn)",
      "…",
      "connections[key] = driver",
      "driver.start()"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/SourceAddress.swift#SourceAddressFilter.verdict",
      "Apps/DeckHost/HostServer.swift#ConnectionDriver.receive"
     ]
    },
    {
     "ad": "ConnectionDriver.receive",
     "tur": "fonksiyon",
     "ne": "Bir iPad'den gelen mesajı alır, HostConnection'a sorar ve kararı uygular.",
     "sozde": [
      "mesaj bekle",
      "metinse HostConnection'a ver",
      "dönen istekleri uygula",
      "bas-konuş durumunu güncelle",
      "metin değilse bağlantıyı kapat",
      "yeniden bekle"
     ],
     "kod": [
      "private func receive() {",
      "    nw.receiveMessage { [weak self] content, context, _, error in",
      "        guard let self, !self.closed else { return }",
      "        if error != nil { return self.cancel() }",
      "        let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)",
      "            as? NWProtocolWebSocket.Metadata",
      "        switch meta?.opcode {",
      "        case .text?:",
      "            self.perform(self.session?.receive(content ?? Data(), now: HostServer.now) ?? [])",
      "            self.onInput()",
      "        case .ping?, .pong?:",
      "            break",
      "        case .close?, nil:",
      "            return self.cancel()",
      "        default:",
      "            // Binary frames are not part of the protocol (protocol.md 2).",
      "            return self.cancel()",
      "        }",
      "        if !self.closed { self.receive() }",
      "    }",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.receive",
      "Apps/DeckHost/HostServer.swift#ConnectionDriver.perform"
     ]
    },
    {
     "ad": "ConnectionDriver.perform",
     "tur": "fonksiyon",
     "ne": "HostConnection'ın istediklerini sırayla yapar: mesaj yollar, eylem çalıştırır veya bağlantıyı kapatır.",
     "sozde": [
      "her istek için:",
      "    mesajsa yolla",
      "    eylemse çalıştır",
      "    fader değeriyse uygula",
      "    değişken sayfa eylemiyse ActionRunner'a ver",
      "    eşleşme veya izin olayıysa HostServer'a bildir"
     ],
     "kod": [
      "func perform(_ outputs: [HostOutput]) {",
      "    for output in outputs {",
      "        switch output {",
      "        case .send(let data):",
      "            logIfRefusal(data)",
      "            send(data)",
      "        case .close:",
      "            logClose(wasAuthenticated ? \"closed\" : \"closed before auth\")",
      "            closeAfterPendingSends(nw)",
      "            finish()",
      "        case .runAction(let controlID, let inputID):",
      "            run(controlID: controlID, inputID: inputID)",
      "        case .runInput(let controlID, let event, let inputID):",
      "            runInput(controlID: controlID, event: event, inputID: inputID)",
      "        case .runDynamic(let run, let inputID):",
      "            runner.runDynamic(run) { [weak self] ok in",
      "                guard let self, !ok else { return }",
      "                self.log.error(\"dynamic action failed\")",
      "                self.perform(self.session?.actionFailed(inputID: inputID) ?? [])",
      "            }",
      "…",
      "case .releaseAction(let controlID):",
      "    runner.release(controlID: controlID)",
      "case .pairingPending, .pairingAbandoned, .authenticated, .promptAnswered, .claudeTargetChanged:",
      "    if case .authenticated = output { wasAuthenticated = true }",
      "    onEvent(output)"
     ],
     "cagirir": [
      "Apps/DeckHost/HostServer.swift#ConnectionDriver.run",
      "Apps/DeckHost/HostServer.swift#ConnectionDriver.runInput",
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.runDynamic",
      "Apps/DeckHost/HostServer.swift#HostServer.claudeAnswered",
      "iPad: şifreli WebSocket"
     ]
    },
    {
     "ad": "ConnectionDriver.run",
     "tur": "fonksiyon",
     "ne": "Tuşun eylemini config'den bulup çalıştırır. Başarısızsa iPad'e bildirir.",
     "sozde": [
      "tuşu config'den bul",
      "eylemi çalıştır",
      "başarısızsa \"action_failed\" yolla"
     ],
     "kod": [
      "private func run(controlID: String, inputID: Int?) {",
      "    guard let control = core.config.control(id: controlID) else { return }",
      "…",
      "runner.run(control, current: current) { [weak self] ok in",
      "    guard let self, !ok else { return }",
      "    self.log.error(\"action failed for control \\(controlID, privacy: .public)\")",
      "    self.perform(self.session?.actionFailed(inputID: inputID) ?? [])",
      "}"
     ],
     "cagirir": [
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.run",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.actionFailed"
     ]
    },
    {
     "ad": "ConnectionDriver.runInput",
     "tur": "fonksiyon",
     "ne": "Fader veya döner düğme değerini eyleme uygular.",
     "sozde": [
      "tuşu config'den bul",
      "değeri ActionRunner'a ver",
      "başarısızsa iPad'e bildir"
     ],
     "kod": [
      "private func runInput(controlID: String, event: InputEvent, inputID: Int?) {",
      "    guard let control = core.config.control(id: controlID) else { return }",
      "    runner.runInput(control, event: event) { [weak self] ok in",
      "        guard let self, !ok else { return }",
      "        self.log.error(\"input failed for control \\(controlID, privacy: .public)\")",
      "        self.perform(self.session?.actionFailed(inputID: inputID) ?? [])",
      "    }",
      "}"
     ],
     "cagirir": [
      "Apps/DeckHost/ActionRunner.swift#ActionRunner.runInput",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.actionFailed"
     ]
    },
    {
     "ad": "HostServer.broadcastStates",
     "tur": "fonksiyon",
     "ne": "Değişen tuş durumlarını bağlı bütün iPad'lere yollatır.",
     "sozde": [
      "her bağlantı için değişenleri hesaplat",
      "çıkan mesajları yolla"
     ],
     "kod": [
      "private func broadcastStates() {",
      "    for driver in Array(connections.values) {",
      "        driver.perform(driver.session?.statesChanged() ?? [])",
      "    }",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.statesChanged",
      "Apps/DeckHost/HostServer.swift#ConnectionDriver.perform"
     ]
    },
    {
     "ad": "HostServer.openPairing",
     "tur": "fonksiyon",
     "ne": "Eşleşme penceresini açar ve QR'a yazılacak daveti hazırlar.",
     "sozde": [
      "yeni bir sır üret",
      "dinlemeyi aç",
      "kimlik, parmak izi, sır ve süreyi davete koy"
     ],
     "kod": [
      "func openPairing() -> PairingInvite {",
      "    let window = core.openPairing(now: Self.now)",
      "    updateListening()",
      "    let expires = Int(Date().timeIntervalSince1970 + PairingWindow.duration)",
      "    return PairingInvite(hostID: core.hostID, fingerprint: identity.fingerprint, secret: window.secret,",
      "                         expires: expires, hostName: Host.current().localizedName ?? \"Mac\")",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Pairing.swift#PairingWindow"
     ]
    },
    {
     "ad": "HostServer.resolvePairing",
     "tur": "fonksiyon",
     "ne": "Mac'teki \"Add\" veya \"Reject\" seçimini uygular.",
     "sozde": [
      "kabul edildiyse cihazı kaydet",
      "süre geçmişse reddedilmiş say",
      "bekleyen iPad'e sonucu bildir",
      "olmadıysa eşleşmeyi tamamen kapat"
     ],
     "kod": [
      "func resolvePairing(deviceID: String, accepted: Bool) -> Bool {",
      "    var ok = accepted",
      "    if accepted {",
      "        if core.confirmPairing(deviceID: deviceID, now: Self.now) != nil {",
      "            persistDevices()",
      "            log.info(\"paired device \\(deviceID, privacy: .public)\")",
      "        } else {",
      "            ok = false",
      "        }",
      "    } else {",
      "        core.rejectPairing(deviceID: deviceID)",
      "    }",
      "    for driver in Array(connections.values) {",
      "        driver.perform(driver.session?.pairingResolved(deviceID: deviceID, accepted: ok) ?? [])",
      "    }"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.confirmPairing",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.pairingResolved",
      "Apps/DeckHost/HostStore.swift#HostStore.save"
     ]
    },
    {
     "ad": "HostServer.claudeRequest",
     "tur": "fonksiyon",
     "ne": "Claude Code'un izin isteğini uygun iPad'lere gösterir. Uygun iPad yoksa soruyu terminale bırakır.",
     "sozde": [
      "izin verebilen bağlı iPad var mı, bak",
      "yoksa \"karar yok\" yanıtı ver",
      "isteği aç",
      "her bağlantıya kartı göstert"
     ],
     "kod": [
      "private func claudeRequest(_ client: Int, _ request: ClaudePermissionRequest) {",
      "    let now = Self.now",
      "    let eligible = connections.values.contains { $0.session?.canShowPrompts == true }",
      "    guard eligible, let prompt = core.openClaudePrompt(request, now: now) else {",
      "        logClaude(tool: request.tool, deviceID: nil, result: \"none\")",
      "        return permissions.reply(client, .noDecision)",
      "    }",
      "    claudeWaiting[prompt.promptID] = (client, request.tool)",
      "    for driver in Array(connections.values) {",
      "        driver.perform(driver.session?.showPrompt(prompt, now: now) ?? [])",
      "    }",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.openClaudePrompt",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.showPrompt",
      "Apps/DeckHost/ClaudePermissionServer.swift#ClaudePermissionServer.reply"
     ]
    },
    {
     "ad": "HostServer.claudeAnswered",
     "tur": "fonksiyon",
     "ne": "iPad'den gelen yanıtı bekleyen kancaya iletilmek üzere tamamlatır.",
     "sozde": [
      "yanıtı ve cihazı alıp isteği bitir"
     ],
     "kod": [
      "private func claudeAnswered(_ id: String, _ answer: ClaudeHookAnswer, deviceID: String) {",
      "    finishClaudePrompt(id, answer, result: answer.rawValue, deviceID: deviceID)",
      "}"
     ],
     "cagirir": [
      "Apps/DeckHost/HostServer.swift#HostServer.finishClaudePrompt"
     ]
    },
    {
     "ad": "HostServer.finishClaudePrompt",
     "tur": "fonksiyon",
     "ne": "Bir izin isteğini kapatır: kancaya yanıt verir, öteki iPad'lerdeki kartı kaldırır.",
     "sozde": [
      "bekleyen isteği bul, yoksa çık",
      "yanıt varsa kancaya yaz",
      "sonucu günlüğe yaz",
      "kartı gösteren herkese kapat de"
     ],
     "kod": [
      "private func finishClaudePrompt(_ id: String, _ answer: ClaudeHookAnswer?, result: String,",
      "                                deviceID: String? = nil) {",
      "    guard let waiting = claudeWaiting.removeValue(forKey: id) else { return }",
      "    if let answer { permissions.reply(waiting.client, answer) }",
      "    logClaude(tool: waiting.tool, deviceID: deviceID, result: result)",
      "    let reason: PromptClearReason",
      "    switch result {",
      "    case \"allow\", \"deny\": reason = .answered",
      "    case \"expired\": reason = .expired",
      "    default: reason = .cancelled",
      "    }",
      "    for driver in Array(connections.values) {",
      "        driver.perform(driver.session?.clearPrompt(id, reason: reason) ?? [])",
      "    }",
      "}"
     ],
     "cagirir": [
      "Apps/DeckHost/ClaudePermissionServer.swift#ClaudePermissionServer.reply"
     ],
     "not": "Günlüğe komut veya klasör yazılmaz, yalnızca araç adı ve sonuç yazılır."
    },
    {
     "ad": "HostServer.replaceConfig",
     "tur": "fonksiyon",
     "ne": "Yeni config'i çalışan sisteme uygular ve iPad'lere yollar.",
     "sozde": [
      "HostCore'daki config'i değiştir",
      "izleyicileri yeni kutulara göre aç veya kapat",
      "silinen tuşların notalarını bitir",
      "yeni yerleşimi yay"
     ],
     "kod": [
      "func replaceConfig(_ config: HostConfig) {",
      "    let previous = core.config",
      "    core.replaceConfig(config)",
      "    // Reload looks again: Mixr may have been installed or removed since.",
      "    core.mixrInstalled = Self.mixrIsInstalled(connected: mixr.state.connected)",
      "    nowPlaying.enabled = Self.hasNowPlayingTile(config)",
      "    configureWeather(config)",
      "    configurePush(config)",
      "…",
      "loadIcons()",
      "broadcastChange(previous: previous)",
      "updateTalk()",
      "if previous.settings.allowVPN != config.settings.allowVPN { remoteAccessSettingChanged() }"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.replaceConfig"
     ]
    }
   ]
  },
  "Apps/DeckHost/HostStore.swift": {
   "kisa": "Dosyaları okur yazar",
   "ozet": "config.json ve eşleşmiş cihaz listesini okur, yazar ve yedekler.",
   "parcalar": [
    {
     "ad": "HostStore.loadConfig",
     "tur": "fonksiyon",
     "ne": "Açılışta config.json'u okur. Dosya hiç yoksa varsayılanı yazar, bozuksa dosyaya dokunmadan varsayılanla açılır.",
     "sozde": [
      "dosyayı oku",
      "yoksa varsayılanı yaz ve onu kullan",
      "çöz ve denetle",
      "bozuksa varsayılanla aç ve nedenini bildir"
     ],
     "kod": [
      "static func loadConfig() -> (config: HostConfig, error: String?) {",
      "    let data: Data",
      "    do {",
      "        data = try Data(contentsOf: configURL)",
      "    } catch {",
      "        // The first-launch layout (DeckCore DefaultConfig.swift, docs/examples/default-config.json).",
      "        let config = HostConfig.defaultConfig",
      "        let missing = (error as? CocoaError)?.code == .fileReadNoSuchFile",
      "            && !FileManager.default.fileExists(atPath: configURL.path)",
      "        guard missing else { return (config, describe(error)) }",
      "        if let data = try? config.encoded() { try? write(data, to: configURL) }",
      "        return (config, nil)",
      "    }",
      "    do {",
      "        let config = try HostConfig.decode(data)",
      "        try config.validate(grid: grid)",
      "        return (config, nil)",
      "    } catch {",
      "        return (HostConfig.defaultConfig, describe(error))",
      "    }"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostConfig.swift#HostConfig.decode",
      "Packages/DeckCore/Sources/DeckCore/HostConfig.swift#HostConfig.validate",
      "macOS: dosya sistemi"
     ]
    },
    {
     "ad": "HostStore.readConfigFile",
     "tur": "fonksiyon",
     "ne": "Dosyayı okur ve denetler, yedek plan kullanmaz. Hata varsa olduğu gibi bildirir.",
     "sozde": [
      "oku ve çöz",
      "ızgaraya göre denetle",
      "config'i döndür"
     ],
     "kod": [
      "static func readConfigFile() throws -> HostConfig {",
      "    let config = try HostConfig.decode(Data(contentsOf: configURL))",
      "    try config.validate(grid: grid)",
      "    return config",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostConfig.swift#HostConfig.decode",
      "Packages/DeckCore/Sources/DeckCore/HostConfig.swift#HostConfig.validate"
     ]
    },
    {
     "ad": "HostStore.saveConfig",
     "tur": "fonksiyon",
     "ne": "Config'i düzenli biçimde config.json'a yazar.",
     "sozde": [
      "JSON'a çevir",
      "dosyaya yaz"
     ],
     "kod": [
      "static func saveConfig(_ config: HostConfig) throws {",
      "    try write(config.encoded(), to: configURL)",
      "}"
     ],
     "cagirir": [
      "macOS: dosya sistemi"
     ],
     "not": "Dosyadaki tanınmayan alanlar yazarken kaybolur."
    },
    {
     "ad": "HostStore.save",
     "tur": "fonksiyon",
     "ne": "Eşleşmiş cihaz listesini diske yazar.",
     "sozde": [
      "listeyi JSON'a çevir",
      "devices.json'a yaz"
     ],
     "kod": [
      "static func save(_ registry: DeviceRegistry) throws {",
      "    try write(registry.encoded(), to: devicesURL)"
     ],
     "cagirir": [
      "macOS: dosya sistemi"
     ]
    }
   ]
  },
  "Apps/DeckHost/LaunchAgents/com.efegunay.deckos.host.agent.plist": {
   "kisa": "Açılışta başlatma tarifi",
   "ozet": "macOS'a DeckHost'u oturum açılınca başlatmasını ve çökerse yeniden açmasını söyleyen dosya.",
   "parcalar": []
  },
  "Apps/DeckHost/Localizable.xcstrings": {
   "kisa": "Çeviri tablosu",
   "ozet": "Mac uygulamasının henüz boş olan çeviri tablosu.",
   "parcalar": []
  },
  "Apps/DeckHost/LoginItem.swift": {
   "kisa": "Oturumda başlatma",
   "ozet": "\"Oturum açılınca başlat\" seçeneğini macOS'a kaydeder.",
   "parcalar": []
  },
  "Apps/DeckHost/MeetingMonitor.swift": {
   "kisa": "Toplantıyı izler",
   "ozet": "Zoom, Teams, Meet veya Discord görüşmesini bulur, mikrofon ve kamera düğmelerine Erişilebilirlik ile basar.",
   "parcalar": []
  },
  "Apps/DeckHost/MixrClient.swift": {
   "kisa": "Mixr'a bağlanır",
   "ozet": "Mixr uygulamasının yerel soketine bağlanır, ses komutlarını yollar ve Mixr'ın durumunu tutar.",
   "parcalar": [
    {
     "ad": "MixrClient.send",
     "tur": "fonksiyon",
     "ne": "İsteği Mixr'a yollar. Ses değerini yanıt beklemeden hemen günceller.",
     "sozde": [
      "bağlı değilse başarısız say",
      "numara ver ve sokete yaz",
      "ses isteğiyse beklenen değeri hemen yaz",
      "değiştiyse haber ver"
     ],
     "kod": [
      "func send(_ request: MixrRequest, completion: @escaping (Bool) -> Void = { _ in }) {",
      "    guard fd >= 0, state.connected else { return completion(false) }",
      "    let id = takeID()",
      "    pending[id] = completion",
      "    write(request.line(id: id))",
      "    // Volume moves at once, so quick rotary turns add up before Mixr's answer arrives;",
      "    // Mixr's reply or event then sets the real value.",
      "    let before = state",
      "    switch request {",
      "    case .appSetVolume(let appID, let volume):",
      "        if let i = state.apps.firstIndex(where: { $0.appID == appID }) {",
      "            state.apps[i].volume = min(1, max(0, volume))",
      "…",
      "if state != before { onChange() }"
     ],
     "cagirir": [
      "Mixr: control.sock",
      "Apps/DeckHost/HostServer.swift#HostServer.broadcastStates"
     ],
     "not": "Hemen yazılan değer tahmindir. Mixr'ın yanıtı gelince gerçek değer onun yerine geçer."
    },
    {
     "ad": "MixrClient.handle",
     "tur": "fonksiyon",
     "ne": "Mixr'dan gelen satırı okur ve durumu günceller.",
     "sozde": [
      "satır bozuksa bağlantıyı kes",
      "ilk yanıtsa sürümü denetle ve listeleri iste",
      "bekleyen isteğin sonucunu bildir",
      "durumu güncelle, değiştiyse haber ver"
     ],
     "kod": [
      "private func handle(_ line: Data) {",
      "    guard let message = MixrMessage.decode(line) else { return disconnect(\"bad message\") }",
      "    if let re = message.re, re == helloID {",
      "        helloID = nil",
      "        guard case .hello(_, let api) = message, api == MixrAPI.version else {",
      "            return disconnect(\"Mixr API version not supported\")",
      "        }",
      "        state.connected = true",
      "…",
      "    if let re = message.re, let completion = pending.removeValue(forKey: re) {",
      "        if case .error(_, let code) = message {",
      "            log.notice(\"Mixr refused a request: \\(code, privacy: .public)\")",
      "            completion(false)",
      "        } else {",
      "            completion(true)",
      "        }",
      "    }",
      "    let before = state",
      "    state.apply(message)",
      "    if state != before { onChange() }",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Mixr.swift#MixrState.apply",
      "Apps/DeckHost/HostServer.swift#HostServer.broadcastStates"
     ]
    },
    {
     "ad": "MixrClient.setTalking",
     "tur": "fonksiyon",
     "ne": "Bas-konuş tuşu tutulurken mikrofonu açık tutar.",
     "sozde": [
      "durum değişmediyse çık",
      "bırakıldıysa mikrofonu kapat",
      "basıldıysa kısa süreliğine aç",
      "her saniye süreyi yenile"
     ],
     "kod": [
      "func setTalking(_ on: Bool) {",
      "    guard on != talking else { return }",
      "    talking = on",
      "    talkTimer?.invalidate()",
      "    talkTimer = nil",
      "    talkInterrupted = false",
      "    guard on else {",
      "        // An older Mixr without the input API never had the microphone opened.",
      "        if state.input != nil { send(.inputSetMuted(muted: true, holdSeconds: nil)) }",
      "        return",
      "    }",
      "…",
      "renewTalk()",
      "let timer = Timer(timeInterval: MixrAPI.talkRenewSeconds, repeats: true) { [weak self] _ in",
      "    self?.renewTalk()",
      "}",
      "RunLoop.main.add(timer, forMode: .common)",
      "talkTimer = timer"
     ],
     "cagirir": [
      "Apps/DeckHost/MixrClient.swift#MixrClient.send"
     ],
     "not": "Süre yenilenmezse mikrofonu Mixr kendisi kapatır. DeckHost çökse bile açık kalmaz."
    }
   ]
  },
  "Apps/DeckHost/NetworkInterfaces.swift": {
   "kisa": "Mac'in ağ adresleri",
   "ozet": "Mac'in ağ kartlarını okur ve adres süzgecinin hangi adresleri yerel sayacağını çıkarır.",
   "parcalar": []
  },
  "Apps/DeckHost/NowPlayingMonitor.swift": {
   "kisa": "Çalan şarkıyı okur",
   "ozet": "Music veya Spotify'da ne çaldığını sabit AppleScript'lerle okur.",
   "parcalar": []
  },
  "Apps/DeckHost/OBSClient.swift": {
   "kisa": "OBS'e bağlanır",
   "ozet": "OBS Studio'nun bu Mac'teki WebSocket'ine bağlanır, sahne ve kayıt komutlarını yollar.",
   "parcalar": []
  },
  "Apps/DeckHost/OTLPReceiver.swift": {
   "kisa": "Yerel veri alıcısı",
   "ozet": "127.0.0.1'de dinleyen küçük HTTP alıcısı. Claude token ölçümlerini, kanca olaylarını ve itilen değerleri alır.",
   "parcalar": []
  },
  "Apps/DeckHost/OutputSender.swift": {
   "kisa": "MIDI ve OSC yollar",
   "ozet": "DeckCore'un hazırladığı MIDI ve OSC mesajlarını müzik programlarına yollar, onların yanıtlarını da alır.",
   "parcalar": [
    {
     "ad": "OutputSender.send",
     "tur": "fonksiyon",
     "ne": "Hazır mesajları türüne göre MIDI, OSC veya Logic bağlantısından yollar.",
     "sozde": [
      "her mesaj için:",
      "    MIDI ise \"deckOS\" kaynağından yolla",
      "    OSC ise yerel adrese yolla",
      "    Logic mesajıysa onun bağlantısından yolla",
      "biri bile gitmediyse başarısız dön"
     ],
     "kod": [
      "func send(_ messages: [OutputMessage]) -> Bool {",
      "    var ok = true",
      "    for message in messages {",
      "        switch message {",
      "        case .midi(let bytes): ok = sendMIDI(bytes) && ok",
      "        case .osc(let host, let port, let packet): ok = sendOSC(host: host, port: port, packet: packet) && ok",
      "        case .mcu(let bytes): ok = sendLogic(bytes) && ok",
      "        }",
      "    }",
      "    return ok",
      "}"
     ],
     "cagirir": [
      "macOS: CoreMIDI",
      "FL Studio: MIDI mesajı",
      "Ableton Live: MIDI mesajı",
      "Logic Pro: Mackie Control"
     ]
    }
   ]
  },
  "Apps/DeckHost/PageEditorInspector.swift": {
   "kisa": "Tuş düzenleme paneli",
   "ozet": "Sayfa düzenleyicide seçili tuşun başlığı, eylemi ve boyutu burada değişir.",
   "parcalar": [
    {
     "ad": "save",
     "tur": "fonksiyon",
     "ne": "Seçili tuşun yeni başlığını ve eylemini HostController'a verir.",
     "sozde": [
      "formdaki alanları topla",
      "değişikliği HostController'a gönder"
     ],
     "kod": [
      "controller.editPages(.updateKey(controlID: control.controlID, title: title, action: action,"
     ],
     "cagirir": [
      "Apps/DeckHost/DeckHostApp.swift#HostController.editPages"
     ]
    }
   ]
  },
  "Apps/DeckHost/PageEditorView.swift": {
   "kisa": "Sayfa düzenleyici",
   "ozet": "Ayarlar'daki sayfa düzenleyicinin ekranı. Her değişikliği HostController'a gönderir.",
   "parcalar": []
  },
  "Apps/DeckHost/SettingsWindow.swift": {
   "kisa": "Ayarlar penceresi",
   "ozet": "Mac uygulamasının Ayarlar penceresi ve sekmeleri.",
   "parcalar": []
  },
  "Apps/DeckHost/SetupAssistant.swift": {
   "kisa": "İlk kurulum penceresi",
   "ozet": "İlk açılışta izinleri, eşleşmeyi ve Claude bağlantısını adım adım kuran pencere.",
   "parcalar": []
  },
  "Apps/DeckHost/SystemMonitor.swift": {
   "kisa": "Mac yükünü ölçer",
   "ozet": "İşlemci, grafik, bellek ve ağ kullanımını iki saniyede bir ölçer.",
   "parcalar": []
  },
  "Apps/DeckHost/TopAppsMonitor.swift": {
   "kisa": "En çok CPU kullananlar",
   "ozet": "Hangi uygulamanın ne kadar işlemci kullandığını beş saniyede bir ölçer.",
   "parcalar": []
  },
  "Apps/DeckHost/WeatherMonitor.swift": {
   "kisa": "Hava durumunu alır",
   "ozet": "Ayarlanan şehrin hava durumunu Open-Meteo'dan indirir.",
   "parcalar": []
  },
  "Apps/DeckHost/WindowMover.swift": {
   "kisa": "Pencere taşır",
   "ozet": "Bir uygulamanın pencerelerini Erişilebilirlik ile başka ekrana taşır.",
   "parcalar": []
  },
  "Apps/DeckRemote/AbletonClipsView.swift": {
   "kisa": "Ableton klipleri",
   "ozet": "Ableton sayfasının klip ızgarasını çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/AbletonDetailView.swift": {
   "kisa": "Ableton kanal detayı",
   "ozet": "Ableton'da seçili kanalın ses, pan ve gönderim ayarlarını çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/AbletonTransportBar.swift": {
   "kisa": "Ableton alt çubuğu",
   "ozet": "Ableton sayfasının çal, dur ve tempo çubuğunu çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/AudioMixerView.swift": {
   "kisa": "Ses sayfası",
   "ozet": "Mac'te ses çıkaran her uygulama için bir ses kartı çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/CalendarCardView.swift": {
   "kisa": "Takvim kutusu",
   "ozet": "Sıradaki etkinlikleri gösteren kutuyu çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/ClockTileView.swift": {
   "kisa": "Saat kutusu",
   "ozet": "Tarih, saat ve kısa özet gösteren kutuyu çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/ComposeSheet.swift": {
   "kisa": "Claude'a yazma ekranı",
   "ozet": "Claude'a metin yazılan sayfayı ve sohbet görünümünü çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/DeckControls.swift": {
   "kisa": "Tuş, fader, düğme",
   "ozet": "Dokunulan temel parçalar: tuş, kaydırıcı ve döner düğme. Uygulamanın renk ve ölçüleri de burada.",
   "parcalar": [
    {
     "ad": "KeyPress",
     "tur": "tür",
     "ne": "Bir tuşa dokunuşu \"basıldı\", \"bırakıldı\" veya \"iptal\" olarak ayırır. Kısa dokunmayı, basılı tutmayı ve kaydırmayı birbirinden burada ayırt eder.",
     "sozde": [
      "parmak değince tuşu basılı göster",
      "tek seferlik (`tap`) tuşta:",
      "    0,3 saniye kıpırdamazsa \"basıldı\" yolla",
      "    daha önce kalkarsa \"basıldı\" ve \"bırakıldı\"yı birlikte yolla",
      "    parmak kayarsa hiçbir şey yollama",
      "öteki tuşlarda değer değmez \"basıldı\" yolla",
      "tuş ekrandan giderse \"iptal\" yolla"
     ],
     "kod": [
      "private func immediateDown() {",
      "    guard enabled, !isDown else { return }",
      "    isDown = true",
      "    onDown(nil)",
      "}",
      "…",
      "private func apply(_ outputs: [StackTouch.Output]) {",
      "    for output in outputs {",
      "        switch output {",
      "        case .down(let t):",
      "            sent = true",
      "            onDown(t)",
      "        case .up:",
      "            if sent { onUp() }",
      "            sent = false",
      "        case .swipe:",
      "            break",
      "        }",
      "    }",
      "}"
     ],
     "cagirir": [
      "Apps/DeckRemote/DeckRemoteApp.swift#RemoteController.press"
     ],
     "not": "onDown, onUp ve onCancel DeckGrid.controlView içinde RemoteController.press'e bağlanır. KeyPress kendisi ağı bilmez."
    },
    {
     "ad": "FaderView",
     "tur": "tür",
     "ne": "Kaydırıcıyı çizer ve parmağın yerini 0 ile 1 arası bir değere çevirir.",
     "sozde": [
      "parmak değince değeri hesapla, \"begin\" bildir",
      "parmak kaydıkça \"change\" bildir",
      "parmak kalkınca \"end\" bildir",
      "ekrandan kaybolursa son değerle \"end\" bildir"
     ],
     "kod": [
      "private func drag(_ position: @escaping (CGPoint) -> Double) -> some Gesture {",
      "    DragGesture(minimumDistance: 0, coordinateSpace: .local)",
      "        .onChanged { g in",
      "            guard enabled || dragValue != nil else { return }",
      "            let v = position(g.location)",
      "            if dragValue == nil {",
      "                dragValue = v",
      "                onChange(.begin, v)",
      "            } else {",
      "                dragValue = v",
      "                onChange(.change, v)",
      "            }",
      "        }",
      "        .onEnded { g in",
      "            guard dragValue != nil else { return }",
      "            let v = position(g.location)",
      "            dragValue = nil",
      "            onChange(.end, v)",
      "        }",
      "}",
      "…",
      "private func level(_ y: CGFloat, height: CGFloat) -> Double {",
      "    guard height > 0 else { return 0 }",
      "    return min(1, max(0, Double(1 - y / height)))",
      "}"
     ],
     "cagirir": [
      "Apps/DeckRemote/DeckRemoteApp.swift#RemoteController.fader"
     ]
    }
   ]
  },
  "Apps/DeckRemote/DeckRemoteApp.swift": {
   "kisa": "Uzaktan kumanda ekranı",
   "ozet": "iPad ve iPhone uygulamasının başladığı yer. RemoteController bağlantıyı ve dokunuşları, DeckGrid ekrandaki sayfayı yönetir.",
   "parcalar": [
    {
     "ad": "RemoteController.press",
     "tur": "fonksiyon",
     "ne": "Bir tuş dokunuşunu Mac'e yollar. Bağlantı yoksa hiçbir şey sıraya konmaz, yalnızca \"gitmedi\" sesi çalar.",
     "sozde": [
      "\"basıldı\" ise:",
      "    ekranda izin kartı varsa çık",
      "    bağlantı yoksa \"gitmedi\" sesi çal ve çık",
      "    tuşu basılı tuşlara ekle, ses çal",
      "\"bırakıldı\" ise:",
      "    tuş zaten basılı değilse çık",
      "bağlantıya ilet"
     ],
     "kod": [
      "func press(_ controlID: String, _ event: KeyEvent, t: Double? = nil, velocity: Double? = nil, pad: Bool = false) {",
      "    if event == .down {",
      "        // The card blocks the deck: no new presses under it.",
      "        guard prompts.current == nil else { return }",
      "        // A stacked tile's late `down` (t set) is not a new tap: no \"not sent\" sound for it.",
      "        guard connected else { return t == nil ? missedPress() : () }",
      "        heldKeys.insert(controlID)",
      "        lastTouchAt = Self.uptime",
      "        lastControlAt = Self.uptime",
      "        if !pad { DeckSounds.click() }",
      "    } else {",
      "        // Released or cancelled already (prompt card, stack turned): nothing more to send.",
      "        guard heldKeys.remove(controlID) != nil else { return }",
      "    }",
      "    connection?.press(controlID: controlID, event: event, t: t, velocity: velocity)",
      "}"
     ],
     "cagirir": [
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.press",
      "iOS: sistem sesi"
     ]
    },
    {
     "ad": "RemoteController.fader",
     "tur": "fonksiyon",
     "ne": "Fader hareketini Mac'e yollar, ama saniyede en fazla 30 kez. Aradaki değerlerden yalnızca sonuncusu gider.",
     "sozde": [
      "izin kartı açıksa yeni hareketi yok say",
      "\"begin\" ve \"end\" ise hemen yolla",
      "\"change\" ise değeri beklet:",
      "    sıra geldiyse yolla",
      "    gelmediyse son değeri sakla, sırası gelince yolla"
     ],
     "kod": [
      "func fader(_ controlID: String, _ phase: FaderPhase, _ value: Double) {",
      "    lastTouchAt = Self.uptime",
      "    lastControlAt = Self.uptime",
      "    if phase == .end {",
      "        // A drag the card already ended was sent its `end`; the host ignores a second one.",
      "        guard draggedFaders.removeValue(forKey: controlID) != nil else { return }",
      "    } else {",
      "        guard prompts.current == nil else { return }",
      "        draggedFaders[controlID] = value",
      "    }",
      "    switch phase {",
      "    case .begin, .end:",
      "        // Always sent; `end` carries the final value (6.2).",
      "        pendingFader[controlID] = nil",
      "        lastSent[controlID] = ProcessInfo.processInfo.systemUptime",
      "        connection?.fader(controlID: controlID, phase: phase, value: value)",
      "    case .change:",
      "        pendingFader[controlID] = value",
      "        throttle(controlID)",
      "    }",
      "}",
      ""
     ],
     "cagirir": [
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.fader"
     ]
    },
    {
     "ad": "RemoteController.pair",
     "tur": "fonksiyon",
     "ne": "QR'dan okunan metinle yeni bir Mac'e eşleşmeyi başlatır.",
     "sozde": [
      "metni davete çevir, olmuyorsa hata göster",
      "süresi 30 saniyeden fazla geçmişse hata göster",
      "imza anahtarını al, yoksa oluştur",
      "eski bağlantıyı kapat",
      "davetle yeni bağlantı başlat"
     ],
     "kod": [
      "func pair(uri: String) {",
      "    error = nil",
      "    let invite: PairingInvite",
      "    do {",
      "        invite = try PairingInvite.parse(uri.trimmingCharacters(in: .whitespacesAndNewlines))",
      "    } catch {",
      "        self.error = \"This is not a deckOS pairing code.\"",
      "        return",
      "    }",
      "    // The Mac enforces expiry; this only gives a clearer message (30 s for clock skew).",
      "    guard Double(invite.expires) + 30 > Date().timeIntervalSince1970 else {",
      "        error = \"The code has expired. Make a new code on the Mac.\"",
      "        return",
      "    }",
      "    do {",
      "        guard let signer = try RemoteKeychain.deviceSigner(createIfMissing: true) else { return }",
      "        pause()",
      "        // `a` in the QR: the Mac's VPN address, if VPN access is on there (protocol.md 10).",
      "        let address = PairingInvite.address(in: uri.trimmingCharacters(in: .whitespacesAndNewlines))",
      "        start(RemoteConnection(target: .pair(invite), signer: signer, address: address))",
      "    } catch {",
      "        self.error = \"Could not create the device key.\"",
      "    }",
      "}",
      "",
      "/// \"Remote access\" sheet: the Mac's Tailscale IP or MagicDNS name, or empty to clear."
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Pairing.swift#PairingInvite.parse",
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.start",
      "iOS: Keychain"
     ],
     "not": "Buradaki süre kontrolü yalnızca daha anlaşılır bir hata içindir. Asıl süreyi Mac denetler."
    },
    {
     "ad": "RemoteController.answerPrompt",
     "tur": "fonksiyon",
     "ne": "Claude izin kartındaki Allow veya Deny seçimini yollar ve kartı kapatır.",
     "sozde": [
      "kart örtülüyse veya yoksa çık",
      "Allow ise düğmenin etkin olduğunu kontrol et",
      "yanıtı bağlantıya ver",
      "kartı kuyruktan çıkar"
     ],
     "kod": [
      "func answerPrompt(allow: Bool) {",
      "    let now = Self.uptime",
      "    guard !promptsCovered, let item = prompts.current else { return }",
      "    if allow { guard prompts.allowEnabled(now: now) else { return } }",
      "    connection?.answerPrompt(promptID: item.body.promptID, allow: allow)",
      "    prompts.remove(item.body.promptID, now: now)",
      "    updatePromptTimer()",
      "}"
     ],
     "cagirir": [
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.answerPrompt",
      "Packages/DeckCore/Sources/DeckCore/ClaudePermission.swift#PromptQueue.allowEnabled"
     ]
    },
    {
     "ad": "RemoteController.handle",
     "tur": "fonksiyon",
     "ne": "Bağlantıdan gelen her olayı ekrana yansıtır: durum yazısı, yeni görünüm, simge, izin kartı veya hata.",
     "sozde": [
      "durum yazısıysa göster",
      "yeni görünümse sakla, sayfa geçiş yönünü bul",
      "simgeyse önbelleğe koy",
      "izin isteğiyse kartı aç",
      "bağlantı koptuysa kartları kapat",
      "kalıcı hataysa bağlantıyı bırak ve hatayı göster"
     ],
     "kod": [
      "private func handle(_ event: RemoteConnection.Event) {",
      "    switch event {",
      "    case .status(let s):",
      "        status = s",
      "        if s == \"Connected\" {",
      "            let wasConnected = connected",
      "            connected = true",
      "            pairingCode = nil",
      "            pagePinAvailable = connection?.supportsPagePin ?? false",
      "            // A new connection starts unpinned on the Mac: say it again (7.3 \"Pinning\").",
      "            if !wasConnected, pagePinned { sendPin() }",
      "        }",
      "…",
      "view = v",
      "if stacks.update(v, now: Self.uptime) { cancelHiddenStackKeys() }",
      "scheduleStackTimer()",
      "fetchIcons()"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/ClaudePermission.swift#PromptQueue.show"
     ],
     "not": "Ekranı elle yenilemez. view değişince SwiftUI ilgili parçaları yeniden çizer."
    },
    {
     "ad": "DeckGrid.controlView",
     "tur": "fonksiyon",
     "ne": "Bir tuşun durumuna bakıp hangi görünümle çizileceğini seçer. Aynı \"tuş\" bir şarkı kartı, saat veya düz tuş olabilir.",
     "sozde": [
      "türü tuşsa:",
      "    şarkı, saat, takvim veya hava verisi varsa o kartı çiz",
      "    alt yazısı varsa bilgi kutusu çiz",
      "    yoksa düz tuş çiz",
      "faderse kaydırıcı çiz",
      "döner düğmeyse düğme çiz",
      "dokunuşları RemoteController'a bağla"
     ],
     "kod": [
      "private func controlView(_ control: ControlLayout, _ slot: GridSlot,",
      "                         _ view: RemoteViewState, inColumn: Bool = false,",
      "                         iconMax: CGFloat = PhoneMetrics.icon) -> some View {",
      "    let state = view.states[control.controlID]",
      "    let enabled = controller.connected && (state?.enabled ?? false)",
      "    let icon = state?.iconHash.flatMap { controller.icons[$0] }",
      "    switch control.kind {",
      "…",
      "KeyView(title: state?.title ?? \"\", badge: state?.badge, icon: icon,",
      "        enabled: enabled, tap: inColumn || control.tap == true,",
      "        onDown: { controller.press(control.controlID, .down, t: $0) },",
      "        onUp: { controller.press(control.controlID, .up) },",
      "        onCancel: { controller.press(control.controlID, .cancel) },",
      "        active: state?.active == true, maxIcon: iconMax)",
      "…",
      "case .fader:",
      "    FaderView(title: state?.title ?? \"\", badge: state?.badge, icon: icon,",
      "              value: state?.value, enabled: enabled,",
      "              onChange: { controller.fader(control.controlID, $0, $1) },",
      "              horizontal: inColumn)"
     ],
     "cagirir": [
      "Apps/DeckRemote/DeckControls.swift#KeyPress",
      "Apps/DeckRemote/DeckControls.swift#FaderView"
     ]
    }
   ]
  },
  "Apps/DeckRemote/DeckSounds.swift": {
   "kisa": "Tuş sesleri",
   "ozet": "Tuşa basınca çalan kısa sistem sesleri.",
   "parcalar": []
  },
  "Apps/DeckRemote/DemoDeck.swift": {
   "kisa": "Örnek sayfalar",
   "ozet": "Mac olmadan ekran görüntüsü almak için örnek veri. Yalnızca geliştirme derlemesinde çalışır.",
   "parcalar": []
  },
  "Apps/DeckRemote/FLDetailView.swift": {
   "kisa": "FL kanal detayı",
   "ozet": "FL Studio'da seçili kanalın ses, pan, genişlik ve gönderimlerini çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/FLMixerView.swift": {
   "kisa": "Ortak mikser ekranı",
   "ozet": "FL Studio, Ableton ve Logic sayfalarının kullandığı kanal şeritlerini çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/FLPadView.swift": {
   "kisa": "FL pad'leri",
   "ozet": "FL Studio kanallarını çalan on altı pad'i çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/FLTransportBar.swift": {
   "kisa": "FL alt çubuğu",
   "ozet": "FL Studio sayfasının çal, kayıt ve tempo çubuğunu çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/FinalCutView.swift": {
   "kisa": "Final Cut ekranı",
   "ozet": "Final Cut Pro için kesme tuşlarını ve kare kare gezinme şeridini çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/IconCache.swift": {
   "kisa": "Simge önbelleği",
   "ozet": "Mac'ten gelen simgeleri bellekte ve diskte saklar.",
   "parcalar": []
  },
  "Apps/DeckRemote/Localizable.xcstrings": {
   "kisa": "Çeviri tablosu",
   "ozet": "iPad uygulamasının henüz boş olan çeviri tablosu.",
   "parcalar": []
  },
  "Apps/DeckRemote/LogicMixerStrip.swift": {
   "kisa": "Logic kanal şeridi",
   "ozet": "Logic Pro'nun sıralamasıyla bir kanal şeridi çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/LogicTransportBar.swift": {
   "kisa": "Logic alt çubuğu",
   "ozet": "Logic Pro sayfasının çal, kayıt ve döngü çubuğunu çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/MeetingView.swift": {
   "kisa": "Toplantı ekranı",
   "ozet": "Görüşme için mikrofon ve kamera gibi beş büyük tuşu çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/MenuSheet.swift": {
   "kisa": "Uygulama ve ses menüsü",
   "ozet": "Mac'in hazırladığı uygulama ve ses menülerini alttan açılan sayfa olarak çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/NightClock.swift": {
   "kisa": "Gece saati",
   "ozet": "22.00-07.00 arasında iki dakika dokunulmazsa ekranı loş bir saate çevirir.",
   "parcalar": []
  },
  "Apps/DeckRemote/NowPlayingCard.swift": {
   "kisa": "Çalan şarkı kartı",
   "ozet": "Kapak, şarkı adı ve oynatma düğmeleri olan kartı çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/PageOverview.swift": {
   "kisa": "Bütün sayfalar",
   "ozet": "Bütün sayfaları bir arada gösteren görünüm. Açık ve koyu görünüm seçeneği de bu dosyada.",
   "parcalar": []
  },
  "Apps/DeckRemote/PromptCard.swift": {
   "kisa": "Claude izin kartı",
   "ozet": "Claude Code'un izin isteğini, Allow ve Deny düğmeleriyle gösterir.",
   "parcalar": [
    {
     "ad": "PromptOverlay",
     "tur": "tür",
     "ne": "Bekleyen izin isteği varsa kartı bütün sayfaların üstünde gösterir.",
     "sozde": [
      "sıradaki isteği al",
      "kartı çiz",
      "Allow düğmesini answerPrompt(true)'ya bağla",
      "Deny düğmesini answerPrompt(false)'a bağla"
     ],
     "kod": [
      "onAllow: { controller.answerPrompt(allow: true) },",
      "onDeny: { controller.answerPrompt(allow: false) })"
     ],
     "cagirir": [
      "Apps/DeckRemote/DeckRemoteApp.swift#RemoteController.answerPrompt"
     ]
    }
   ]
  },
  "Apps/DeckRemote/QRScannerView.swift": {
   "kisa": "QR okuyucu",
   "ozet": "Eşleşme kodunu kamerayla okur.",
   "parcalar": []
  },
  "Apps/DeckRemote/RemoteConnection.swift": {
   "kisa": "Mac'e bağlanır",
   "ozet": "Mac'i ağda bulur, şifreli bağlantıyı açar, koparsa yeniden dener. Mesajların anlamını RemoteSession'a bırakır.",
   "parcalar": [
    {
     "ad": "RemoteConnection.start",
     "tur": "fonksiyon",
     "ne": "Bağlantıyı başlatır: saniyelik zamanlayıcıyı kurar ve Mac'i aramaya koyulur.",
     "sozde": [
      "durdurulmadı diye işaretle",
      "saniyede bir çalışan zamanlayıcı kur",
      "Mac'i ara"
     ],
     "kod": [
      "func start() {",
      "    stopped = false",
      "    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }",
      "    browse()",
      "}"
     ],
     "cagirir": [
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.browse"
     ]
    },
    {
     "ad": "RemoteConnection.browse",
     "tur": "fonksiyon",
     "ne": "Mac'i bulur. Önce son bilinen adresi, sonra yerel ağı, bulamazsa kayıtlı VPN adresini dener.",
     "sozde": [
      "son bilinen adres varsa bir kez onu dene",
      "yerel ağda deckOS duyurularını dinle",
      "kimliği uyan Mac bulunursa bağlan",
      "kısa süre sonra hâlâ bağlı değilse VPN adresini dene"
     ],
     "kod": [
      "guard !stopped, nw == nil else { return }",
      "if case .paired = target, !triedLastEndpoint, let last = Self.lastEndpoints[target.hostID] {",
      "    triedLastEndpoint = true",
      "    return connect(to: last, timeout: Self.lastEndpointTimeout)",
      "}",
      "…",
      "b.browseResultsChangedHandler = { [weak self] results, _ in",
      "    guard let self, self.nw == nil else { return }",
      "    // TXT `hid` only picks the candidate; the pinned fingerprint decides (T3).",
      "    let match = results.first { result in",
      "        if case .bonjour(let txt) = result.metadata { return txt[\"hid\"] == self.target.hostID }",
      "        return false",
      "    }",
      "    if let match { self.connect(to: match.endpoint) }",
      "}",
      "browser = b",
      "b.start(queue: .main)",
      "…",
      "if let address, let port = NWEndpoint.Port(rawValue: DeckProtocol.port) {",
      "    DispatchQueue.main.asyncAfter(deadline: .now() + Self.bonjourHeadStart) { [weak self] in",
      "        guard let self, !self.stopped, self.nw == nil, self.attempt == current else { return }",
      "        self.connect(to: .hostPort(host: NWEndpoint.Host(address), port: port))",
      "    }",
      "}"
     ],
     "cagirir": [
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.connect",
      "iOS: Bonjour araması"
     ],
     "not": "Ağdaki kimlik yalnızca adayı seçer. Mac'in doğru Mac olduğuna sertifika parmak izi karar verir."
    },
    {
     "ad": "RemoteConnection.connect",
     "tur": "fonksiyon",
     "ne": "Verilen adrese şifreli bağlantı açar.",
     "sozde": [
      "aramayı durdur",
      "TLS 1.3 ve WebSocket ile bağlantı kur",
      "hazır olunca konuşmayı başlat",
      "koparsa yeniden denemeye geç"
     ],
     "kod": [
      "private func connect(to endpoint: NWEndpoint, timeout: Int = connectTimeout) {",
      "    browser?.cancel()",
      "    browser = nil",
      "    onEvent(.status(showPinHint ? Self.pinHint : \"Connecting…\"))",
      "    pinRejected = false",
      "    let c = NWConnection(to: endpoint, using: parameters(timeout: timeout))",
      "    nw = c",
      "    c.stateUpdateHandler = { [weak self, weak c] state in",
      "        guard let self, let c, c === self.nw else { return }",
      "        switch state {",
      "        case .ready: self.ready(c)",
      "        case .failed, .cancelled: self.dropped()",
      "        case .waiting: c.cancel()",
      "        default: break",
      "        }",
      "    }",
      "    c.start(queue: .main)",
      "}"
     ],
     "cagirir": [
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.leafMatches",
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.ready",
      "iOS: NWConnection"
     ]
    },
    {
     "ad": "RemoteConnection.leafMatches",
     "tur": "fonksiyon",
     "ne": "Karşıdaki sertifikanın, QR'dan öğrenilen Mac'e ait olup olmadığını söyler. Uymazsa bağlantı hiç kurulmaz.",
     "sozde": [
      "sertifikadaki açık anahtarı çıkar",
      "parmak izini hesapla",
      "saklanan parmak iziyle karşılaştır"
     ],
     "kod": [
      "static func leafMatches(trust: SecTrust, pinned: Data) -> Bool {",
      "    guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first,",
      "          let key = SecCertificateCopyKey(leaf),",
      "          let x963 = SecKeyCopyExternalRepresentation(key, nil) as Data?,",
      "          let fp = DeckCrypto.fingerprint(p256X963: x963).flatMap(Base64URL.decode) else { return false }",
      "    return DeckCrypto.constantTimeEquals(fp, pinned)",
      "}"
     ],
     "cagirir": [
      "iOS: SecTrust"
     ]
    },
    {
     "ad": "RemoteConnection.ready",
     "tur": "fonksiyon",
     "ne": "Şifreli bağlantı kurulunca konuşmayı başlatır.",
     "sozde": [
      "bu bağlantıya özel gizli değeri al",
      "eşleşme mi yoksa tanıdık Mac mi, karar ver",
      "RemoteSession oluştur",
      "selam mesajını yolla",
      "gelen mesajları dinle"
     ],
     "kod": [
      "guard let cb = channelBinding(c) else { return c.cancel() }",
      "let mode: RemoteSession.Mode",
      "switch target {",
      "case .pair(let invite): mode = .pair(invite, deviceName: UIDevice.current.name)",
      "case .paired(let record): mode = .connect(hostID: record.hostID)",
      "}",
      "…",
      "session = s",
      "retryDelay = 0.5",
      "onEvent(.status(\"Verifying…\"))",
      "perform(s.start())",
      "receive(c)"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.start",
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.perform",
      "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.receive"
     ]
    },
    {
     "ad": "RemoteConnection.press",
     "tur": "fonksiyon",
     "ne": "Tuş olayını RemoteSession'a mesaja çevirtir ve yollar. Hat bir süredir sessizse bağlantıyı da yoklar.",
     "sozde": [
      "mesajı hazırlat ve yolla",
      "\"basıldı\" ise hattı yokla"
     ],
     "kod": [
      "func press(controlID: String, event: KeyEvent, part: MediaPart? = nil, t: Double? = nil, velocity: Double? = nil) {",
      "    perform(session?.press(controlID: controlID, event: event, t: t ?? Self.now, part: part, velocity: velocity) ?? [])",
      "    // A press after silence checks the line at once (protocol.md 5.3 \"Probe on press\").",
      "    if event == .down { perform(session?.probe(now: Self.now) ?? []) }",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.press",
      "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.probe",
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.perform"
     ]
    },
    {
     "ad": "RemoteConnection.fader",
     "tur": "fonksiyon",
     "ne": "Fader olayını mesaja çevirtir ve yollar.",
     "sozde": [
      "mesajı hazırlat",
      "yolla"
     ],
     "kod": [
      "func fader(controlID: String, phase: FaderPhase, value: Double) {",
      "    perform(session?.fader(controlID: controlID, phase: phase, value: value, t: Self.now) ?? [])",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.fader",
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.perform"
     ]
    },
    {
     "ad": "RemoteConnection.answerPrompt",
     "tur": "fonksiyon",
     "ne": "İzin yanıtını mesaja çevirtir ve yollar.",
     "sozde": [
      "mesajı hazırlat",
      "yolla"
     ],
     "kod": [
      "func answerPrompt(promptID: String, allow: Bool) {",
      "    perform(session?.answerPrompt(promptID: promptID, allow: allow) ?? [])",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.answerPrompt",
      "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.perform"
     ]
    },
    {
     "ad": "RemoteConnection.perform",
     "tur": "fonksiyon",
     "ne": "RemoteSession'ın istediklerini sırayla yapar: mesaj yollar, ekrana olay bildirir veya bağlantıyı kapatır.",
     "sozde": [
      "her istek için:",
      "    mesajsa ağa yaz",
      "    eşleşme bittiyse Mac'in bilgisini kaydettir",
      "    yeni görünümse ekrana bildir",
      "    eylem başarısızsa durum yazısı göster",
      "    kapatma isteğiyse nedenine göre bitir"
     ],
     "kod": [
      "private func perform(_ outputs: [RemoteOutput]) {",
      "    for output in outputs {",
      "        switch output {",
      "        case .send(let data):",
      "            let meta = NWProtocolWebSocket.Metadata(opcode: .text)",
      "            let ctx = NWConnection.ContentContext(identifier: \"deckos\", metadata: [meta])",
      "            nw?.send(content: data, contentContext: ctx, isComplete: true, completion: .idempotent)",
      "        case .showPairingCode(let code):",
      "            onEvent(.pairingCode(code))",
      "…",
      "case .view(let v):",
      "    onEvent(.view(v))",
      "…",
      "case .hostError(let e):",
      "    if e.code == .actionFailed { onEvent(.status(Self.actionFailedStatus)) }",
      "case .close(let reason):",
      "    fail(reason)"
     ],
     "cagirir": [
      "Apps/DeckRemote/DeckRemoteApp.swift#RemoteController.handle",
      "Mac: şifreli WebSocket"
     ]
    }
   ]
  },
  "Apps/DeckRemote/RemoteKeychain.swift": {
   "kisa": "iPad'in anahtarı",
   "ozet": "iPad'in imza anahtarını ve eşleştiği Mac'in bilgilerini Keychain'de saklar.",
   "parcalar": []
  },
  "Apps/DeckRemote/SessionDetailSheet.swift": {
   "kisa": "Oturum detayı",
   "ozet": "Bir Claude oturumuna dokununca açılan ayrıntı sayfasını çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/SmartStackView.swift": {
   "kisa": "Kutu yığını",
   "ozet": "Üst üste duran kutuları çizer ve dokunuşu öndeki kutuya iletir.",
   "parcalar": []
  },
  "Apps/DeckRemote/TileView.swift": {
   "kisa": "Bilgi kutusu",
   "ozet": "Kullanım, oturum listesi ve grafik gibi genel bilgi kutularını çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/TopAppsView.swift": {
   "kisa": "CPU listesi",
   "ozet": "En çok işlemci kullanan uygulamaların çubuklu listesini çizer.",
   "parcalar": []
  },
  "Apps/DeckRemote/WeatherCardView.swift": {
   "kisa": "Hava kutusu",
   "ozet": "Hava durumunu gösteren kutuyu çizer.",
   "parcalar": []
  },
  "CLAUDE.md": {
   "kisa": "Çalışma rehberi",
   "ozet": "Claude Code'un proje rehberi: klasör düzeni, komutlar, riskli dosyalar ve git kuralları.",
   "parcalar": []
  },
  "GEMINI.md": {
   "kisa": "Gemini kuralları",
   "ozet": "Aynı projede çalışan Gemini için güvenlik ve platform kurallarının özeti.",
   "parcalar": []
  },
  "PRIVACY.md": {
   "kisa": "Gizlilik metni",
   "ozet": "Uygulamanın hangi veriyi nerede tuttuğunu anlatan gizlilik metni.",
   "parcalar": []
  },
  "Packages/DeckCore/Package.swift": {
   "kisa": "DeckCore'un tarifi",
   "ozet": "DeckCore kütüphanesinin ve testlerinin tarifi. Uygulamalar DeckCore'a bağımlıdır, DeckCore uygulamaları bilmez.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/AbletonClips.swift": {
   "kisa": "Ableton klip kuralları",
   "ozet": "Hangi kliplerin gösterileceği ve klip tuşunun hangi mesajı yolladığı.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/AbletonDetail.swift": {
   "kisa": "Ableton detay kuralları",
   "ozet": "Seçili Ableton kanalının ayrıntı değerleri ve onlara gidip gelen mesajlar.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/AbletonLive.swift": {
   "kisa": "Ableton mikseri",
   "ozet": "Ableton sayfasının kuralları, Live'a kurulan sabit betik ve Live'dan gelen mesajların okunması.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/Actions.swift": {
   "kisa": "Tuş eylemleri",
   "ozet": "Bir tuşun yapabileceği bütün eylemlerin listesi. Eylemler yalnızca Mac'te durur, iPad'e hiç gitmez.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/AntigravityActivity.swift": {
   "kisa": "Antigravity etkinliği",
   "ozet": "Codex ile ortak etkinlik takibinin Antigravity için kullanılan adı.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/AntigravityHooks.swift": {
   "kisa": "Antigravity kancaları",
   "ozet": "Antigravity olaylarını oturum durumuna çevirir ve kanca ayarını hazırlar.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/AntigravityPage.swift": {
   "kisa": "Antigravity sayfası",
   "ozet": "Hazır Antigravity sayfasının kutuları ve yerleşimi.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/AntigravityTiles.swift": {
   "kisa": "Antigravity kutuları",
   "ozet": "Antigravity kutularında ne yazacağını belirler.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/AntigravityUsage.swift": {
   "kisa": "Antigravity limit okuma",
   "ozet": "`agy usage --json` çıktısını denetleyip limitlere çevirir.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/AppPages.swift": {
   "kisa": "App sekmesi",
   "ozet": "Öndeki Mac uygulamasının sayfasını App sekmesine bağlar.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/AutoPages.swift": {
   "kisa": "Otomatik sayfalar",
   "ozet": "Claude beklerken veya müzik çalarken hangi sayfanın açılacağını seçen kurallar.",
   "parcalar": [
    {
     "ad": "autoPageTarget",
     "tur": "özellik",
     "ne": "Şu anda geçerli olan ilk kuralın istediği sayfayı verir. Hiçbiri geçerli değilse boştur.",
     "sozde": [
      "kuralları config sırasıyla gez",
      "Claude bekliyor mu, müzik çalıyor mu, uygulama önde mi, bak",
      "tutan ilk kuralın sayfasını ver"
     ],
     "kod": [
      "public var autoPageTarget: String? {",
      "    let pages = Set(layout().pages.map(\\.pageID))",
      "    for rule in config.autoPages where pages.contains(rule.page) {",
      "        let holds: Bool",
      "        switch rule.when {",
      "        case .claudeWaiting:",
      "            holds = (dashboard.sessions ?? []).contains { $0.status == .waiting } || !claudePrompts.open.isEmpty",
      "        case .mediaPlaying:",
      "            holds = dashboard.nowPlaying.shown?.playing == true",
      "        case .appFront:",
      "            holds = frontmostBundleID != nil && frontmostBundleID == rule.app",
      "        }"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/AutoPagesEditing.swift": {
   "kisa": "Kural düzenleme",
   "ozet": "Mac panelinden otomatik sayfa kuralı ekler, siler ve sıralar.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/CalendarTile.swift": {
   "kisa": "Takvim kutusu kuralları",
   "ozet": "Hangi etkinliklerin nasıl yazılacağını belirler. VPN'de başlıkları gizler.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/ClaudeChat.swift": {
   "kisa": "Claude sohbet geçmişi",
   "ozet": "Kancalardan gelen mesajları iPad'de gösterilecek kısa sohbet listesine çevirir.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/ClaudeCompose.swift": {
   "kisa": "Claude'a metin mesajı",
   "ozet": "iPad'den yazılan metni ve yanıtını taşıyan mesajların tarifi.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/ClaudeNewSession.swift": {
   "kisa": "Yeni oturum kuralları",
   "ozet": "Yeni Claude oturumunun klasör kuralı ve sabit başlatma betiği.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/ClaudePermission.swift": {
   "kisa": "Claude izin kuralları",
   "ozet": "İzin isteğini okur, iPad'den onaylanıp onaylanamayacağına karar verir ve açık istekleri tutar.",
   "parcalar": [
    {
     "ad": "ClaudePermissionRequest.parse",
     "tur": "fonksiyon",
     "ne": "Kancanın verisinden iPad'de gösterilecek kadarını alır ve iPad'den onaylanıp onaylanamayacağını belirler.",
     "sozde": [
      "tanınmayan araç veya modda boş dön",
      "komutu, adresi veya dosya yolunu al",
      "300 karaktere ve altı satıra kısalt",
      "dosya değişikliğiyse yalnızca reddedilebilir",
      "şüpheli adres, uzun metin veya özel karakter varsa yalnızca reddedilebilir",
      "değilse onaylanabilir"
     ],
     "kod": [
      "guard let tool = raw.tool_name?.value, ClaudePermission.tools.contains(tool) else { return nil }",
      "guard let mode = raw.permission_mode?.value, ClaudePermission.modes.contains(mode) else { return nil }",
      "…",
      "let (cut, truncated) = ClaudePermission.limit(rawSummary)",
      "var reason: PromptReason?",
      "if ClaudePermission.fileTools.contains(tool) {",
      "    reason = .file",
      "} else if tool == \"WebFetch\", !ClaudePermission.isVerifiableURL(rawSummary) {",
      "    reason = .url",
      "} else if truncated {",
      "    reason = .long",
      "} else if !ClaudePermission.isPlainASCII(rawSummary) {",
      "    reason = .characters",
      "}"
     ],
     "cagirir": [],
     "not": "Boş dönmek reddetmek değildir. Soruyu Claude Code terminalde kendisi sorar."
    },
    {
     "ad": "ClaudePromptRegistry.open",
     "tur": "fonksiyon",
     "ne": "Yeni isteği 60 saniyelik ömürle açık istekler listesine ekler.",
     "sozde": [
      "dört istek açıksa boş dön",
      "tahmin edilemez bir numara ver",
      "bitiş zamanını yaz ve listeye ekle"
     ],
     "kod": [
      "guard active(now: now).count < ClaudePermission.maxOpenPrompts else { return nil }",
      "let p = ClaudeOpenPrompt(promptID: promptID, request: request, expiresAt: now + ClaudePermission.lifetime)",
      "open.append(p)",
      "return p"
     ],
     "cagirir": []
    },
    {
     "ad": "ClaudePromptRegistry.answer",
     "tur": "fonksiyon",
     "ne": "İlk geçerli yanıtı kabul eder ve isteği kapatır.",
     "sozde": [
      "istek yoksa veya süresi dolduysa yok say",
      "onaylanamaz isteğe Allow geldiyse yok say",
      "listeden çıkar",
      "allow veya deny dön"
     ],
     "kod": [
      "public mutating func answer(_ id: String, allow: Bool, now: Double) -> ClaudeHookAnswer? {",
      "    guard let i = open.firstIndex(where: { $0.promptID == id }), open[i].expiresAt > now else { return nil }",
      "    if allow, !open[i].request.canAllow { return nil }",
      "    open.remove(at: i)",
      "    return allow ? .allow : .deny",
      "}"
     ],
     "cagirir": []
    },
    {
     "ad": "PromptQueue.show",
     "tur": "fonksiyon",
     "ne": "iPad'de gelen isteği kart sırasına koyar.",
     "sozde": [
      "istek kurallara uymuyorsa yok say",
      "aynı istek varsa yenile",
      "dörtten azsa sona ekle",
      "kart değiştiyse Allow'u yarım saniye beklet"
     ],
     "kod": [
      "    guard Self.isAcceptable(body) else { return false }",
      "    let before = current",
      "    let item = Item(body: body, expiresAt: now + Double(body.expiresIn), allowShown: Self.allowShown(body))",
      "    if let i = items.firstIndex(where: { $0.body.promptID == body.promptID }) {",
      "        items[i] = item",
      "    } else {",
      "        guard items.count < ClaudePermission.maxOpenPrompts else { return false }",
      "        items.append(item)",
      "    }",
      "    currentChanged(from: before, now: now)",
      "    return true",
      "}"
     ],
     "cagirir": []
    },
    {
     "ad": "PromptQueue.allowEnabled",
     "tur": "fonksiyon",
     "ne": "Allow düğmesine şimdi basılabilir mi, söyler.",
     "sozde": [
      "onaylanamaz istekse hayır",
      "kart yarım saniyeden yeniyse hayır",
      "süresi dolduysa hayır"
     ],
     "kod": [
      "public func allowEnabled(now: Double) -> Bool {",
      "    guard let c = current, c.allowShown else { return false }",
      "    return now >= allowEnabledAt && now < c.expiresAt",
      "}"
     ],
     "cagirir": [],
     "not": "Yarım saniyelik bekleme, başka bir tuşa giden parmağın karta denk gelmesini önler."
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/ClaudePlanUsage.swift": {
   "kisa": "Claude plan okuma",
   "ozet": "`/usage` raporunu okur ve başka cihazlardaki kullanımı tahmin eder.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/ClaudeReply.swift": {
   "kisa": "Claude'a yanıt kuralları",
   "ozet": "Claude'a gidebilecek metnin kuralını ve hangi oturuma gideceğini belirler.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/ClaudeSessions.swift": {
   "kisa": "Claude oturumları",
   "ozet": "Kanca olaylarından her oturumun çalışıyor mu, bekliyor mu, boşta mı olduğunu çıkarır.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/ClaudeSettings.swift": {
   "kisa": "Claude ayarını birleştirir",
   "ozet": "deckOS kancalarını kullanıcının mevcut Claude ayar dosyasına, ondakileri bozmadan ekler.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/ClaudeTokens.swift": {
   "kisa": "Token ölçümleri",
   "ozet": "Yerel HTTP isteklerini okur ve Claude'un dakikalık token hızını hesaplar.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/ClockTile.swift": {
   "kisa": "Saat kutusu kuralları",
   "ozet": "Saat kutusunun altındaki özet satırına ne yazılacağını seçer.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/Codex.swift": {
   "kisa": "Codex limitleri",
   "ozet": "Codex'e sorulan sabit satırlar ve gelen limit yanıtının denetlenmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/CodexActivity.swift": {
   "kisa": "Codex etkinliği",
   "ozet": "Codex oturumlarını, token hızını ve günlük toplamları tutar. Antigravity de aynı kodu kullanır.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/CodexHooks.swift": {
   "kisa": "Codex kancaları",
   "ozet": "Codex kanca olaylarını okuyan ortak kod ve sabit kanca betiği.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/CodexPage.swift": {
   "kisa": "Codex sayfası",
   "ozet": "Hazır Codex sayfasının kutuları ve yerleşimi.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/CodexTiles.swift": {
   "kisa": "Codex kutuları",
   "ozet": "Codex kutularında ne yazacağını belirler.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/CompactGrid.swift": {
   "kisa": "Dar ekran yerleşimi",
   "ozet": "Beş sütunlu sayfayı dar pencerede dört sütuna sığdırır.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/Dashboard.swift": {
   "kisa": "Bilgi kutuları",
   "ozet": "Her bilgi kutusunun başlığını, değerini ve alt yazısını toplanan veriden üretir.",
   "parcalar": [
    {
     "ad": "DashboardState.state",
     "tur": "fonksiyon",
     "ne": "Bir bilgi kutusunun başlığını, değerini ve alt yazısını üretir. Veri henüz yoksa \"Waiting for data\" yazar.",
     "sozde": [
      "kutunun kaynağına bak",
      "o kaynağın son verisini al",
      "veri yoksa bekleme yazısı ver",
      "varsa kısa metin ve değer hazırla"
     ],
     "kod": [
      "public func state(for source: DashboardSource, title: String?, overVPN: Bool,",
      "                  pairedDevices: Int, promptsShown: Int = 0,",
      "                  readsNowPlaying: Bool = false, rowInfo: Bool = false,",
      "                  appIcon: (String) -> String? = { _ in nil }) -> ControlState {",
      "    let title = title ?? source.defaultTitle",
      "    switch source {",
      "    case .claudeFiveHour, .claudeSevenDay:",
      "        // The newer of the status line bridge and the `/usage` report (security.md 5.17).",
      "        guard let limits = claudeLimits() else {",
      "            return ControlState(title: title, subtitle: \"Waiting for data\")",
      "        }",
      "        guard let w = source == .claudeFiveHour ? limits.fiveHour : limits.sevenDay else {"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/DeckCrypto.swift": {
   "kisa": "Şifreleme işleri",
   "ozet": "İmza, kanıt, parmak izi ve altı haneli kod gibi güvenlik hesapları.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/DefaultConfig.swift": {
   "kisa": "Varsayılan sayfalar",
   "ozet": "Yeni kurulumda gelen Home, Claude, Mixer, Music, Deck ve Apps sayfaları.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/Dynamic.swift": {
   "kisa": "Değişken sayfa yuvaları",
   "ozet": "Mac'in kendisinin doldurduğu sayfaların yuvaları. Açık uygulamalar yuvalarda yer değiştirmeden durur.",
   "parcalar": [
    {
     "ad": "StickySlots",
     "tur": "tür",
     "ne": "Uygulamaları yuvalarına sabitler. Yeni uygulama açılınca ötekilerin yeri değişmez.",
     "sozde": [
      "gidenleri çıkar",
      "kalanları yerinde tut",
      "sıkıştırma açıksa boşlukları kapat",
      "yenileri boş yere veya sona koy"
     ],
     "kod": [
      "public mutating func update(_ ids: [ID]) {",
      "    let present = Set(ids)",
      "    slots = slots.map { $0.flatMap { present.contains($0) ? $0 : nil } }",
      "    if compacting { slots = slots.filter { $0 != nil } }",
      "    var placed = Set(slots.compactMap { $0 })",
      "    var waiting: [ID] = []",
      "    for id in ids where placed.insert(id).inserted { waiting.append(id) }",
      "    var next = waiting.makeIterator()",
      "    for i in slots.indices where slots[i] == nil {",
      "        guard let id = next.next() else { break }",
      "        slots[i] = id",
      "    }",
      "    while let id = next.next() { slots.append(id) }",
      "    while let last = slots.last, last == nil { slots.removeLast() }",
      "}",
      "",
      "/// Number of groups of `perGroup` slots (\"More ›\"), at least 1."
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/DynamicPages.swift": {
   "kisa": "Değişken sayfa tuşları",
   "ozet": "Apps ve Audio gibi sayfalarda her yuvanın o anda ne gösterdiğini ve ne yaptığını belirler.",
   "parcalar": [
    {
     "ad": "dynamicControl",
     "tur": "fonksiyon",
     "ne": "Bir yuvanın o anda ne gösterdiğini ve basılınca ne yapacağını söyler. Yuva boşsa gizlenir.",
     "sozde": [
      "yuvanın türüne bak",
      "uygulama yuvasıysa oradaki uygulamayı bul",
      "menü tuşuysa seçili uygulamaya bağla",
      "ses veya mikser yuvasıysa durumunu al",
      "başlık, simge ve davranışı döndür"
     ],
     "kod": [
      "public func dynamicControl(_ slot: DynamicSlot, view: DynamicView) -> DynamicControl {",
      "    let hidden = DynamicControl.hidden",
      "…",
      "case .app(let i):",
      "    let per = DynamicLayout.appSlots(grid)",
      "    guard let pid = appSlots.item(group: view.appsGroup, index: i, perGroup: per),",
      "          let app = desktop.apps.first(where: { $0.pid == pid }) else { return hidden }",
      "    return key(app.name, icon: app.bundleID, enabled: true, .openAppMenu(app))"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Dynamic.swift#StickySlots"
     ],
     "not": "iPad yuvadaki uygulamanın süreç numarasını bilmez, yalnızca yuvanın kimliğini yollar."
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/FLStudioDetail.swift": {
   "kisa": "FL detay kuralları",
   "ozet": "Seçili FL kanalının pan, genişlik ve gönderim değerleri.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/FLStudioFeedback.swift": {
   "kisa": "FL'den gelenler",
   "ozet": "FL Studio'nun yolladığı MIDI mesajlarını okuyup mikser durumuna çevirir.",
   "parcalar": [
    {
     "ad": "receiveFLStudio",
     "tur": "fonksiyon",
     "ne": "FL Studio'dan gelen seviye, ad ve renkleri mikser durumuna işler.",
     "sozde": [
      "ham MIDI'yi olaylara çevir",
      "az önce iPad'den oynatılan kanalın eski değerini yok say",
      "seviye, ad, renk ve taşıma durumunu yaz",
      "ekranda bir şey değiştiyse evet dön"
     ],
     "kod": [
      "public func receiveFLStudio(_ words: [UInt32], now: Double) -> Bool {",
      "    var new = flStudio",
      "    func settled(_ track: Int) -> Bool { new.moved[track].map { now - $0 >= FLStudioState.settle } ?? true }",
      "    for event in flStudioFeedback.receive(words) {",
      "        new.lastHeard = now",
      "        switch event {"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/FLStudioMixer.swift": {
   "kisa": "FL mikseri",
   "ozet": "FL Studio sayfasının durumu ve FL'e kurulan sabit betik.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/FLStudioPads.swift": {
   "kisa": "FL pad kuralları",
   "ozet": "Pad'lerin hangi FL kanalını çalacağı ve notaların ne zaman biteceği.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/FinalCut.swift": {
   "kisa": "Final Cut kısayolları",
   "ozet": "Final Cut Pro'nun sabit kısayolları ve gezinme şeridinin adımları.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/HostCertificate.swift": {
   "kisa": "Sertifika üretir",
   "ozet": "Mac'in kendi imzaladığı TLS sertifikasını oluşturur.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/HostConfig.swift": {
   "kisa": "config.json modeli",
   "ozet": "config.json'un Swift'teki karşılığı. Dosyayı çözer, hatalarını bulur ve iPad'e gidecek yerleşimi çıkarır.",
   "parcalar": [
    {
     "ad": "HostConfig.decode",
     "tur": "fonksiyon",
     "ne": "JSON verisini HostConfig'e çevirir ve dosya sürümünü denetler.",
     "sozde": [
      "JSON'u çöz",
      "sürüm desteklenmiyorsa hata ver"
     ],
     "kod": [
      "public static func decode(_ data: Data) throws -> HostConfig {",
      "    let config = try JSONDecoder().decode(HostConfig.self, from: data)",
      "    guard (1...currentSchemaVersion).contains(config.schemaVersion) else {",
      "        throw ConfigError.unsupportedSchemaVersion(config.schemaVersion)",
      "    }",
      "    return config",
      "}"
     ],
     "cagirir": []
    },
    {
     "ad": "HostConfig.validate",
     "tur": "fonksiyon",
     "ne": "Config'in tutarlı olduğunu denetler. İlk hatada durur ve nedenini söyler.",
     "sozde": [
      "sayfa var mı, bak",
      "sayfa ve tuş kimlikleri tekrar ediyor mu, bak",
      "eylem tuşun türüne uyuyor mu, bak",
      "hedef sayfa var mı, bak",
      "yığın ve yerleşimleri denetle"
     ],
     "kod": [
      "public func validate(grid: Grid) throws {",
      "    guard !pages.isEmpty else { throw ConfigError.emptyPages }",
      "    var pageIDs = Set<String>()",
      "    var dynamicKinds = Set<DynamicPageKind>()",
      "    for page in pages {",
      "        guard !page.pageID.hasPrefix(DynamicLayout.reservedPrefix) else {",
      "            throw ConfigError.reservedID(page.pageID)",
      "        }",
      "        guard pageIDs.insert(page.pageID).inserted else { throw ConfigError.duplicatePageID(page.pageID) }",
      "…",
      "guard action.supportedControlKinds.contains(control.kind) else {",
      "    throw ConfigError.actionNotSupported(controlID: control.controlID, kind: control.kind)",
      "}",
      "…",
      "if case .page(.go(let target)) = action, !pageIDs.contains(target) {",
      "    throw ConfigError.unknownPage(controlID: control.controlID, pageID: target)",
      "}"
     ],
     "cagirir": []
    },
    {
     "ad": "HostConfig.layout",
     "tur": "fonksiyon",
     "ne": "iPad'e gidecek sayfa düzenini çıkarır. Yalnızca tuşların yeri gider, eylemler gitmez.",
     "sozde": [
      "gizlenecek sayfaları çıkar",
      "her sayfanın tuş yerlerini al",
      "değişken sayfalara menülerini ekle",
      "açık sayfayı seç"
     ],
     "kod": [
      "let pages = self.pages.filter { $0.dynamic.map { !omitting.contains($0) } ?? true }",
      "var pageLayouts = pages.map { page in",
      "    PageLayout(pageID: page.pageID, title: page.title,",
      "               controls: page.dynamic.map { DynamicLayout.controls($0, grid: grid) }",
      "                   ?? page.controlLayouts,",
      "               app: page.dynamic?.isAppPage == true ? true : nil)",
      "}",
      "for kind in DynamicPageKind.allCases where kind.hasMenu && pages.contains(where: { $0.dynamic == kind }) {",
      "    pageLayouts.append(DynamicLayout.menuPage(kind, grid: grid))",
      "}",
      "let current = currentPageID.flatMap { id in pageLayouts.contains { $0.pageID == id } ? id : nil }",
      "    ?? pageLayouts.homePageID ?? \"\"",
      "return Layout(grid: grid, pages: pageLayouts, currentPageID: current)"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/HostSession.swift": {
   "kisa": "Mac tarafının karar yeri",
   "ozet": "HostCore ortak durumu, HostConnection tek bir iPad'le konuşmayı tutar. Gelen mesajı denetler ve ne yapılacağını söyler, kendisi hiçbir şey çalıştırmaz.",
   "parcalar": [
    {
     "ad": "HostConnection.receive",
     "tur": "fonksiyon",
     "ne": "Gelen her mesajın ilk durağı. Boyutunu, türünü ve sıklığını denetler, geçerse ilgili işleme verir.",
     "sozde": [
      "boyut sınırını aşıyorsa kapat",
      "türü şu anda serbest mi, bak",
      "izin, yazma ve sayfa isteklerinde sıklığı sınırla",
      "mesajı çöz",
      "türüne göre ilgili fonksiyonu çağır"
     ],
     "kod": [
      "public func receive(_ frame: Data, now: Double) -> [HostOutput] {",
      "    guard phase != .closed else { return [] }",
      "    lastReceived = now",
      "    let limit = isAuthenticated ? Limits.frameBytesAfterAuth : Limits.frameBytesBeforeAuth",
      "    guard frame.count <= limit else { return close() }",
      "    guard let header = try? EnvelopeHeader.decode(frame) else {",
      "        return isAuthenticated ? [send(.error(ErrorBody(code: .badMessage)))] : close()",
      "    }",
      "    switch header.messageType.hostHandlingFromRemote(authenticated: isAuthenticated) {",
      "    case .close: return close()",
      "    case .reject(let code): return [send(.error(ErrorBody(code: code)), re: header.id)]",
      "    case .accept: break",
      "    }",
      "…",
      "switch envelope.message {",
      "case .ping: return [send(.pong, re: envelope.id)]",
      "case .pong: return []",
      "case .hello(let body): return hello(body, id: envelope.id)",
      "case .pairRequest(let body): return pairRequest(body, now: now)",
      "case .authResponse(let body): return authResponse(body, id: envelope.id, now: now)",
      "case .input(let body): return input(body, id: envelope.id, size: frame.count, now: now)"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Protocol.swift#hostHandlingFromRemote",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.input",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.pairRequest",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.authResponse",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.promptAnswer",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.pageRequest"
     ]
    },
    {
     "ad": "HostConnection.input",
     "tur": "fonksiyon",
     "ne": "Bir dokunuşun Mac'te bir şey çalıştırıp çalıştırmayacağına karar verir. Kendisi çalıştırmaz, \"şunu çalıştır\" diye döndürür.",
     "sozde": [
      "girişi yerleşimle karşılaştır",
      "\"basıldı\" ise:",
      "    saniyede 60'ı geçtiyse reddet",
      "    değişken sayfa tuşuysa oraya ver",
      "    çalıştırılamıyorsa \"action_failed\" dön",
      "    sayfa tuşuysa yalnızca sayfayı değiştir",
      "    değilse eylemi çalıştırt",
      "fader veya döner düğmeyse değeri uygulat"
     ],
     "kod": [
      "private func input(_ body: InputBody, id: Int?, size: Int, now: Double) -> [HostOutput] {",
      "    lastTouch = now",
      "    guard size <= Limits.inputMessageBytes else {",
      "        return [send(.error(ErrorBody(code: .badMessage)), re: id)]",
      "    }",
      "    do {",
      "        try body.validate(currentLayoutRevision: core.layoutRevision,",
      "                          controlKinds: core.layout().controlKinds)",
      "…",
      "guard !pressed.contains(body.controlID) else { return [] }",
      "guard let control = core.config.control(id: body.controlID),",
      "      core.isRunnable(control, overVPN: overVPN) else {",
      "    return [send(.error(ErrorBody(code: .actionFailed)), re: id)]",
      "}",
      "…",
      "if case .page(let target)? = control.action { return showPage(target) }",
      "…",
      "pressed.insert(body.controlID)",
      "return [.runAction(controlID: body.controlID, inputID: id)]",
      "…",
      "case .fader(.change, _):",
      "    guard dragging.contains(body.controlID) else { return [] }",
      "    return continuousInput(body, id: id, now: now)"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Input.swift#InputBody.validate",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.isRunnable",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.showPage",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.continuousInput",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.dynamicKeyDown"
     ]
    },
    {
     "ad": "HostConnection.continuousInput",
     "tur": "fonksiyon",
     "ne": "Fader ve döner düğme değerlerini saniyede 30 ile sınırlar.",
     "sozde": [
      "son bir saniyedeki değerleri say",
      "30'u geçtiyse sessizce at",
      "tuş sayı alan bir eylem değilse hata dön",
      "değeri uygulat"
     ],
     "kod": [
      "private func continuousInput(_ body: InputBody, id: Int?, now: Double) -> [HostOutput] {",
      "    let recent = (continuous[body.controlID] ?? []).filter { now - $0 < 1 }",
      "    guard recent.count < Limits.continuousEventsPerSecondPerControl else {",
      "        continuous[body.controlID] = recent",
      "        return []",
      "    }",
      "    // Refused inputs count too, so a disabled control is not an unlimited error source.",
      "    continuous[body.controlID] = recent + [now]",
      "    if let slot = core.dynamicSlot(body.controlID) {",
      "        return dynamicValue(slot, body, id: id, finishing: false)",
      "    }",
      "    guard let control = core.config.control(id: body.controlID),",
      "          core.isRunnable(control, overVPN: overVPN),",
      "          control.action?.acceptsValue == true else {",
      "        return [send(.error(ErrorBody(code: .actionFailed)), re: id)]",
      "    }",
      "    return [.runInput(controlID: body.controlID, event: body.event, inputID: id)]",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.isRunnable"
     ]
    },
    {
     "ad": "HostConnection.dynamicKeyDown",
     "tur": "fonksiyon",
     "ne": "Mac'in doldurduğu sayfalardaki bir tuşa basılınca ne olacağını seçer.",
     "sozde": [
      "yuvanın şu anki anlamını sor",
      "çalıştırılamıyorsa hata dön",
      "menü açıyorsa menü sayfasına geç",
      "müzik programı tuşuysa mesajını yollat"
     ],
     "kod": [
      "private func dynamicKeyDown(_ slot: DynamicSlot, velocity: Double? = nil, id: Int?) -> [HostOutput] {",
      "    let control = core.dynamicControl(slot, view: view)",
      "    guard control.isRunnable else { return [send(.error(ErrorBody(code: .actionFailed)), re: id)] }",
      "    switch control.behavior {",
      "    case .none:",
      "        return []",
      "    case .openAppMenu(let app):",
      "        // The menu acts on this app until it is opened again, whatever the slots do later.",
      "        view.appMenuTarget = app",
      "        view.appMenuDisplays = core.desktop.displays.map(\\.id)",
      "        return statesChanged() + showPage(.go(pageID: DynamicLayout.appMenuPageID))",
      "…",
      "case .flStudioSwitch(let flag, let track):",
      "    return [.runDynamic(.output(core.toggleFLStudio(flag, track, now: lastTouch)), inputID: id)]"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/DynamicPages.swift#dynamicControl",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.showPage",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.statesChanged"
     ]
    },
    {
     "ad": "HostConnection.pageRequest",
     "tur": "fonksiyon",
     "ne": "iPad'in sayfa değiştirme isteğini değerlendirir.",
     "sozde": [
      "sabitleme isteğiyse kaydet ve çık",
      "basılı tuş varsa yok say",
      "menü sayfasındaysa yok say",
      "komşu sekmeyi veya istenen sayfayı bul",
      "sayfayı göster"
     ],
     "kod": [
      "guard pressed.isEmpty, dragging.isEmpty else { return [] }",
      "let visible = core.layout().pages.filter { $0.hidden != true }.map(\\.pageID)",
      "// A swipe walks the tabs; the overview may also ask for an app's page without one now.",
      "let tabs = core.tabPageIDs(current: shownPageID)",
      "// On a menu page neither a swipe nor a dot leaves it; the menu has \"‹ Back\" (7.5).",
      "guard let i = tabs.firstIndex(of: shownPageID) else { return [] }",
      "let destination: String?",
      "if let direction = body.direction {",
      "    let j = direction == .next ? i + 1 : i - 1",
      "    destination = tabs.indices.contains(j) ? tabs[j] : nil",
      "} else {",
      "    destination = body.pageID.flatMap { visible.contains($0) ? $0 : nil }",
      "}",
      "guard let destination else { return [] }",
      "return showPage(.go(pageID: destination))"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.showPage"
     ]
    },
    {
     "ad": "HostConnection.showPage",
     "tur": "fonksiyon",
     "ne": "Bu iPad'i başka bir sayfaya geçirir. Öteki iPad'ler etkilenmez.",
     "sozde": [
      "hedef sayfayı bul",
      "zaten oradaysa çık",
      "geçmişe ekle",
      "page.show mesajını yolla"
     ],
     "kod": [
      "switch target {",
      "case .go(let id):",
      "    destination = id",
      "…",
      "guard let destination, destination != current, reachable.contains(destination) else { return [] }",
      "if target != .back {",
      "    pageHistory.append(current)",
      "    if pageHistory.count > Self.pageHistoryLimit { pageHistory.removeFirst() }",
      "}",
      "currentPageID = destination",
      "revision += 1",
      "// The mixer's state as it is now; it is not sent while another page is shown.",
      "return [send(.pageShow(PageShowBody(pageID: destination, revision: revision)))] + flStudioChanged() + abletonChanged()"
     ],
     "cagirir": []
    },
    {
     "ad": "HostConnection.pairRequest",
     "tur": "fonksiyon",
     "ne": "Eşleşme isteğinin sonucunu iPad'e bildirir.",
     "sozde": [
      "isteği değerlendir",
      "geçerliyse Mac'teki onayı bekle",
      "pencere kapalıysa \"pairing_closed\" yolla ve kapat",
      "kanıt yanlışsa \"pairing_rejected\" yolla ve kapat"
     ],
     "kod": [
      "private func pairRequest(_ body: PairRequestBody, now: Double) -> [HostOutput] {",
      "    guard phase == .awaitingAuth else { return close() }",
      "    switch core.evaluatePairing(body, channelBinding: channelBinding, address: address, now: now) {",
      "    case .awaitingConfirmation(let p):",
      "        phase = .pairing(deviceID: p.deviceID)",
      "        preAuthDeadline = now + Limits.pairingConnectionSeconds",
      "        return [.pairingPending(p)]",
      "    case .closed:",
      "        return [send(.error(ErrorBody(code: .pairingClosed)))] + close()",
      "    case .busy:",
      "        return [send(.error(ErrorBody(code: .busy)))] + close()",
      "    case .rejected:",
      "        return [send(.error(ErrorBody(code: .pairingRejected)))] + close()",
      "    }",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.evaluatePairing"
     ]
    },
    {
     "ad": "HostConnection.pairingResolved",
     "tur": "fonksiyon",
     "ne": "Mac'teki onaydan sonra iPad'e sonucu söyler ve kimlik doğrulamaya geçer.",
     "sozde": [
      "reddedildiyse bildir ve kapat",
      "kabul edildiyse pair.accept yolla",
      "hemen yeni bir kimlik sorusu sor"
     ],
     "kod": [
      "public func pairingResolved(deviceID: String, accepted: Bool) -> [HostOutput] {",
      "    guard phase == .pairing(deviceID: deviceID) else { return [] }",
      "    guard accepted else {",
      "        return [send(.error(ErrorBody(code: .pairingRejected)))] + close()",
      "    }",
      "    // Paired: auth starts at once on the same connection (step 8).",
      "    phase = .awaitingAuth",
      "    return [send(.pairAccept(PairAcceptBody(deviceID: deviceID))), challenge()]",
      "}"
     ],
     "cagirir": []
    },
    {
     "ad": "HostConnection.authResponse",
     "tur": "fonksiyon",
     "ne": "iPad'in imzasını denetler. Doğruysa sayfaları ve durumları yollar.",
     "sozde": [
      "adres engelliyse reddet",
      "cihazı kayıtlı listede bul",
      "imzayı denetle",
      "yanlışsa denemeyi say ve kapat",
      "doğruysa tam görünümü ve açık izin isteklerini yolla"
     ],
     "kod": [
      "let fail = [send(.error(ErrorBody(code: .authFailed)), re: id)] + close()",
      "guard !core.authThrottle.isBlocked(address, now: now) else { return fail }",
      "let transcript = Transcript.auth(hostID: core.hostID, nonce: nonce, channelBinding: channelBinding)",
      "guard let device = core.registry.device(id: body.deviceID),",
      "      let publicKey = Base64URL.decode(device.publicKey),",
      "      let signature = Base64URL.decode(body.signature),",
      "      DeckCrypto.verify(signature: signature, of: transcript, publicKey: publicKey) else {",
      "    core.authThrottle.recordFailure(address, now: now)",
      "    return fail",
      "}",
      "…",
      "phase = .authenticated(deviceID: device.deviceID)",
      "lastPing = now",
      "// Open prompts go again with their remaining time, same promptID (protocol.md 7.7).",
      "return [send(.authOK, re: id), .authenticated(deviceID: device.deviceID),",
      "        sendSnapshot()] + syncPrompts(now: now) + chatChanged()"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Pairing.swift#AuthThrottle",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.controlStates"
     ],
     "not": "Bilinmeyen cihaz ve yanlış imza aynı hatayı alır. Böylece dışarıdan biri hangisi olduğunu anlayamaz."
    },
    {
     "ad": "HostConnection.actionFailed",
     "tur": "fonksiyon",
     "ne": "Eylem Mac'te çalışmadıysa iPad'e yalnızca hata kodunu yollar.",
     "sozde": [
      "kimlik doğrulandıysa \"action_failed\" yolla"
     ],
     "kod": [
      "public func actionFailed(inputID: Int?) -> [HostOutput] {",
      "    guard isAuthenticated else { return [] }",
      "    return [send(.error(ErrorBody(code: .actionFailed)), re: inputID)]",
      "}"
     ],
     "cagirir": []
    },
    {
     "ad": "HostConnection.statesChanged",
     "tur": "fonksiyon",
     "ne": "Bütün tuşların güncel durumunu hesaplatır, iPad'in bildiğinden farklı olanları yollar.",
     "sozde": [
      "durumları hesapla",
      "son yollananla karşılaştır",
      "fark yoksa hiçbir şey yollama",
      "farkları tek yamada yolla"
     ],
     "kod": [
      "public func statesChanged() -> [HostOutput] {",
      "    guard isAuthenticated else { return [] }",
      "    let now = core.controlStates(overVPN: overVPN, view: shownView, promptsShown: shownPrompts.count)",
      "    // Same label means the same target for the user, so this follows even without a patch.",
      "    sentReplyTarget = core.claudeChannels.target?.id",
      "    // The chat follows the target and the device marks (protocol.md 7.9).",
      "    return patch(now) + chatChanged()",
      "}",
      "…",
      "private func patch(_ now: [String: ControlState]) -> [HostOutput] {",
      "    var changes: [String: ControlStatePatch] = [:]",
      "    for (id, state) in now {",
      "        let old = sentStates[id] ?? ControlState()",
      "        let patch = ControlStatePatch(diff: old, state)",
      "        if patch != ControlStatePatch() { changes[id] = patch }",
      "    }",
      "    guard !changes.isEmpty else { return [] }",
      "    revision += 1",
      "    for (id, state) in now { sentStates[id] = state }",
      "    return [send(.statePatch(StatePatchBody(epoch: core.epoch, revision: revision, changes: changes)))]",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.controlStates",
      "Packages/DeckCore/Sources/DeckCore/State.swift#ControlStatePatch"
     ]
    },
    {
     "ad": "HostConnection.showPrompt",
     "tur": "fonksiyon",
     "ne": "Claude izin isteğini bu iPad'e yollar, iPad buna izinliyse.",
     "sozde": [
      "izinli mi ve süre bitmemiş mi, bak",
      "gösterildi diye kaydet",
      "prompt.show yolla"
     ],
     "kod": [
      "public func showPrompt(_ prompt: ClaudeOpenPrompt, now: Double) -> [HostOutput] {",
      "    guard canShowPrompts, let body = prompt.showBody(now: now) else { return [] }",
      "    shownPrompts.insert(prompt.promptID)",
      "    // The clock summary counts prompts shown to this device (protocol.md 7.6).",
      "    return [send(.promptShow(body))] + statesChanged()",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.statesChanged"
     ]
    },
    {
     "ad": "HostConnection.promptAnswer",
     "tur": "fonksiyon",
     "ne": "iPad'in izin yanıtını kabul eder veya sessizce yok sayar.",
     "sozde": [
      "bu iPad izin verebiliyor mu, bak",
      "istek ona gösterilmiş miydi, bak",
      "kayıtta hâlâ açıksa yanıtı işle",
      "HostServer'a bildir"
     ],
     "kod": [
      "private func promptAnswer(_ body: PromptAnswerBody, now: Double) -> [HostOutput] {",
      "    lastTouch = now",
      "    guard let device = deviceID, canShowPrompts,",
      "          ClaudePromptRegistry.isValidPromptID(body.promptID),",
      "          shownPrompts.contains(body.promptID),",
      "          let answer = core.claudePrompts.answer(body.promptID, allow: body.allow, now: now) else { return [] }",
      "    shownPrompts.remove(body.promptID)",
      "    return [.promptAnswered(promptID: body.promptID, answer: answer, deviceID: device)] + statesChanged()",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/ClaudePermission.swift#ClaudePromptRegistry.answer"
     ]
    },
    {
     "ad": "HostConnection.autoPage",
     "tur": "fonksiyon",
     "ne": "Kurallara göre iPad'i kendiliğinden bir sayfaya geçirir veya geri getirir. Parmak ekrandayken dokunmaz.",
     "sozde": [
      "sayfa sabitlendiyse çık",
      "yakında dokunulduysa bekle",
      "yeni kural geçerliyse nerede olduğunu hatırla ve sayfaya geç",
      "kural bittiyse eski sayfaya dön",
      "uzun süre dokunulmadıysa ilk sayfaya dön"
     ],
     "kod": [
      "private func autoPage(now: Double) -> [HostOutput] {",
      "    // The iPad asked to stay where it is (7.3 \"Pinning\"): no rule, no idle return.",
      "    guard !pinned else { return [] }",
      "    // Not under a finger: no input for `touchGrace` seconds and nothing held (K7).",
      "    let quiet = now - lastTouch >= AutoPages.touchGrace && pressed.isEmpty && dragging.isEmpty",
      "        && heldPads.isEmpty",
      "    let target = core.autoPageTarget",
      "…",
      "if let target {",
      "    // A new rule, or the user left the previous rule's page: remember where they are.",
      "    if autoShown == nil || shown != autoShown { pageBeforeAuto = shown }",
      "    autoShown = target",
      "    return showPage(.go(pageID: target))",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/AutoPages.swift#autoPageTarget",
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.showPage"
     ]
    },
    {
     "ad": "HostCore.isRunnable",
     "tur": "fonksiyon",
     "ne": "Bir tuşun şu anda çalıştırılıp çalıştırılamayacağını söyler. Tuşun iPad'de soluk görünmesi de bundan gelir.",
     "sozde": [
      "tuş kapalıysa veya eylemi yoksa hayır",
      "döner düğme veya fader Mac onayı istiyorsa hayır",
      "betik eylemiyse hayır",
      "macOS izni eksikse hayır",
      "Claude tuşuysa açık oturum var mı, bak",
      "OBS veya Mixr tuşuysa o uygulama hazır mı, bak"
     ],
     "kod": [
      "public func isRunnable(_ control: ControlConfig, overVPN: Bool = false) -> Bool {",
      "    guard control.enabled, let action = control.action else { return false }",
      "    // security.md 9: over VPN, scripts run only with \"Run scripts on remote connections\".",
      "    // Scripts have no runner yet (K4), so today this only keeps the rule in place.",
      "    if action.isScript, overVPN, !config.settings.allowScriptsOverVPN { return false }",
      "…",
      "let supported = supportedActions.contains(action.kind) || Self.builtInActions.contains(action.kind)",
      "guard supported, !action.isScript, !needsPermission(control) else {",
      "    return false",
      "}",
      "…",
      "if case .obs(let a) = action { return obs.display(for: a).available }",
      "// Mixr controls are usable only while Mixr runs and the app plays (protocol.md 9.1).",
      "return mixr.display(for: action)?.available ?? true"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Mixr.swift#MixrState.display"
     ],
     "not": "Kabuk ve AppleScript eylemleri config'e yazılabilir ama henüz çalıştıran kod yok. Bu yüzden burada hep reddedilir."
    },
    {
     "ad": "HostCore.controlStates",
     "tur": "fonksiyon",
     "ne": "Bütün tuşların o anki başlığını, simgesini, değerini ve etkinliğini hesaplar.",
     "sozde": [
      "değişken sayfaların tuşlarını ekle",
      "her config tuşu için:",
      "    Mixr veya OBS değerini al",
      "    başlık, simge ve etkinliği yaz",
      "    bilgi kutusuysa toplanan veriden doldur"
     ],
     "kod": [
      "public func controlStates(overVPN: Bool = false, view: DynamicView = DynamicView(),",
      "                          promptsShown: Int = 0) -> [String: ControlState] {",
      "    var states = dynamicStates(view: view)",
      "    states.merge(appTabStates) { $1 }",
      "    let readsNowPlaying = config.pages.contains { $0.controls.contains { $0.show == .mediaNowPlaying } }",
      "    for control in config.pages.flatMap(\\.controls) {",
      "…",
      "if control.enabled, let action = control.action, supportedActions.contains(action.kind),",
      "   let mixr = mixr.display(for: action) {",
      "    badge = badge ?? mixr.badge",
      "    value = mixr.value",
      "}",
      "…",
      "var state = ControlState(title: control.title, iconHash: iconHash(control), value: value,",
      "                         badge: badge, enabled: isRunnable(control, overVPN: overVPN))"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.isRunnable",
      "Packages/DeckCore/Sources/DeckCore/Mixr.swift#MixrState.display",
      "Packages/DeckCore/Sources/DeckCore/Dashboard.swift#DashboardState.state",
      "Packages/DeckCore/Sources/DeckCore/DynamicPages.swift#dynamicControl"
     ]
    },
    {
     "ad": "HostCore.evaluatePairing",
     "tur": "fonksiyon",
     "ne": "Eşleşme isteğini açık pencereye sorar. Pencere yoksa istek kapalı sayılır.",
     "sozde": [
      "pencere yoksa \"kapalı\" dön",
      "pencereye değerlendirt",
      "pencerenin yeni durumunu sakla"
     ],
     "kod": [
      "func evaluatePairing(_ request: PairRequestBody, channelBinding: Data, address: String,",
      "                     now: Double) -> PairDecision {",
      "    guard var w = pairing else { return .closed }",
      "    let decision = w.evaluate(request, hostID: hostID, channelBinding: channelBinding,",
      "                              address: address, now: now)",
      "    pairing = w",
      "    return decision",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Pairing.swift#PairingWindow.evaluate"
     ]
    },
    {
     "ad": "HostCore.confirmPairing",
     "tur": "fonksiyon",
     "ne": "Mac'teki \"Add\" ile cihazı kayıtlı listeye ekler.",
     "sozde": [
      "istek hâlâ geçerli mi, bak",
      "pencereyi kapat",
      "cihazı listeye ekle"
     ],
     "kod": [
      "public func confirmPairing(deviceID: String, now: Double, date: Date = Date()) -> PairedDevice? {",
      "    guard var w = pairing, let p = w.confirm(deviceID: deviceID, now: now) else { return nil }",
      "    pairing = nil",
      "    let device = PairedDevice(deviceID: p.deviceID, name: p.deviceName,",
      "                              publicKey: Base64URL.encode(p.publicKey), pairedAt: date)",
      "    registry.add(device)",
      "    return device",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Pairing.swift#PairingWindow"
     ]
    },
    {
     "ad": "HostCore.openClaudePrompt",
     "tur": "fonksiyon",
     "ne": "Ayar açıksa yeni bir izin isteği açar.",
     "sozde": [
      "ayar kapalıysa çık",
      "isteği kayda ekle"
     ],
     "kod": [
      "public func openClaudePrompt(_ request: ClaudePermissionRequest, now: Double) -> ClaudeOpenPrompt? {",
      "    guard config.settings.claudeApprovals else { return nil }",
      "    return claudePrompts.open(request, now: now)",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/ClaudePermission.swift#ClaudePromptRegistry.open"
     ]
    },
    {
     "ad": "HostCore.replaceConfig",
     "tur": "fonksiyon",
     "ne": "Çalışan config'i değiştirir. Yerleşim değiştiyse numarasını artırır.",
     "sozde": [
      "yeni yerleşim eskisinden farklıysa numarayı artır",
      "config'i değiştir"
     ],
     "kod": [
      "public func replaceConfig(_ config: HostConfig) {",
      "    if config.layout(grid: grid, omitting: omittedPages) != layout() { layoutRevision += 1 }",
      "    self.config = config"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostConfig.swift#HostConfig.layout"
     ],
     "not": "Numara artınca eski yerleşimle gelen dokunuşlar reddedilir."
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/Icons.swift": {
   "kisa": "Simge alışverişi",
   "ozet": "Mac'in simgeleri özetleriyle saklaması ve iPad'in eksik olanları istemesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/Input.swift": {
   "kisa": "Dokunma mesajı",
   "ozet": "iPad'in yolladığı tek giriş mesajının tarifi: tuş, fader veya döner düğme.",
   "parcalar": [
    {
     "ad": "InputBody",
     "tur": "tür",
     "ne": "iPad'in yolladığı giriş mesajı: hangi tuş, hangi olay, hangi değer.",
     "sozde": [
      "yerleşim numarası",
      "tuş kimliği",
      "olay: tuş, fader veya döner düğme",
      "dokunma zamanı",
      "JSON'a yaz"
     ],
     "kod": [
      "    public func encode(to encoder: Encoder) throws {",
      "        var c = encoder.container(keyedBy: CodingKeys.self)",
      "        try c.encode(layoutRevision, forKey: .layoutRevision)",
      "        try c.encode(controlID, forKey: .controlID)",
      "        try c.encode(kind, forKey: .kind)",
      "        try c.encode(t, forKey: .t)",
      "        try c.encodeIfPresent(part, forKey: .part)",
      "        try c.encodeIfPresent(velocity, forKey: .velocity)",
      "        switch event {",
      "        case .key(let e):",
      "            try c.encode(e, forKey: .event)",
      "        case .fader(let phase, let value):",
      "            try c.encode(phase, forKey: .phase)",
      "            try c.encode(value, forKey: .value)",
      "        case .rotary(let delta):",
      "            try c.encode(delta, forKey: .delta)",
      "        }",
      "    }",
      "}"
     ],
     "cagirir": []
    },
    {
     "ad": "InputBody.validate",
     "tur": "fonksiyon",
     "ne": "Gelen girişi Mac'teki yerleşimle karşılaştırır. Sayı aralık dışındaysa veya tuş yoksa hata verir.",
     "sozde": [
      "sayılar geçerli aralıkta mı, bak",
      "bitiren olaysa (bırakıldı, end) burada bitir",
      "yerleşim numarası güncel mi, bak",
      "tuş var mı ve türü uyuyor mu, bak"
     ],
     "kod": [
      "public func validate(currentLayoutRevision: Int,",
      "                     controlKinds: [String: ControlKind]) throws {",
      "    guard t.isFinite else { throw InputValidationError.valueOutOfRange }",
      "    switch event {",
      "    case .fader(_, let value):",
      "        guard value.isFinite, Limits.faderRange.contains(value) else {",
      "            throw InputValidationError.valueOutOfRange",
      "        }",
      "    case .rotary(let delta):",
      "        guard Limits.rotaryDeltaRange.contains(delta) else {",
      "            throw InputValidationError.valueOutOfRange",
      "        }",
      "    case .key:",
      "        if let velocity, !(velocity.isFinite && (0...1).contains(velocity)) {",
      "            throw InputValidationError.valueOutOfRange",
      "        }",
      "    }",
      "    // Finishing events are handled from the host's own pressed/dragging record,",
      "    // whatever the layout revision (protocol.md 6.4).",
      "    if event.isFinishing { return }",
      "    guard layoutRevision == currentLayoutRevision else { throw InputValidationError.staleLayout }",
      "    guard let expected = controlKinds[controlID] else { throw InputValidationError.unknownControl }",
      "    guard expected == kind else {",
      "        throw InputValidationError.kindMismatch(expected: expected, got: kind)",
      "    }",
      "}"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/KeySymbols.swift": {
   "kisa": "Tuş sembolleri",
   "ozet": "Uygulama açmayan tuşların sabit simge tablosu.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/LayoutMigration.swift": {
   "kisa": "Güncellemede yerleşim",
   "ozet": "Eski config.json dosyalarına yeni ekran yerleşimlerini ekler, kullanıcınınkine dokunmaz.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/LayoutVariants.swift": {
   "kisa": "Ekrana göre yerleşim",
   "ozet": "Dikey iPad ve iPhone için sayfaların ayrı yerleşimleri.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/LogicPro.swift": {
   "kisa": "Logic mikseri",
   "ozet": "Logic Pro ile Mackie Control dilinde konuşan sayfanın kuralları.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/MIDIOSC.swift": {
   "kisa": "MIDI ve OSC mesajları",
   "ozet": "Tuş ve fader hareketini MIDI veya OSC mesajına çevirir, son değerleri hatırlar.",
   "parcalar": [
    {
     "ad": "OutputState.messages",
     "tur": "fonksiyon",
     "ne": "Tuş veya fader hareketinden yollanacak MIDI ya da OSC mesajını üretir.",
     "sozde": [
      "tuşun eylemi değiştiyse eski değerleri unut",
      "MIDI ise nota, kontrol veya program mesajı kur",
      "OSC ise adres ve değerle paket kur"
     ],
     "kod": [
      "public mutating func messages(for action: Action, controlID: String, event: InputEvent) -> [OutputMessage] {",
      "    if sources[controlID] != action {",
      "        ccValues[controlID] = nil",
      "        oscValues[controlID] = nil",
      "        toggles[controlID] = nil",
      "        sources[controlID] = action",
      "    }",
      "    switch action {",
      "    case .midi(let m): return midi(m, controlID: controlID, event: event)",
      "    case .osc(let o): return osc(o, controlID: controlID, event: event)",
      "    default: return []",
      "    }",
      "}"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/Meeting.swift": {
   "kisa": "Toplantı kuralları",
   "ozet": "Hangi pencerenin görüşme olduğunu ve düğme etiketlerinden mikrofonun açık olup olmadığını çıkarır.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/Messages.swift": {
   "kisa": "Mesaj zarfı",
   "ozet": "Ağdan geçen her mesajın ortak zarfı ve JSON'a çevrilmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/Mixr.swift": {
   "kisa": "Mixr dili",
   "ozet": "Mixr'a giden isteklerin, gelen yanıtların ve Mixr'ın son bilinen durumunun tarifi.",
   "parcalar": [
    {
     "ad": "MixrState.request",
     "tur": "fonksiyon",
     "ne": "Tuş veya fader hareketini Mixr'ın anlayacağı isteğe çevirir. Yapacak iş yoksa boş döner.",
     "sozde": [
      "Mixr kapalıysa boş dön",
      "susturma tuşuysa tersine çevir",
      "ses eylemiyse yeni değeri hesapla",
      "isteği döndür"
     ],
     "kod": [
      "public func request(for action: Action, event: InputEvent) -> MixrRequest? {",
      "    guard connected else { return nil }",
      "    switch (action, event) {",
      "    case (.mixrAppMute(let id), .key(.down)):",
      "        return app(id).map { .appSetMuted(appID: id, muted: !$0.muted) }",
      "    case (.mixrAppOutput(let id, let uid), .key(.down)):",
      "        guard app(id) != nil else { return nil }",
      "        return .appSetOutput(appID: id, outputUID: uid)",
      "    case (.mixrAppVolume(let id, let step), _):",
      "        guard let app = app(id),",
      "              let volume = Self.newValue(current: app.volume, step: step, event: event) else { return nil }",
      "        return .appSetVolume(appID: id, volume: volume)"
     ],
     "cagirir": []
    },
    {
     "ad": "MixrState.display",
     "tur": "fonksiyon",
     "ne": "Mixr'a bağlı bir tuşun ne göstereceğini söyler: değer, rozet ve kullanılabilirlik.",
     "sozde": [
      "Mixr kapalıysa \"kapalı\" rozeti ver",
      "uygulama ses çıkarmıyorsa kullanılamaz say",
      "değilse ses seviyesini ve sessiz rozetini ver"
     ],
     "kod": [
      "guard connected else { return MixrDisplay(available: false, value: nil, badge: MixrAPI.offBadge) }",
      "if let appID {",
      "    guard let app = app(appID) else {",
      "        return MixrDisplay(available: false, value: nil, badge: MixrAPI.notPlayingBadge)",
      "    }",
      "    switch action {",
      "    case .mixrAppVolume: return MixrDisplay(available: true, value: app.volume,",
      "                                            badge: app.muted ? MixrAPI.mutedBadge : nil)"
     ],
     "cagirir": []
    },
    {
     "ad": "MixrState.apply",
     "tur": "fonksiyon",
     "ne": "Mixr'dan gelen mesajı bilinen duruma işler.",
     "sozde": [
      "uygulama listesi geldiyse değiştir",
      "tek uygulama geldiyse onu güncelle",
      "çıkış, cihaz veya mikrofon bilgisini yaz"
     ],
     "kod": [
      "public mutating func apply(_ message: MixrMessage) {",
      "    switch message {",
      "    case .apps(_, let list): apps = list",
      "    case .app(_, let app):",
      "        if let i = apps.firstIndex(where: { $0.appID == app.appID }) { apps[i] = app }",
      "    case .output(_, let o): output = o",
      "    case .devices(_, let list): devices = list",
      "    case .input(_, let i): input = i",
      "    case .hello, .subscribed, .error, .other: break",
      "    }",
      "}"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/NeedsYou.swift": {
   "kisa": "Seni bekleyenler",
   "ozet": "Home'daki \"Needs You\" kutusunun listesini hazırlar.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/NewLayout.swift": {
   "kisa": "Yeni düzene geçiş",
   "ozet": "\"Use New Layout…\" seçilince varsayılan sayfaları yeniler, kullanıcının tuşlarını taşır.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/NowPlaying.swift": {
   "kisa": "Çalan şarkı kuralları",
   "ozet": "Music ve Spotify için sabit AppleScript'ler ve çıktının denetlenmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/OBS.swift": {
   "kisa": "OBS dili",
   "ozet": "OBS'e gidebilen isteklerin listesi ve OBS'in yanıtlarının okunması.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/PageEditing.swift": {
   "kisa": "Sayfa düzenleme kuralları",
   "ozet": "Sayfa düzenleyicinin yaptığı her değişikliği config'in bir kopyasında uygular ve denetler.",
   "parcalar": [
    {
     "ad": "HostConfig.applying",
     "tur": "fonksiyon",
     "ne": "Bir düzenlemeyi config'in kopyasında dener. Sonuç geçersizse asıl config değişmez.",
     "sozde": [
      "kopya al",
      "değişikliği uygula",
      "kopyayı denetle",
      "geçerliyse kopyayı döndür"
     ],
     "kod": [
      "public func applying(_ edit: PageEdit, grid: Grid) throws -> HostConfig {",
      "    var copy = self",
      "    try copy.apply(edit, grid: grid)",
      "    do {",
      "        try copy.validate(grid: grid)",
      "    } catch let error as ConfigError {",
      "        throw PageEditError.invalid(error)",
      "    }",
      "    return copy",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/HostConfig.swift#HostConfig.validate"
     ]
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/PageRequest.swift": {
   "kisa": "Sayfa isteği",
   "ozet": "iPad'de kaydırınca veya sekmeye dokununca yollanan mesajın tarifi.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/PageTabSymbols.swift": {
   "kisa": "Sekme simgeleri",
   "ozet": "iPhone sekme çubuğundaki simgeler ve uyarı sayısı.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/PageTabs.swift": {
   "kisa": "Sekmeler",
   "ozet": "Sayfaları sekmelere toplar. Claude, Codex ve Antigravity aynı sekmede durur.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/PageTheme.swift": {
   "kisa": "Sayfa renkleri",
   "ozet": "Claude, Codex ve Antigravity sayfalarının renkleri.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/Pairing.swift": {
   "kisa": "Eşleşme kuralları",
   "ozet": "QR kodunun içeriği, eşleşme penceresinin süresi ve yanlış deneme sınırları. Eşleşmiş cihaz listesi de burada.",
   "parcalar": [
    {
     "ad": "PairingInvite.parse",
     "tur": "fonksiyon",
     "ne": "QR'daki metni denetleyip davete çevirir.",
     "sozde": [
      "adres biçimi doğru mu, bak",
      "sürüm, Mac kimliği, parmak izi, sır ve süreyi denetle",
      "daveti döndür"
     ],
     "kod": [
      "public static func parse(_ uri: String) throws -> PairingInvite {",
      "    guard uri.utf8.count <= 1024, let c = URLComponents(string: uri),",
      "          c.scheme?.lowercased() == scheme, c.host?.lowercased() == \"pair\" else {",
      "        throw ParseError.notAnInvite",
      "    }",
      "…",
      "guard q[\"v\"] == String(version) else { throw ParseError.unsupportedVersion }",
      "guard let hid = q[\"hid\"], DeckCrypto.isValidHostID(hid) else { throw ParseError.badField(\"hid\") }",
      "guard let fp = q[\"fp\"], Base64URL.decode(fp)?.count == 32 else { throw ParseError.badField(\"fp\") }",
      "guard let s = q[\"s\"].flatMap(Base64URL.decode), s.count == DeckCrypto.secretLength else {",
      "    throw ParseError.badField(\"s\")",
      "}",
      "guard let exp = q[\"exp\"].flatMap(Int.init), exp > 0 else { throw ParseError.badField(\"exp\") }",
      "let name = q[\"n\"] ?? \"\"",
      "return PairingInvite(hostID: hid, fingerprint: fp, secret: s, expires: exp, hostName: name)"
     ],
     "cagirir": []
    },
    {
     "ad": "PairingWindow",
     "tur": "tür",
     "ne": "120 saniye açık kalan eşleşme penceresi. Sırrı ve bekleyen isteği tutar, bir kez kullanılır.",
     "sozde": [
      "açılırken yeni sır üret",
      "süre dolunca kapalı say",
      "onaylanınca kendini kapat"
     ],
     "kod": [
      "public init(secret: Data = DeckCrypto.randomBytes(DeckCrypto.secretLength), now: Double) {",
      "    self.secret = secret",
      "    self.openedAt = now",
      "}",
      "",
      "public var expiresAt: Double { openedAt + Self.duration }",
      "",
      "public func isOpen(now: Double) -> Bool { !isClosed && now < expiresAt }",
      "…",
      "public mutating func confirm(deviceID: String, now: Double) -> PendingPairing? {",
      "    guard !isClosed, let p = pending, p.deviceID == deviceID,",
      "          now - p.requestedAt < Self.confirmTimeout else { return nil }",
      "    pending = nil",
      "    isClosed = true",
      "    return p",
      "}"
     ],
     "cagirir": []
    },
    {
     "ad": "PairingWindow.evaluate",
     "tur": "fonksiyon",
     "ne": "Eşleşmek isteyen cihazın QR'daki sırrı gerçekten bildiğini denetler.",
     "sozde": [
      "pencere kapalıysa \"kapalı\" dön",
      "aynı adresten çok yanlış geldiyse reddet",
      "bekleyen başka istek varsa \"meşgul\" dön",
      "kanıtı ve imzayı denetle",
      "kanıt yanlışsa say, çok olduysa pencereyi kapat",
      "doğruysa Mac'teki onayı bekle"
     ],
     "kod": [
      "guard isOpen(now: now) else { return .closed }",
      "guard (badProofsByAddress[address] ?? 0) < Self.maxBadProofsPerAddress else { return .rejected }",
      "if let p = pending {",
      "    guard now - p.requestedAt >= Self.confirmTimeout else { return .busy }",
      "    pending = nil   // the Mac never answered: the earlier request is rejected (step 7)",
      "}",
      "…",
      "guard DeckCrypto.isValidPairingProof(proof, secret: secret, transcript: transcript) else {",
      "    badProofsByAddress[address, default: 0] += 1",
      "    badProofsTotal += 1",
      "    if badProofsTotal >= Self.maxBadProofsTotal { isClosed = true }",
      "    return .rejected",
      "}",
      "…",
      "let p = PendingPairing(deviceID: DeckCrypto.deviceID(publicKey: publicKey),",
      "                       deviceName: name.isEmpty ? \"iPad\" : name, publicKey: publicKey,",
      "                       sas: DeckCrypto.sasCode(channelBinding: cb), requestedAt: now)",
      "pending = p",
      "return .awaitingConfirmation(p)"
     ],
     "cagirir": []
    },
    {
     "ad": "AuthThrottle",
     "tur": "tür",
     "ne": "Bir adresten bir dakikada beş başarısız deneme gelirse o adresi bir dakika engeller.",
     "sozde": [
      "son dakikadaki hataları say",
      "beşe ulaştıysa engelle"
     ],
     "kod": [
      "public func isBlocked(_ address: String, now: Double) -> Bool {",
      "    (blockedUntil[address] ?? -.infinity) > now",
      "}",
      "",
      "public mutating func recordFailure(_ address: String, now: Double) {",
      "    var list = (failures[address] ?? []).filter { now - $0 < Self.window }",
      "    list.append(now)",
      "    if list.count >= Self.maxFailures {",
      "        blockedUntil[address] = now + Self.blockFor",
      "        list.removeAll()"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/PhoneLayout.swift": {
   "kisa": "iPhone dikey düzeni",
   "ozet": "Beşe üç ızgarayı iPhone'da kayan tek sütuna çevirir.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/Protocol.swift": {
   "kisa": "Mesaj türleri ve sınırlar",
   "ozet": "İletişimin sabitleri, mesaj türleri ve iPad'in hangi mesajı ne zaman yollayabileceği.",
   "parcalar": [
    {
     "ad": "hostHandlingFromRemote",
     "tur": "fonksiyon",
     "ne": "iPad'den gelen mesaj türünün şu anda kabul edilip edilmeyeceğini söyler.",
     "sozde": [
      "kimlik doğrulandıysa:",
      "    giriş, simge, sayfa ve yanıt mesajlarını kabul et",
      "    ötekilere hata dön",
      "doğrulanmadıysa:",
      "    yalnızca tanışma mesajlarını kabul et",
      "    ötekilerde bağlantıyı kapat"
     ],
     "kod": [
      "public func hostHandlingFromRemote(authenticated: Bool) -> RemoteMessageVerdict {",
      "    if authenticated {",
      "        switch self {",
      "        case .input, .iconRequest, .resync, .promptAnswer, .pageRequest, .claudeCompose, .claudeSelect,",
      "             .ping, .pong:",
      "            return .accept",
      "        case .unknown:",
      "            return .reject(.unknownType)",
      "        default:",
      "            // A known type a remote must never send after auth (e.g. snapshot, hello again).",
      "            return .reject(.badMessage)",
      "        }",
      "    }",
      "    switch self {",
      "    case .hello, .pairRequest, .authResponse, .ping, .pong:",
      "        return .accept",
      "    default:",
      "        return .close",
      "    }",
      "}"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/Push.swift": {
   "kisa": "İtilen değerler",
   "ozet": "Yerel betiklerin kutulara yolladığı değerlerin kuralları.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift": {
   "kisa": "iPad tarafının karar yeri",
   "ozet": "iPad'in Mac'le konuşmasını yürütür: kimliğini kanıtlar, girişleri mesaja çevirir, gelen durumu uygular. Ağa kendisi dokunmaz.",
   "parcalar": [
    {
     "ad": "RemoteSession.start",
     "tur": "fonksiyon",
     "ne": "Konuşmanın ilk mesajını, selamı hazırlar.",
     "sozde": [
      "yeni mesaj numarası al",
      "sürüm, cihaz ve yetenekleri yaz",
      "yollanacak mesajı döndür"
     ],
     "kod": [
      "public func start() -> [RemoteOutput] {",
      "    let id = takeID()",
      "    helloID = id",
      "    let body = HelloBody(protocol: DeckProtocol.supported, app: app, role: .remote, device: device,",
      "                         capabilities: [\"icons.v1\", ClaudePermission.capability, ClaudeCompose.capability,",
      "                                       ClaudeCompose.sessionCapability, ClaudeChat.capability])",
      "    return [send(.hello(body), id: id)]",
      "}"
     ],
     "cagirir": []
    },
    {
     "ad": "RemoteSession.press",
     "tur": "fonksiyon",
     "ne": "Tuş olayını ağa gidecek mesaja çevirir. Mesajda yalnızca tuşun kimliği vardır, ne yapacağı yoktur.",
     "sozde": [
      "kimlik doğrulanmadıysa hiçbir şey yollama",
      "yerleşim numarası, tuş kimliği ve olayla mesaj kur",
      "sıradaki numarayla yolla"
     ],
     "kod": [
      "public func press(controlID: String, event: KeyEvent, t: Double, part: MediaPart? = nil,",
      "                  velocity: Double? = nil) -> [RemoteOutput] {",
      "    guard isAuthenticated, !isClosed, let view else { return [] }",
      "    let v = event == .down ? velocity.flatMap { $0.isFinite ? min(max($0, 0), 1) : nil } : nil",
      "    let body = InputBody(layoutRevision: view.layoutRevision, controlID: controlID,",
      "                         event: .key(event), t: t, part: part, velocity: v)",
      "    return [send(.input(body), id: takeID())]",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Input.swift#InputBody"
     ],
     "not": "Tuşun Mac'te ne yaptığını iPad bilmez. Güvenlik kuralı K1 budur."
    },
    {
     "ad": "RemoteSession.fader",
     "tur": "fonksiyon",
     "ne": "Fader değerini 0-1 arasına sıkıştırıp mesaja çevirir.",
     "sozde": [
      "sayı geçersizse yollama",
      "değeri 0 ile 1 arasına al",
      "giriş mesajı kur"
     ],
     "kod": [
      "public func fader(controlID: String, phase: FaderPhase, value: Double, t: Double) -> [RemoteOutput] {",
      "    guard value.isFinite else { return [] }",
      "    let clamped = min(Limits.faderRange.upperBound, max(Limits.faderRange.lowerBound, value))",
      "    return input(controlID: controlID, event: .fader(phase: phase, value: clamped), t: t)",
      "}"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/Input.swift#InputBody"
     ]
    },
    {
     "ad": "RemoteSession.probe",
     "tur": "fonksiyon",
     "ne": "Hat bir saniyedir sessizse Mac'e \"orada mısın\" diye sorar. Ölü bağlantı böylece dört saniyede anlaşılır.",
     "sozde": [
      "yakında mesaj geldiyse çık",
      "yanıt için dört saniye süre tanı",
      "az önce sorulmadıysa ping yolla"
     ],
     "kod": [
      "public func probe(now: Double) -> [RemoteOutput] {",
      "    guard isAuthenticated, !isClosed, probeDeadline == nil, now - lastReceived >= 1 else {",
      "        return []",
      "    }",
      "    probeDeadline = now + Limits.remoteProbeSeconds",
      "    guard now - lastPing >= 1 else { return [] }",
      "    lastPing = now",
      "    return [send(.ping, id: takeID())]",
      "}"
     ],
     "cagirir": [],
     "not": "Dört saniye dolarsa bağlantıyı tick kapatır."
    },
    {
     "ad": "RemoteSession.answerPrompt",
     "tur": "fonksiyon",
     "ne": "İzin yanıtını mesaja çevirir. Mac bu özelliği desteklemiyorsa hiçbir şey yollamaz.",
     "sozde": [
      "bağlı mı ve Mac destekliyor mu, bak",
      "istek numarasının biçimini denetle",
      "yanıt mesajını kur"
     ],
     "kod": [
      "public func answerPrompt(promptID: String, allow: Bool) -> [RemoteOutput] {",
      "    guard isAuthenticated, !isClosed, hostSupportsPrompts,",
      "          ClaudePromptRegistry.isValidPromptID(promptID) else { return [] }",
      "    return [send(.promptAnswer(PromptAnswerBody(promptID: promptID, allow: allow)), id: takeID())]",
      "}"
     ],
     "cagirir": []
    },
    {
     "ad": "RemoteSession.challenge",
     "tur": "fonksiyon",
     "ne": "Mac'in kimlik sorusunu yanıtlar. İlk seferde QR'daki sırla eşleşmek ister, sonra yalnızca imza atar.",
     "sozde": [
      "soru bozuksa bağlantıyı bitir",
      "henüz eşleşmediyse:",
      "    sırrı bildiğini kanıtla",
      "    imzala, eşleşme isteği yolla",
      "    altı haneli kodu ekranda göster",
      "eşleştiyse soruyu imzala ve yolla"
     ],
     "kod": [
      "if !isPaired {",
      "    guard !pairRequestSent, case .pair(let invite, let name) = mode else { return [] }",
      "    pairRequestSent = true",
      "…",
      "let proof = DeckCrypto.pairingProof(secret: invite.secret, transcript: transcript)",
      "let body = PairRequestBody(hostID: invite.hostID, deviceName: name,",
      "                           publicKey: Base64URL.encode(publicKey),",
      "                           proof: Base64URL.encode(proof), signature: Base64URL.encode(signature))",
      "return [send(.pairRequest(body), id: takeID()),",
      "        .showPairingCode(DeckCrypto.sasCode(channelBinding: channelBinding))]",
      "…",
      "let transcript = Transcript.auth(hostID: expectedHostID, nonce: nonce, channelBinding: channelBinding)",
      "guard let signature = try? signer.sign(transcript) else { return fail(.protocolError) }",
      "return [send(.authResponse(AuthResponseBody(deviceID: deviceID,",
      "                                            signature: Base64URL.encode(signature))),",
      "             id: takeID())]"
     ],
     "cagirir": [
      "iOS: Keychain imzası"
     ],
     "not": "Altı haneli kod iki ekranda da görünür. Aynı olduklarına kullanıcı bakar."
    },
    {
     "ad": "RemoteSession.receive",
     "tur": "fonksiyon",
     "ne": "Mac'ten gelen her mesajı türüne göre işler.",
     "sozde": [
      "boyutu ve biçimi denetle",
      "kimlik mesajlarını ilgili yere ver",
      "tam görünüm geldiyse olduğu gibi sakla",
      "yama geldiyse uygula",
      "izin, simge ve sohbet mesajlarını ekrana ilet",
      "bilinmeyen türü yok say"
     ],
     "kod": [
      "public func receive(_ frame: Data, now: Double) -> [RemoteOutput] {",
      "    guard !isClosed else { return [] }",
      "    lastReceived = now",
      "    probeDeadline = nil",
      "    guard frame.count <= Limits.frameBytesAfterAuth else { return fail(.protocolError) }",
      "    guard let envelope = try? WireCoding.decode(frame) else {",
      "        // Unknown or malformed host messages are skipped after auth (forward compatibility).",
      "        return isAuthenticated ? [] : fail(.protocolError)",
      "    }",
      "    switch envelope.message {",
      "    case .hello(let body): return hello(body, re: envelope.re)",
      "    case .authChallenge(let body): return challenge(body)",
      "…",
      "case .snapshot(let body):",
      "    guard isAuthenticated else { return fail(.protocolError) }",
      "    if view == nil { view = RemoteViewState(snapshot: body) } else { view?.apply(snapshot: body) }",
      "    return [.view(view!)]",
      "case .statePatch(let body):",
      "    guard isAuthenticated, var v = view else { return [] }",
      "    let outcome = v.apply(patch: body)",
      "    view = v",
      "    return after(outcome)",
      "…",
      "case .promptShow(let body):",
      "    guard isAuthenticated, hostSupportsPrompts else { return [] }",
      "    return [.promptShow(body)]"
     ],
     "cagirir": [
      "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.challenge",
      "Packages/DeckCore/Sources/DeckCore/State.swift#RemoteViewState.apply",
      "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.hostError"
     ]
    },
    {
     "ad": "RemoteSession.hostError",
     "tur": "fonksiyon",
     "ne": "Mac'in hata mesajının bağlantıyı bitirip bitirmeyeceğine karar verir.",
     "sozde": [
      "eşleşme veya kimlik hatasıysa bağlantıyı nedeniyle bitir",
      "sürüm uyuşmuyorsa hangi tarafın eski olduğunu söyle",
      "başka hata ise bağlıyken yalnızca ekrana bildir"
     ],
     "kod": [
      "private func hostError(_ body: ErrorBody) -> [RemoteOutput] {",
      "    switch body.code {",
      "    case .authFailed: return fail(.authFailed)",
      "    case .pairingRejected: return fail(.pairingRejected)",
      "    case .pairingClosed: return fail(.pairingClosed)",
      "    case .busy: return fail(.busy)",
      "    case .versionUnsupported:",
      "        let hostIsOlder = (body.host?.max ?? 0) < DeckProtocol.supported.min",
      "        return fail(.versionUnsupported(hostIsOlder: hostIsOlder))",
      "    default:",
      "        return isAuthenticated ? [.hostError(body)] : fail(.protocolError)",
      "    }",
      "}"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/RunningActions.swift": {
   "kisa": "Çalışan eylemler",
   "ozet": "Uzun süren eylemleri sayar. Aynı tuş ikinci kez, toplamda dörtten fazla eylem aynı anda çalışmaz.",
   "parcalar": [
    {
     "ad": "RunningActions.begin",
     "tur": "fonksiyon",
     "ne": "Bir tuşun uzun eylemi başlayabilir mi, söyler. En fazla dört tanesi aynı anda çalışır.",
     "sozde": [
      "tuş zaten çalışıyorsa hayır",
      "dört eylem çalışıyorsa hayır",
      "listeye ekle, evet"
     ],
     "kod": [
      "public mutating func begin(_ controlID: String) -> Bool {",
      "    guard !running.contains(controlID), running.count < Self.maxConcurrent else { return false }",
      "    running.insert(controlID)",
      "    return true",
      "}"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/SmartStack.swift": {
   "kisa": "Yığın kuralları",
   "ozet": "Üst üste duran kutulardan hangisinin öne geleceğini ve dokunuşun tuş mu kaydırma mı olduğunu belirler.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/SourceAddress.swift": {
   "kisa": "Adres süzgeci",
   "ozet": "Bağlanan adresin ev ağından mı, VPN'den mi yoksa dışarıdan mı geldiğine karar verir.",
   "parcalar": [
    {
     "ad": "SourceAddressFilter.verdict",
     "tur": "fonksiyon",
     "ne": "Bir adresin yerel, VPN veya reddedilecek bir adres olduğuna karar verir.",
     "sozde": [
      "Mac'in kendisi veya doğrudan bağlıysa yerel",
      "VPN aralığındaysa ayara göre kabul et veya reddet",
      "ev ağındaysa yerel",
      "başka her şeyi reddet"
     ],
     "kod": [
      "public func verdict(for address: InetAddress) -> Verdict {",
      "    if Self.alwaysLocal.contains(where: { $0.contains(address) }) { return .local }",
      "    let isVPN = (Self.tailscalePrefixes + vpnInterfacePrefixes).contains { $0.contains(address) }",
      "    if isVPN { return allowVPN ? .vpn : .refused }",
      "    if physicalPrefixes.contains(where: { $0.contains(address) }) { return .local }",
      "    return .refused",
      "}"
     ],
     "cagirir": []
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/State.swift": {
   "kisa": "Ekranda görünen durum",
   "ozet": "iPad'e giden sayfa yerleşimi ve tuş durumları. Yalnızca değişenleri taşıyan yama da burada.",
   "parcalar": [
    {
     "ad": "ControlStatePatch",
     "tur": "tür",
     "ne": "Bir tuşun eski ve yeni durumu arasındaki farkı taşır. Yalnızca değişen alanlar ağa çıkar.",
     "sozde": [
      "her alanı karşılaştır",
      "aynıysa hiç yazma",
      "yeni değer varsa onu yaz",
      "değer kalktıysa null yaz"
     ],
     "kod": [
      "extension ControlStatePatch {",
      "    /// The patch that turns `old` into `new`: changed fields only, removed ones as `null`.",
      "    public init(diff old: ControlState, _ new: ControlState) {",
      "        func field<T: Codable & Equatable & Sendable>(_ a: T?, _ b: T?) -> PatchField<T> {",
      "            if a == b { return .unchanged }",
      "            return b.map { .set($0) } ?? .delete",
      "        }",
      "        self.init(title: field(old.title, new.title), iconHash: field(old.iconHash, new.iconHash),",
      "                  value: field(old.value, new.value), badge: field(old.badge, new.badge),"
     ],
     "cagirir": []
    },
    {
     "ad": "RemoteViewState.apply",
     "tur": "fonksiyon",
     "ne": "Mac'ten gelen yamayı ekrandaki duruma işler. Arada bir yama kaçtıysa uygulamaz, tam görünüm ister.",
     "sozde": [
      "numara bir öncekinin devamı değilse yenisini iste",
      "her tuşun değişen alanlarını yaz",
      "numarayı ilerlet"
     ],
     "kod": [
      "public mutating func apply(patch: StatePatchBody) -> Outcome {",
      "    guard patch.epoch == epoch, patch.revision == revision + 1 else {",
      "        return .needsResync(lastRevision: revision)",
      "    }",
      "    for (controlID, change) in patch.changes {",
      "        states[controlID] = (states[controlID] ?? ControlState()).applying(change)",
      "    }",
      "    revision = patch.revision",
      "    return .applied",
      "}"
     ],
     "cagirir": [],
     "not": "Bu adda üç fonksiyon var: tam görünüm, yama ve sayfa değişimi için."
    }
   ]
  },
  "Packages/DeckCore/Sources/DeckCore/SystemStats.swift": {
   "kisa": "Mac yükü hesapları",
   "ozet": "Ölçümlerden yüzde ve ağ hızı hesaplar, son iki dakikayı tutar.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/TileRings.swift": {
   "kisa": "Halka kutusu",
   "ozet": "İç içe kullanım halkalarının verisi.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/TopApps.swift": {
   "kisa": "CPU sıralaması",
   "ozet": "Süreçleri uygulamalarına bağlar ve bir dakikalık işlemci payını hesaplar.",
   "parcalar": []
  },
  "Packages/DeckCore/Sources/DeckCore/Weather.swift": {
   "kisa": "Hava durumu kuralları",
   "ozet": "Open-Meteo adreslerini kurar ve gelen tahmini denetleyip karta çevirir.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/AbletonClipsTests.swift": {
   "kisa": "AbletonClips testi",
   "ozet": "Şunu sınar: Ableton klip ızgarası, sahneler ve Live'dan gelen bozuk mesajlar.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/AbletonDetailTests.swift": {
   "kisa": "AbletonDetail testi",
   "ozet": "Şunu sınar: Ableton'da seçili kanalın ayrıntı değerleri ve betiğe giden mesajlar.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/AbletonLiveTests.swift": {
   "kisa": "AbletonLive testi",
   "ozet": "Şunu sınar: Ableton sayfasının eklenmesi, kanal grupları ve güvenilmeyen girişler.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/AntigravityPageTests.swift": {
   "kisa": "AntigravityPage testi",
   "ozet": "Şunu sınar: Antigravity olaylarının oturum durumuna çevrilmesi ve kutuların metni.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/AutoPagesEditingTests.swift": {
   "kisa": "AutoPagesEditing testi",
   "ozet": "Şunu sınar: Otomatik sayfa kurallarını ekleme, silme ve sıralama.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/AutoPagesTests.swift": {
   "kisa": "AutoPages testi",
   "ozet": "Şunu sınar: Kural sayfa açınca geri dönüş ve parmak ekrandayken sayfanın değişmemesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/CalendarTileTests.swift": {
   "kisa": "CalendarTile testi",
   "ozet": "Şunu sınar: Takvim kartının sırası, etiketleri ve VPN'de gizlenen başlıklar.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudeChatTests.swift": {
   "kisa": "ClaudeChat testi",
   "ozet": "Şunu sınar: Sohbet metninin temizlenmesi ve yalnızca izinli cihazlara gitmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudeComposeTests.swift": {
   "kisa": "ClaudeCompose testi",
   "ozet": "Şunu sınar: iPad'den yazılan metnin izinleri, hedefi ve reddedildiği durumlar.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudeHookScriptTests.swift": {
   "kisa": "ClaudeHookScript testi",
   "ozet": "Şunu sınar: İzin betiğinin yalnızca allow veya deny yanıtında çıktı vermesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudeNewSessionTests.swift": {
   "kisa": "ClaudeNewSession testi",
   "ozet": "Şunu sınar: Yeni oturumun klasör kuralı ve betikte klasör adının güvenle yazılması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudePermissionTests.swift": {
   "kisa": "ClaudePermission testi",
   "ozet": "Şunu sınar: Hangi izin isteğinin iPad'e gideceği ve hangisinin onaylanabileceği.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudePlanUsageTests.swift": {
   "kisa": "ClaudePlanUsage testi",
   "ozet": "Şunu sınar: `/usage` raporunun okunması ve daha yeni kaynağın seçilmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudePromptSessionTests.swift": {
   "kisa": "ClaudePromptSession testi",
   "ozet": "Şunu sınar: İzin kartının açılması, ilk yanıtın geçerli olması ve süre dolması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudeReplyTests.swift": {
   "kisa": "ClaudeReply testi",
   "ozet": "Şunu sınar: Yanıt metni kuralı, hedef oturum seçimi ve gönderme sıklığı.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudeSessionComposeTests.swift": {
   "kisa": "ClaudeSessionCompose testi",
   "ozet": "Şunu sınar: Seçilen oturuma yazma ve hedef değişince hiçbir şey gönderilmemesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudeSessionsAsyncTests.swift": {
   "kisa": "ClaudeSessionsAsync testi",
   "ozet": "Şunu sınar: Geç gelen araç olaylarının oturum durumunu bozmaması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudeSessionsOrderTests.swift": {
   "kisa": "ClaudeSessionsOrder testi",
   "ozet": "Şunu sınar: Kanca saatine göre olayların doğru sıraya konması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudeSessionsTests.swift": {
   "kisa": "ClaudeSessions testi",
   "ozet": "Şunu sınar: Oturum durumlarının kancaları izlemesi ve listenin sırası.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudeSettingsTests.swift": {
   "kisa": "ClaudeSettings testi",
   "ozet": "Şunu sınar: Claude ayar dosyasına ekleme yapılırken kullanıcının ayarlarının korunması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClaudeTokensTests.swift": {
   "kisa": "ClaudeTokens testi",
   "ozet": "Şunu sınar: Yerel HTTP isteklerinin ve token ölçümlerinin okunması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ClockTileTests.swift": {
   "kisa": "ClockTile testi",
   "ozet": "Şunu sınar: Saat kutusundaki özetin sırası ve sınırları.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/CodexPageTests.swift": {
   "kisa": "CodexPage testi",
   "ozet": "Şunu sınar: Codex olaylarının oturum durumuna çevrilmesi ve kutuların metni.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/CodexTests.swift": {
   "kisa": "Codex testi",
   "ozet": "Şunu sınar: Codex'e giden sabit satırlar ve güvenilmeyen sayıların denetimi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/CompactGridTests.swift": {
   "kisa": "CompactGrid testi",
   "ozet": "Şunu sınar: Beş sütunlu sayfanın dört sütuna sığması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ContinuousConfirmTests.swift": {
   "kisa": "ContinuousConfirm testi",
   "ozet": "Şunu sınar: Mac onayı isteyen fader ve döner düğmenin reddedilmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/DashboardPaceTests.swift": {
   "kisa": "DashboardPace testi",
   "ozet": "Şunu sınar: Kullanım hızına göre limitin ne zaman dolacağının tahmini.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/DashboardTests.swift": {
   "kisa": "Dashboard testi",
   "ozet": "Şunu sınar: Claude kullanım dosyasının okunması ve bozuk verinin atılması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/DefaultConfigTests.swift": {
   "kisa": "DefaultConfig testi",
   "ozet": "Şunu sınar: Koddaki varsayılan config'in örnek dosyayla birebir aynı olması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/DesktopActionTests.swift": {
   "kisa": "DesktopAction testi",
   "ozet": "Şunu sınar: Eylem alanlarının denetimi ve eksik izinde tuşun kapanması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/DynamicCompactionTests.swift": {
   "kisa": "DynamicCompaction testi",
   "ozet": "Şunu sınar: Kapanan uygulamadan sonra diğerlerinin öne kayması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/DynamicLayoutGridTests.swift": {
   "kisa": "DynamicLayoutGrid testi",
   "ozet": "Şunu sınar: Değişken sayfaların ızgarayı çakışmadan doldurması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/DynamicMenuStayTests.swift": {
   "kisa": "DynamicMenuStay testi",
   "ozet": "Şunu sınar: Uygulama ve ses menüsünün eylemden sonra açık kalması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/DynamicPagesTests.swift": {
   "kisa": "DynamicPages testi",
   "ozet": "Şunu sınar: Değişken sayfaların yuvaları ve menü eylemlerinin doğru uygulamaya gitmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ExampleConfigTests.swift": {
   "kisa": "ExampleConfig testi",
   "ozet": "Şunu sınar: Örnek config dosyalarının yüklenebilmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/FLStudioMixerTests.swift": {
   "kisa": "FLStudioMixer testi",
   "ozet": "Şunu sınar: FL mikserinin değerleri, grupları ve kurulan betik.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/FLStudioPadsTests.swift": {
   "kisa": "FLStudioPads testi",
   "ozet": "Şunu sınar: Pad'lerin çaldığı notalar ve bağlantı kopunca notanın bitmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/FinalCutShuttleDownshiftTests.swift": {
   "kisa": "FinalCutShuttleDownshift testi",
   "ozet": "Şunu sınar: Hızlı sarmada yavaşlayınca yönün korunması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/FinalCutStripAndShuttleTests.swift": {
   "kisa": "FinalCutStripAndShuttle testi",
   "ozet": "Şunu sınar: Gezinme şeridinin adımları ve hız kademeleri.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/FinalCutTests.swift": {
   "kisa": "FinalCut testi",
   "ozet": "Şunu sınar: Final Cut sayfasının tanınması ve kısayolların yalnızca ona gitmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/FinalCutWorkflowTests.swift": {
   "kisa": "FinalCutWorkflow testi",
   "ozet": "Şunu sınar: Final Cut çalışma tuşlarının sabit kısayolları.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/HomePhoneLandscapeTests.swift": {
   "kisa": "HomePhoneLandscape testi",
   "ozet": "Şunu sınar: Yatay iPhone'da Home sayfasının düzeni.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/HomePhoneLayoutTests.swift": {
   "kisa": "HomePhoneLayout testi",
   "ozet": "Şunu sınar: Dikey iPhone'da Home sayfasının düzeni.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/HostCertificateTests.swift": {
   "kisa": "HostCertificate testi",
   "ozet": "Şunu sınar: Mac sertifikasının doğru anahtarı taşıması ve imzası.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/HostCloseReleaseTests.swift": {
   "kisa": "HostCloseRelease testi",
   "ozet": "Şunu sınar: Bağlantı kapanınca basılı kalan notaların bitmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/HostSessionTests.swift": {
   "kisa": "HostSession testi",
   "ozet": "Şunu sınar: Eşleşme, kimlik doğrulama ve tuşun eylemi çalıştırması uçtan uca.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/IconTests.swift": {
   "kisa": "Icon testi",
   "ozet": "Şunu sınar: Simgelerin özetle istenmesi ve bozuk verinin atılması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/KeySymbolTests.swift": {
   "kisa": "KeySymbol testi",
   "ozet": "Şunu sınar: Her eylemin sabit tablodan bir sembolü olması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/KeyTapTests.swift": {
   "kisa": "KeyTap testi",
   "ozet": "Şunu sınar: Kısa dokunma, basılı tutma ve kaydırmanın ayrılması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/LayoutMigrationTests.swift": {
   "kisa": "LayoutMigration testi",
   "ozet": "Şunu sınar: Eski dosyaya eksik yerleşimlerin bir kez eklenmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/LayoutVariantsOwnerTests.swift": {
   "kisa": "LayoutVariantsOwner testi",
   "ozet": "Şunu sınar: Tuş kimliğinin yığın sahibi yerine geçememesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/LayoutVariantsRemoteTests.swift": {
   "kisa": "LayoutVariantsRemote testi",
   "ozet": "Şunu sınar: iPad'in ekranına uygun yerleşimi alması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/LayoutVariantsTests.swift": {
   "kisa": "LayoutVariants testi",
   "ozet": "Şunu sınar: Ekran yerleşimlerinin dosya biçimi ve bozuk olanların reddi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/LogicBundleIDTests.swift": {
   "kisa": "LogicBundleID testi",
   "ozet": "Şunu sınar: Logic Pro'nun iki uygulama kimliğinin de tanınması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/LogicProTests.swift": {
   "kisa": "LogicPro testi",
   "ozet": "Şunu sınar: Logic ile el sıkışma, fader hareketi ve ışıkların izlenmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/MIDIOSCTests.swift": {
   "kisa": "MIDIOSC testi",
   "ozet": "Şunu sınar: MIDI ve OSC mesajlarının baytları ve notaların bitmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/MIDIStepTests.swift": {
   "kisa": "MIDIStep testi",
   "ozet": "Şunu sınar: Fader değerinin 0-127 arasına yuvarlanması ve adların temizlenmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/MeetingDiscordTests.swift": {
   "kisa": "MeetingDiscord testi",
   "ozet": "Şunu sınar: Discord ses kanalının ve düğme durumlarının tanınması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/MeetingPageTests.swift": {
   "kisa": "MeetingPage testi",
   "ozet": "Şunu sınar: Toplantı sayfasının yalnızca görüşme sırasında çıkması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/MeetingTests.swift": {
   "kisa": "Meeting testi",
   "ozet": "Şunu sınar: Zoom, Teams ve Meet görüşmelerinin ve durumlarının tanınması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/MeetingWebTests.swift": {
   "kisa": "MeetingWeb testi",
   "ozet": "Şunu sınar: Tarayıcıdaki Zoom ve Teams görüşmelerinin tanınması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/MessageCodingTests.swift": {
   "kisa": "MessageCoding testi",
   "ozet": "Şunu sınar: Mesajların JSON'a çevrilip geri okunması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/MixrHoldIDTests.swift": {
   "kisa": "MixrHoldID testi",
   "ozet": "Şunu sınar: Bas-konuş kirasının hangi basışa ait olduğunu taşıması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/MixrInputTests.swift": {
   "kisa": "MixrInput testi",
   "ozet": "Şunu sınar: Mikrofon susturma ve bas-konuş tuşunun davranışı.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/MixrInstalledTests.swift": {
   "kisa": "MixrInstalled testi",
   "ozet": "Şunu sınar: Mixr kurulu değilken ses sayfasının gizlenmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/MixrTests.swift": {
   "kisa": "Mixr testi",
   "ozet": "Şunu sınar: Mixr'a giden satırlar, gelen yanıtlar ve tuşlarda görünen durum.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/NeedsYouTests.swift": {
   "kisa": "NeedsYou testi",
   "ozet": "Şunu sınar: \"Needs You\" listesinin sırası ve biten işlerin görünmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/NewLayoutTests.swift": {
   "kisa": "NewLayout testi",
   "ozet": "Şunu sınar: Yeni düzene geçişte kullanıcının tuşlarının korunması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/NowPlayingTests.swift": {
   "kisa": "NowPlaying testi",
   "ozet": "Şunu sınar: Çalan şarkı çıktısının okunması ve betiklerin sabit kalması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/OBSTests.swift": {
   "kisa": "OBS testi",
   "ozet": "Şunu sınar: OBS kimlik doğrulaması ve yalnızca izinli isteklerin kurulması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/OpenURLTests.swift": {
   "kisa": "OpenURL testi",
   "ozet": "Şunu sınar: Hangi adreslerin açılabileceği.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PageEditingResolvedTests.swift": {
   "kisa": "PageEditingResolved testi",
   "ozet": "Şunu sınar: Sonradan eklenen tuşun özel yerleşimde yer değiştirmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PageEditingTests.swift": {
   "kisa": "PageEditing testi",
   "ozet": "Şunu sınar: Sayfa düzenleyicide ekleme, taşıma, silme ve betik kuralları.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PagePinTests.swift": {
   "kisa": "PagePin testi",
   "ozet": "Şunu sınar: Sabitlenen sayfanın kendiliğinden değişmemesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PageRequestTests.swift": {
   "kisa": "PageRequest testi",
   "ozet": "Şunu sınar: Kaydırma isteğinin sınırları ve menü sayfasında yok sayılması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PageTabDirectionTests.swift": {
   "kisa": "PageTabDirection testi",
   "ozet": "Şunu sınar: Sayfa geçişinin sekme sırasına göre yönü.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PageTabGroupsTests.swift": {
   "kisa": "PageTabGroups testi",
   "ozet": "Şunu sınar: Varsayılan sayfaların beş sekmeye toplanması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PageTabSymbolsTests.swift": {
   "kisa": "PageTabSymbols testi",
   "ozet": "Şunu sınar: Sekme simgeleri ve uyarı sayısı.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PageTabsTests.swift": {
   "kisa": "PageTabs testi",
   "ozet": "Şunu sınar: Yapay zekâ sayfalarının tek sekmeyi paylaşması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PageThemeTests.swift": {
   "kisa": "PageTheme testi",
   "ozet": "Şunu sınar: Sayfa renklerinin yeterli kontrastı.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PairingCryptoTests.swift": {
   "kisa": "PairingCrypto testi",
   "ozet": "Şunu sınar: Eşleşme hesaplarının sabit örneklerle doğrulanması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PhoneLayoutFaderTests.swift": {
   "kisa": "PhoneLayoutFader testi",
   "ozet": "Şunu sınar: iPhone sütununda fader'ların genişliği.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PhoneLayoutTests.swift": {
   "kisa": "PhoneLayout testi",
   "ozet": "Şunu sınar: iPhone sütununda kutuların sıralanması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PlaybackQuitGuardTests.swift": {
   "kisa": "PlaybackQuitGuard testi",
   "ozet": "Şunu sınar: Kapanan müzik uygulamasının betikle yeniden açılmaması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/PushTests.swift": {
   "kisa": "Push testi",
   "ozet": "Şunu sınar: İtilen değerlerde anahtar, ad ve boyut denetimi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/RemoteAccessAndPagesTests.swift": {
   "kisa": "RemoteAccessAndPages testi",
   "ozet": "Şunu sınar: Sayfa tuşları, medya tuşları ve VPN kuralları.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/RemoteLivenessTests.swift": {
   "kisa": "RemoteLiveness testi",
   "ozet": "Şunu sınar: Ölü bağlantının yoklamayla hızlı anlaşılması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ReviewFollowUpTests.swift": {
   "kisa": "ReviewFollowUp testi",
   "ozet": "Şunu sınar: İncelemede bulunan iki hatanın geri gelmemesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ScanFixTests.swift": {
   "kisa": "ScanFix testi",
   "ozet": "Şunu sınar: Kod taramasında bulunan sınır durumları.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/SecurityRuleTests.swift": {
   "kisa": "SecurityRule testi",
   "ozet": "Şunu sınar: Kimlik öncesi ve sonrası izinli mesajlar ile giriş denetimi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/SessionDetailTests.swift": {
   "kisa": "SessionDetail testi",
   "ozet": "Şunu sınar: Oturum ayrıntısının sınırları ve token toplamları.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ShortcutIconTests.swift": {
   "kisa": "ShortcutIcon testi",
   "ozet": "Şunu sınar: Hedef uygulaması olan kısayolun o uygulamanın simgesini alması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/ShortcutTargetAppTests.swift": {
   "kisa": "ShortcutTargetApp testi",
   "ozet": "Şunu sınar: Kısayolun hedef uygulama alanı ve eski dosyalar.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/SmartStackTests.swift": {
   "kisa": "SmartStack testi",
   "ozet": "Şunu sınar: Yığında hangi kutunun öne geldiği ve bozuk yığınların reddi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/StateAndConfigTests.swift": {
   "kisa": "StateAndConfig testi",
   "ozet": "Şunu sınar: Durum yamalarının sırayla uygulanması ve eylemlerin dosya biçimi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/SystemStatsTests.swift": {
   "kisa": "SystemStats testi",
   "ozet": "Şunu sınar: İşlemci ve ağ hesapları.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/TileRingsTests.swift": {
   "kisa": "TileRings testi",
   "ozet": "Şunu sınar: Halkaların limit verisinden çizilmesi.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/TileThemeTests.swift": {
   "kisa": "TileTheme testi",
   "ozet": "Şunu sınar: Halka kutularının kendi yapay zekâsının rengini alması.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/TopAppsTests.swift": {
   "kisa": "TopApps testi",
   "ozet": "Şunu sınar: Süreçlerin doğru uygulamaya sayılması ve bir dakikalık ortalama.",
   "parcalar": []
  },
  "Packages/DeckCore/Tests/DeckCoreTests/WeatherTests.swift": {
   "kisa": "Weather testi",
   "ozet": "Şunu sınar: Hava tahmininin okunması ve adres listesinin sınırı.",
   "parcalar": []
  },
  "README.md": {
   "kisa": "Tanıtım",
   "ozet": "Projenin ekran görüntülü tanıtımı ve kuruluma giden bağlantılar.",
   "parcalar": []
  },
  "docs/config.md": {
   "kisa": "config.json kılavuzu",
   "ozet": "config.json dosyasının bütün alanları, tuş eylemleri, sayfalar ve sayfa düzenleyicinin davranışı.",
   "parcalar": []
  },
  "docs/examples/default-config.json": {
   "kisa": "Varsayılan ayar örneği",
   "ozet": "Yeni kurulumda yazılan config.json'un birebir kopyası. Bir test, koddaki varsayılanla aynı kaldığını denetler.",
   "parcalar": []
  },
  "docs/examples/phonebox-config.json": {
   "kisa": "İkinci ayar örneği",
   "ozet": "Farklı bir sayfa düzeni gösteren hazır config.json örneği.",
   "parcalar": []
  },
  "docs/integrations-design.md": {
   "kisa": "Entegrasyon tasarımı",
   "ozet": "FL Studio, Logic gibi uygulama sayfalarının ortak tasarım kuralları: kanal şeridi ve taşıma çubuğu.",
   "parcalar": []
  },
  "docs/protocol.md": {
   "kisa": "İletişim kuralları",
   "ozet": "iPad ile Mac arasındaki mesajların tarifi. Kod yorumlarındaki `protocol.md` numaraları buraya bakar.",
   "parcalar": []
  },
  "docs/release.md": {
   "kisa": "Yayın kılavuzu",
   "ozet": "İmzalama, noter onayı, .dmg yayını ve Sparkle güncellemesi için adımlar.",
   "parcalar": []
  },
  "docs/security.md": {
   "kisa": "Güvenlik kuralları",
   "ozet": "Projenin güvenlik kuralları (K1-K8) ve her özelliğin sınırları. Çelişki olursa bu belge geçerlidir.",
   "parcalar": []
  },
  "docs/setup-and-testing.md": {
   "kisa": "Kurulum ve deneme",
   "ozet": "Mac ve iPad kurulumu ile özellikleri gerçek cihazda deneme adımları.",
   "parcalar": []
  },
  "project.yml": {
   "kisa": "Xcode projesinin tarifi",
   "ozet": "XcodeGen'in okuduğu tarif: DeckHost ve DeckRemote uygulamaları, izinler ve imza ayarları. Xcode projesi bundan üretilir.",
   "parcalar": []
  },
  "scripts/check-english.py": {
   "kisa": "İngilizce denetimi",
   "ozet": "Kod, belge ve arayüz metinlerinde Türkçe kalmış mı diye bakar. `demo/` içindeki harita dosyalarının uzantılarını taramaz.",
   "parcalar": []
  },
  "scripts/ci-runner.sh": {
   "kisa": "Mac'te CI makinesi",
   "ozet": "macOS CI işlerini kişisel bir Mac'te çalıştırmak için kurulmuş betik. Repo artık herkese açık olduğu için kullanılmıyor.",
   "parcalar": []
  },
  "scripts/install-host.sh": {
   "kisa": "Mac uygulamasını kurar",
   "ozet": "DeckHost'u derler, imzalar, noter onayından geçirir ve /Applications'a kurar.",
   "parcalar": []
  },
  "scripts/install-remote.sh": {
   "kisa": "iPad uygulamasını kurar",
   "ozet": "DeckRemote'u derleyip bağlı iPad'e veya iPhone'a kurar.",
   "parcalar": []
  },
  "scripts/release-host.sh": {
   "kisa": "Mac sürümü yayınlar",
   "ozet": "İmzalı .dmg hazırlar, GitHub Releases'e koyar ve Sparkle güncelleme akışını yeniler.",
   "parcalar": []
  },
  "scripts/setup.sh": {
   "kisa": "Tek komutla kurulum",
   "ozet": "DeckHost, Mixr, Claude Code ve iPad uygulamasını sırayla kuran betik. Tekrar çalıştırılabilir.",
   "parcalar": []
  },
  "scripts/testflight.sh": {
   "kisa": "TestFlight'a yükler",
   "ozet": "DeckRemote'u App Store imzasıyla derleyip App Store Connect'e yükler.",
   "parcalar": []
  }
 },
 "akislar": [
  {
   "ad": "Safari tuşuna dokunmak",
   "adimlar": [
    [
     "Apps/DeckRemote/DeckControls.swift#KeyPress",
     "Parmak 0,3 saniye dolmadan kalkar. Kısa dokunuş \"basıldı\" ve \"bırakıldı\" olarak çıkar.",
     "safari: down, up"
    ],
    [
     "Apps/DeckRemote/DeckRemoteApp.swift#RemoteController.press",
     "Bağlantı var ve izin kartı yok. Tık sesi çalar, tuş basılı sayılır.",
     "heldKeys = [\"safari\"]"
    ],
    [
     "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.press",
     "Olayı RemoteSession'a verir.",
     "controlID \"safari\", event down"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.press",
     "Ağa gidecek mesajı kurar. İçinde Safari'nin adresi veya eylemi yoktur.",
     "{\"type\":\"input\",\"id\":12,\"body\":{\"layoutRevision\":1,\"controlID\":\"safari\",\"kind\":\"key\",\"event\":\"down\",\"t\":…}}"
    ],
    [
     "Apps/DeckHost/HostServer.swift#ConnectionDriver.receive",
     "Mac metin mesajını alır ve karara gönderir.",
     "aynı JSON"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.receive",
     "Cihaz tanınıyor ve \"input\" türü serbest. Mesaj input'a geçer.",
     "accept"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.input",
     "Tuş var, yerleşim numarası güncel ve eylem çalıştırılabilir.",
     ".runAction(\"safari\", inputID: 12)"
    ],
    [
     "Apps/DeckHost/HostServer.swift#ConnectionDriver.run",
     "Tuşun eylemini Mac'teki config'den bulur.",
     "app.open com.apple.Safari"
    ],
    [
     "Apps/DeckHost/ActionRunner.swift#ActionRunner.run",
     "Tuş onay istemiyor, hemen yapılır.",
     "confirmOnMac = false"
    ],
    [
     "Apps/DeckHost/ActionRunner.swift#ActionRunner.openApp",
     "macOS'tan Safari'yi açmasını ister. Safari öne gelir.",
     "completion(true)"
    ]
   ]
  },
  {
   "ad": "Müzik sesini fader'la kısmak",
   "adimlar": [
    [
     "Apps/DeckRemote/DeckControls.swift#FaderView",
     "Parmak 300 noktalık fader'da yukarıdan 174. noktada. Değer 1 - 174/300 olur.",
     "0.42"
    ],
    [
     "Apps/DeckRemote/DeckRemoteApp.swift#RemoteController.fader",
     "Son mesajdan beri 1/30 saniye geçtiyse hemen, geçmediyse sırası gelince yollar.",
     "change, 0.42"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.fader",
     "Değer zaten 0 ile 1 arasında, olduğu gibi mesaja girer.",
     "{\"kind\":\"fader\",\"phase\":\"change\",\"value\":0.42,…}"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.input",
     "Bu fader için \"begin\" daha önce kabul edilmiş, \"change\" işlenir.",
     "dragging içinde"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.continuousInput",
     "Son saniyede 30'dan az değer gelmiş ve eylem sayı alıyor.",
     ".runInput(… 0.42)"
    ],
    [
     "Apps/DeckHost/ActionRunner.swift#ActionRunner.runInput",
     "Eylem mixr.app.volume, bu yüzden Mixr'a gider.",
     "appID com.apple.Music"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/Mixr.swift#MixrState.request",
     "Müzik ses çıkarıyor. Yeni değer fader'ın değeridir.",
     ".appSetVolume(\"com.apple.Music\", 0.42)"
    ],
    [
     "Apps/DeckHost/MixrClient.swift#MixrClient.send",
     "Satırı sokete yazar ve bilinen sesi hemen 0.42 yapar.",
     "{\"body\":{\"appID\":\"com.apple.Music\",\"volume\":0.42},\"id\":31,\"type\":\"app.setVolume\"}"
    ],
    [
     "Apps/DeckHost/HostServer.swift#HostServer.broadcastStates",
     "Mixr'ın durumu değiştiği için bağlı bütün iPad'ler güncellenir.",
     "statesChanged"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.statesChanged",
     "Yalnızca bu fader'ın değeri değişmiş.",
     "revision 58, value 0.42"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/State.swift#RemoteViewState.apply",
     "iPad 57'deydi, 58 sıradaki numara. Yama işlenir.",
     ".applied"
    ]
   ]
  },
  {
   "ad": "Claude'un \"npm test\" isteğini onaylamak",
   "adimlar": [
    [
     "Apps/DeckHost/ClaudePermissionServer.swift#ClaudePermissionServer.handleBuffer",
     "Claude Code'un kancası isteği yerel sokete yollar. Bağlantı yanıt gelene kadar açık kalır.",
     "tool_name Bash, command \"npm test\""
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/ClaudePermission.swift#ClaudePermissionRequest.parse",
     "Komut kısa ve düz metin, dosya değiştiren bir araç değil. iPad'den onaylanabilir.",
     "canAllow = true"
    ],
    [
     "Apps/DeckHost/HostServer.swift#HostServer.claudeRequest",
     "İzin verebilen bağlı bir iPad var.",
     "eligible = true"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/ClaudePermission.swift#ClaudePromptRegistry.open",
     "Dörtten az açık istek var. Tahmin edilemez bir numara verilir.",
     "32 karakterlik promptID, 60 saniye"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.showPrompt",
     "Kart bilgisi iPad'e gider.",
     "prompt.show, expiresIn 60"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/ClaudePermission.swift#PromptQueue.show",
     "iPad kartı açar. Allow düğmesi yarım saniye bekler.",
     "allowEnabledAt = şimdi + 0.5"
    ],
    [
     "Apps/DeckRemote/DeckRemoteApp.swift#RemoteController.answerPrompt",
     "Kullanıcı 3 saniye sonra Allow'a basar. Kart kapanır.",
     "allow = true"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.promptAnswer",
     "Bu istek bu iPad'e gösterilmişti ve süresi dolmadı.",
     ".promptAnswered(allow)"
    ],
    [
     "Apps/DeckHost/HostServer.swift#HostServer.finishClaudePrompt",
     "Bekleyen kancayı bulup yanıtlatır. Ardından sonucu günlüğe yazar ve öteki iPad'lerdeki kartı kapatır.",
     "result \"allow\""
    ],
    [
     "Apps/DeckHost/ClaudePermissionServer.swift#ClaudePermissionServer.reply",
     "Kancaya tek kelime yazılır. Claude Code komutu çalıştırır.",
     "allow"
    ]
   ]
  },
  {
   "ad": "Süresi dolmuş QR ile eşleşmek (reddedilir)",
   "adimlar": [
    [
     "Apps/DeckHost/DeckHostApp.swift#HostController.startPairing",
     "Daha önce başka bir iPad eşleşmiş. Kullanıcı ikinci cihaz için QR açar.",
     "saniye 0"
    ],
    [
     "Apps/DeckHost/HostServer.swift#HostServer.openPairing",
     "Davete yeni bir sır ve bitiş zamanı yazılır.",
     "bitiş: saniye 120"
    ],
    [
     "Apps/DeckRemote/DeckRemoteApp.swift#RemoteController.pair",
     "Kullanıcı kodu 125. saniyede okutur. iPad saat farkı için 30 saniye pay bıraktığından devam eder.",
     "125 < 120 + 30"
    ],
    [
     "Apps/DeckRemote/RemoteConnection.swift#RemoteConnection.leafMatches",
     "Mac'in parmak izi QR'dakiyle aynı, bağlantı kurulur.",
     "true"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.challenge",
     "Sırrın kanıtı ve imza yollanır, altı haneli kod ekrana gelir.",
     "pair.request"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.evaluatePairing",
     "Mac 120. saniyeden sonra pencereyi kaldırmıştı.",
     "pairing = nil → .closed"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.pairRequest",
     "Hata yollanır ve bağlantı kapanır. Hiçbir cihaz kaydedilmez.",
     "error pairing_closed"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/RemoteSession.swift#RemoteSession.hostError",
     "iPad nedeni alır ve yeniden denemez.",
     ".close(.pairingClosed)"
    ],
    [
     "Apps/DeckRemote/DeckRemoteApp.swift#RemoteController.handle",
     "Kullanıcı hata penceresini görür. Yeni kod için Mac'te yeniden başlatmalıdır.",
     "\"Pairing is off on the Mac, or the code expired.\""
    ]
   ]
  },
  {
   "ad": "Betik tuşuna basmak (çalışmaz)",
   "adimlar": [
    [
     "Apps/DeckHost/HostStore.swift#HostStore.loadConfig",
     "config.json'da elle yazılmış bir betik tuşu var. Dosya geçerli sayılır.",
     "{\"type\":\"script.shell\",\"command\":\"say merhaba\"}"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.isRunnable",
     "Betik eylemleri her zaman reddedilir.",
     "false"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostCore.controlStates",
     "Tuş iPad'e kapalı olarak gider ve soluk görünür.",
     "enabled = false"
    ],
    [
     "Apps/DeckRemote/DeckControls.swift#KeyPress",
     "Dokunuş yok sayılır, Mac'e mesaj çıkmaz.",
     "mesaj yok"
    ],
    [
     "Packages/DeckCore/Sources/DeckCore/HostSession.swift#HostConnection.input",
     "Yine de böyle bir mesaj gelirse Mac aynı denetimi yapar ve reddeder.",
     "error action_failed"
    ],
    [
     null,
     "Betiği çalıştıracak kod henüz yazılmadı.",
     "yok"
    ]
   ]
  }
 ],
 "gorevler": [
  {
   "baslik": "Kod haritası eklendi",
   "commit": "docs: add clickable code map in demo/ (#163)",
   "tarih": "2026-12-22",
   "once": "Kodu tanımak için dosyaları tek tek açmak gerekiyordu.",
   "sonra": "Dosyalar, gerçek çağrılar ve örnek akışlar tarayıcıda gezilebiliyor. Bir denetleyici haritanın kodla uyuştuğunu kontrol ediyor.",
   "dosyalar": [
    ["CLAUDE.md", 8, 0]
   ]
  },
  {
   "baslik": "Codex ve Antigravity ortak kodda birleşti",
   "commit": "refactor: share Codex and Antigravity hook, activity and setup code (#162)",
   "tarih": "2026-12-19",
   "once": "Antigravity, Codex kodunun kopyasıydı. Her düzeltme iki yerde yapılıyordu.",
   "sonra": "İkisi aynı kanca okuyucuyu, etkinlik takibini ve kurulum adımını kullanıyor. Görünen davranış değişmedi.",
   "dosyalar": [
    ["Apps/DeckHost/AntigravitySetup.swift", 0, 105],
    ["Apps/DeckHost/CodexSetup.swift", 75, 43],
    ["Apps/DeckHost/HostStore.swift", 4, 4],
    ["Apps/DeckHost/SetupAssistant.swift", 76, 144],
    ["Packages/DeckCore/Sources/DeckCore/AntigravityActivity.swift", 3, 78],
    ["Packages/DeckCore/Sources/DeckCore/AntigravityHooks.swift", 17, 108],
    ["Packages/DeckCore/Sources/DeckCore/AntigravityPage.swift", 6, 23],
    ["Packages/DeckCore/Sources/DeckCore/AntigravityTiles.swift", 6, 44],
    ["Packages/DeckCore/Sources/DeckCore/AntigravityUsage.swift", 3, 21],
    ["Packages/DeckCore/Sources/DeckCore/Codex.swift", 4, 3],
    ["Packages/DeckCore/Sources/DeckCore/CodexActivity.swift", 14, 10],
    ["Packages/DeckCore/Sources/DeckCore/CodexHooks.swift", 77, 39],
    ["Packages/DeckCore/Sources/DeckCore/CodexPage.swift", 33, 19],
    ["Packages/DeckCore/Sources/DeckCore/CodexTiles.swift", 31, 19],
    ["docs/security.md", 1, 1]
   ]
  },
  {
   "baslik": "Tekrar eden ve eskiyen dosyalar silindi",
   "commit": "chore: remove duplicate skills, retired scripts and stale docs (#161)",
   "tarih": "2026-12-19",
   "once": "SwiftUI becerileri iki kez duruyordu, kullanılmayan betikler ve eski belgeler vardı.",
   "sonra": "Tek kopya kaldı, üç eski betik silindi. Final Cut sayfasının eklenememesi hatası da düzeldi.",
   "dosyalar": [
    [".claude/agents/reviewer.md", 1, 1],
    [".claude/skills/onboard/SKILL.md", 1, 1],
    ["AGENTS.md", 2, 6],
    ["Apps/DeckHost/ClaudeUsageMonitor.swift", 3, 3],
    ["Apps/DeckHost/PageEditorView.swift", 1, 1],
    ["Apps/DeckHost/SetupAssistant.swift", 2, 2],
    ["CLAUDE.md", 3, 3],
    ["GEMINI.md", 1, 1],
    ["Packages/DeckCore/Sources/DeckCore/ClaudeSettings.swift", 3, 4],
    ["Packages/DeckCore/Sources/DeckCore/DefaultConfig.swift", 5, 5],
    ["Packages/DeckCore/Sources/DeckCore/LayoutMigration.swift", 11, 12],
    ["README.md", 6, 36],
    ["docs/config.md", 23, 66],
    ["docs/protocol.md", 3, 36],
    ["docs/release.md", 5, 16],
    ["docs/security.md", 10, 67],
    ["docs/setup-and-testing.md", 10, 15],
    ["scripts/claude-settings.py", 0, 214],
    ["scripts/default-layout.py", 0, 140],
    ["scripts/pano-layout.py", 0, 472],
    ["scripts/setup.sh", 27, 79]
   ]
  },
  {
   "baslik": "FL eklenti alanı ve EQ sayfası kaldırıldı",
   "commit": "refactor(fl): remove the FL Studio plug-in area and EQ page (#160)",
   "tarih": "2026-12-19",
   "once": "FL Studio sayfasında eklenti düğmeleri ve Pro-Q 4 eğrisi vardı.",
   "sonra": "Yalnızca mikser, taşıma çubuğu, kanal detayı ve Pad'ler kaldı.",
   "dosyalar": [
    ["Apps/DeckHost/HostServer.swift", 15, 52],
    ["Apps/DeckHost/MixrClient.swift", 0, 46],
    ["Apps/DeckRemote/DeckRemoteApp.swift", 1, 17],
    ["Apps/DeckRemote/FLEQBandInfo.swift", 0, 52],
    ["Apps/DeckRemote/FLEQCurveView.swift", 0, 483],
    ["Apps/DeckRemote/FLEQOverview.swift", 0, 67],
    ["Apps/DeckRemote/FLEQShapeIcon.swift", 0, 56],
    ["Apps/DeckRemote/FLEQView.swift", 0, 779],
    ["Apps/DeckRemote/FLMixerView.swift", 12, 59],
    ["Apps/DeckRemote/FLPluginView.swift", 0, 364],
    ["Apps/DeckRemote/PluginCompareBar.swift", 0, 98],
    ["Apps/DeckRemote/PluginHoldKey.swift", 0, 38],
    ["Apps/DeckRemote/PluginValueField.swift", 0, 187],
    ["CLAUDE.md", 1, 1],
    ["Packages/DeckCore/Sources/DeckCore/Dynamic.swift", 0, 7],
    ["Packages/DeckCore/Sources/DeckCore/DynamicPages.swift", 1, 20],
    ["Packages/DeckCore/Sources/DeckCore/FLEQCompare.swift", 0, 81],
    ["Packages/DeckCore/Sources/DeckCore/FLEQProQ4.swift", 0, 37],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioEQ.swift", 0, 690],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioFeedback.swift", 0, 27],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioMixer.swift", 3, 327],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioPlugin.swift", 0, 399],
    ["Packages/DeckCore/Sources/DeckCore/HostSession.swift", 2, 57],
    ["Packages/DeckCore/Sources/DeckCore/Mixr.swift", 2, 25],
    ["Packages/DeckCore/Sources/DeckCore/PluginCompare.swift", 0, 160],
    ["Packages/DeckCore/Sources/DeckCore/State.swift", 1, 2],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLEQDynamicsTests.swift", 0, 101],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLEQGlobalsScriptTests.swift", 0, 150],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLEQSoloTests.swift", 0, 127],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLEQSpectrumHoldTests.swift", 0, 126],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLEQTemplateTests.swift", 0, 60],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioEQScriptTests.swift", 0, 159],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioEQTests.swift", 0, 217],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioMixerTests.swift", 2, 3],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioPadsTests.swift", 0, 1],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioPluginScriptTests.swift", 0, 166],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioPluginTests.swift", 0, 193],
    ["Packages/DeckCore/Tests/DeckCoreTests/PluginCompareTests.swift", 0, 123],
    ["docs/config.md", 1, 1],
    ["docs/integrations-design.md", 3, 29],
    ["docs/protocol.md", 5, 50],
    ["docs/security.md", 9, 23]
   ]
  },
  {
   "baslik": "EQ sayfasına karşılaştırma çubuğu geldi",
   "commit": "feat(fl): compare bar and value fields on the EQ page (#143)",
   "tarih": "2026-12-18",
   "once": "EQ ayarını eski haliyle karşılaştırmanın yolu yoktu.",
   "sonra": "Özgün sesi dinleme, A/B ve geri alma eklendi. Bu sayfa daha sonra kaldırıldı.",
   "dosyalar": [
    ["Apps/DeckRemote/DeckRemoteApp.swift", 10, 1],
    ["Apps/DeckRemote/FLEQBandInfo.swift", 17, 1],
    ["Apps/DeckRemote/FLEQCurveView.swift", 268, 17],
    ["Apps/DeckRemote/FLEQOverview.swift", 67, 0],
    ["Apps/DeckRemote/FLEQView.swift", 559, 191],
    ["Apps/DeckRemote/FLMixerView.swift", 20, 3],
    ["Apps/DeckRemote/FLPluginView.swift", 5, 2],
    ["Apps/DeckRemote/PluginCompareBar.swift", 98, 0],
    ["Apps/DeckRemote/PluginHoldKey.swift", 38, 0],
    ["Apps/DeckRemote/PluginValueField.swift", 187, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLEQCompare.swift", 81, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLEQProQ4.swift", 2, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioEQ.swift", 39, 15],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioMixer.swift", 5, 1],
    ["Packages/DeckCore/Sources/DeckCore/PluginCompare.swift", 160, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLEQDynamicsTests.swift", 101, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioMixerTests.swift", 1, 1],
    ["Packages/DeckCore/Tests/DeckCoreTests/PluginCompareTests.swift", 123, 0],
    ["docs/integrations-design.md", 4, 0],
    ["docs/protocol.md", 16, 7],
    ["docs/security.md", 1, 1]
   ]
  },
  {
   "baslik": "EQ sayfasına solo ve bypass geldi",
   "commit": "feat(fl): solo, bypass, gain scale and output on the EQ page (#142)",
   "tarih": "2026-12-18",
   "once": "Solo, bypass ve çıkış seviyesi için bilgisayara dönmek gerekiyordu.",
   "sonra": "Hepsi iPad'den değiştirilebildi. Bu sayfa daha sonra kaldırıldı.",
   "dosyalar": [
    ["Apps/DeckRemote/FLEQBandInfo.swift", 4, 1],
    ["Apps/DeckRemote/FLEQView.swift", 111, 5],
    ["Packages/DeckCore/Sources/DeckCore/DynamicPages.swift", 2, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLEQProQ4.swift", 2, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioEQ.swift", 145, 26],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioFeedback.swift", 1, 1],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioMixer.swift", 25, 8],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioPlugin.swift", 13, 4],
    ["Packages/DeckCore/Sources/DeckCore/HostSession.swift", 16, 4],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLEQGlobalsScriptTests.swift", 150, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLEQSoloTests.swift", 127, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioMixerTests.swift", 1, 1],
    ["docs/protocol.md", 14, 8],
    ["docs/security.md", 3, 1]
   ]
  },
  {
   "baslik": "README'ye Antigravity sayfası yazıldı",
   "commit": "docs: describe Antigravity page in README (#150)",
   "tarih": "2026-12-18",
   "once": "README sayfadan söz etmiyordu.",
   "sonra": "Sayfanın ne gösterdiği README'de anlatılıyor.",
   "dosyalar": [
    ["README.md", 6, 1]
   ]
  },
  {
   "baslik": "Deneme kılavuzuna Antigravity eklendi",
   "commit": "docs: include Antigravity sessions in setup and testing guide (#149)",
   "tarih": "2026-12-17",
   "once": "Kılavuz yalnızca Claude ve Codex oturumlarını anlatıyordu.",
   "sonra": "Uyarı sayısı ve sayfa geçişi adımları Antigravity'yi de kapsıyor.",
   "dosyalar": [
    ["docs/setup-and-testing.md", 2, 2]
   ]
  },
  {
   "baslik": "README'de Home ve AI sekmeleri güncellendi",
   "commit": "docs(readme): mention Antigravity in the Home and AI tabs (#146)",
   "tarih": "2026-12-17",
   "once": "İki sekmenin tarifinde Antigravity yoktu.",
   "sonra": "Tarif, Antigravity oturumlarını ve sayfasını da anlatıyor.",
   "dosyalar": [
    ["README.md", 2, 2]
   ]
  },
  {
   "baslik": "FL Studio'ya Pad'ler geldi",
   "commit": "feat(fl): Pads area on the FL Studio page (#144)",
   "tarih": "2026-12-17",
   "once": "iPad'den FL Studio kanalları çalınamıyordu.",
   "sonra": "On altı pad'lik dört takım var. Nota parmak kalkınca veya bağlantı kopunca bitiyor.",
   "dosyalar": [
    ["Apps/DeckHost/HostServer.swift", 8, 0],
    ["Apps/DeckRemote/DeckRemoteApp.swift", 4, 3],
    ["Apps/DeckRemote/FLMixerView.swift", 37, 11],
    ["Apps/DeckRemote/FLPadView.swift", 148, 0],
    ["Apps/DeckRemote/RemoteConnection.swift", 2, 2],
    ["Packages/DeckCore/Sources/DeckCore/Dynamic.swift", 12, 0],
    ["Packages/DeckCore/Sources/DeckCore/DynamicPages.swift", 7, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioFeedback.swift", 10, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioMixer.swift", 94, 2],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioPads.swift", 188, 0],
    ["Packages/DeckCore/Sources/DeckCore/HostSession.swift", 39, 2],
    ["Packages/DeckCore/Sources/DeckCore/Input.swift", 13, 3],
    ["Packages/DeckCore/Sources/DeckCore/RemoteSession.swift", 5, 2],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioMixerTests.swift", 3, 2],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioPadsTests.swift", 234, 0],
    ["docs/config.md", 6, 0],
    ["docs/integrations-design.md", 2, 2],
    ["docs/protocol.md", 19, 0],
    ["docs/security.md", 9, 3]
   ]
  },
  {
   "baslik": "EQ eğrisine canlı spektrum geldi",
   "commit": "feat(fl): live spectrum on the Pro-Q curve via Mixr (#141)",
   "tarih": "2026-12-16",
   "once": "Eğri sesin kendisini göstermiyordu.",
   "sonra": "Sesin 48 seviyesi Mixr'dan alınıp eğrinin arkasına çizildi. Bu özellik daha sonra kaldırıldı.",
   "dosyalar": [
    ["Apps/DeckHost/HostServer.swift", 32, 13],
    ["Apps/DeckHost/MixrClient.swift", 46, 0],
    ["Apps/DeckRemote/DeckRemoteApp.swift", 7, 0],
    ["Apps/DeckRemote/FLEQCurveView.swift", 19, 0],
    ["Apps/DeckRemote/FLEQView.swift", 23, 1],
    ["Apps/DeckRemote/FLMixerView.swift", 2, 1],
    ["Apps/DeckRemote/FLPluginView.swift", 3, 1],
    ["Packages/DeckCore/Sources/DeckCore/DynamicPages.swift", 3, 1],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioEQ.swift", 48, 2],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioFeedback.swift", 5, 1],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioPlugin.swift", 2, 2],
    ["Packages/DeckCore/Sources/DeckCore/HostSession.swift", 18, 0],
    ["Packages/DeckCore/Sources/DeckCore/Mixr.swift", 25, 2],
    ["Packages/DeckCore/Sources/DeckCore/State.swift", 2, 1],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLEQSpectrumHoldTests.swift", 126, 0],
    ["docs/protocol.md", 20, 0],
    ["docs/security.md", 9, 0]
   ]
  },
  {
   "baslik": "EQ sayfası ortak parçalara ayrıldı",
   "commit": "refactor(fl): share the EQ page; Pro-Q's own parts in its template (#140)",
   "tarih": "2026-12-16",
   "once": "Pro-Q'ya özel kurallar genel EQ kodunun içindeydi.",
   "sonra": "Pro-Q'ya özel olanlar kendi şablonuna taşındı. Davranış değişmedi, sayfa daha sonra kaldırıldı.",
   "dosyalar": [
    ["Apps/DeckRemote/FLEQBandInfo.swift", 2, 5],
    ["Apps/DeckRemote/FLEQView.swift", 7, 7],
    ["Apps/DeckRemote/FLPluginView.swift", 1, 1],
    ["Packages/DeckCore/Sources/DeckCore/FLEQProQ4.swift", 33, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioEQ.swift", 46, 32],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLEQTemplateTests.swift", 60, 0],
    ["docs/integrations-design.md", 22, 0]
   ]
  },
  {
   "baslik": "Pro-Q 4 eğri sayfası eklendi",
   "commit": "feat(fl): Pro-Q 4 EQ curve page on the iPad and iPhone (#139)",
   "tarih": "2026-12-16",
   "once": "EQ bantları iPad'den görülemiyordu.",
   "sonra": "Eğri iPad'de çizildi ve bantlar sürüklenebildi. Bu sayfa daha sonra kaldırıldı.",
   "dosyalar": [
    ["Apps/DeckRemote/FLEQBandInfo.swift", 36, 0],
    ["Apps/DeckRemote/FLEQCurveView.swift", 213, 0],
    ["Apps/DeckRemote/FLEQShapeIcon.swift", 56, 0],
    ["Apps/DeckRemote/FLEQView.swift", 283, 0],
    ["Apps/DeckRemote/FLPluginView.swift", 21, 0],
    ["Packages/DeckCore/Sources/DeckCore/DynamicPages.swift", 2, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioEQ.swift", 487, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioFeedback.swift", 7, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioMixer.swift", 110, 8],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioPlugin.swift", 18, 0],
    ["Packages/DeckCore/Sources/DeckCore/HostSession.swift", 9, 1],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioEQScriptTests.swift", 159, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioEQTests.swift", 217, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioMixerTests.swift", 1, 1],
    ["docs/protocol.md", 13, 0],
    ["docs/security.md", 6, 3]
   ]
  },
  {
   "baslik": "FL eklenti düğmeleri eklendi",
   "commit": "feat(fl): control plug-in parameters from the iPad (#138)",
   "tarih": "2026-12-16",
   "once": "iPad yalnızca FL mikserini yönetiyordu.",
   "sonra": "Eklenti başına sekiz düğme öğretilebildi. Bu alan daha sonra kaldırıldı.",
   "dosyalar": [
    ["Apps/DeckHost/HostServer.swift", 20, 0],
    ["Apps/DeckRemote/FLMixerView.swift", 44, 11],
    ["Apps/DeckRemote/FLPluginView.swift", 338, 0],
    ["CLAUDE.md", 1, 1],
    ["Packages/DeckCore/Sources/DeckCore/Dynamic.swift", 7, 0],
    ["Packages/DeckCore/Sources/DeckCore/DynamicPages.swift", 15, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioFeedback.swift", 16, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioMixer.swift", 211, 1],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioPlugin.swift", 372, 0],
    ["Packages/DeckCore/Sources/DeckCore/HostSession.swift", 18, 1],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioMixerTests.swift", 3, 2],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioPluginScriptTests.swift", 166, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/FLStudioPluginTests.swift", 193, 0],
    ["docs/integrations-design.md", 1, 1],
    ["docs/protocol.md", 9, 0],
    ["docs/security.md", 8, 3]
   ]
  },
  {
   "baslik": "Kanca testleri canlı uygulamadan ayrıldı",
   "commit": "test(deckcore): stub curl in hook script tests (#137)",
   "tarih": "2026-12-14",
   "once": "Testler, Mac'te çalışan DeckHost'a gerçek istek yollayabiliyordu.",
   "sonra": "Testler sahte bir curl kullanıyor, dışarıya istek çıkmıyor.",
   "dosyalar": [
    ["Packages/DeckCore/Tests/DeckCoreTests/AntigravityPageTests.swift", 16, 2],
    ["Packages/DeckCore/Tests/DeckCoreTests/CodexPageTests.swift", 8, 1]
   ]
  },
  {
   "baslik": "Final Cut Pro sayfası geldi",
   "commit": "feat: add Final Cut Pro jog and editing controls (#127)",
   "tarih": "2026-12-14",
   "once": "Final Cut için hazır sayfa yoktu.",
   "sonra": "Kesme tuşları ve kare kare gezinme şeridi var. Kısayollar yalnızca Final Cut öndeyken gidiyor.",
   "dosyalar": [
    ["Apps/DeckHost/ActionRunner.swift", 13, 3],
    ["Apps/DeckHost/PageEditorView.swift", 1, 0],
    ["Apps/DeckRemote/DeckRemoteApp.swift", 20, 4],
    ["Apps/DeckRemote/FinalCutView.swift", 1022, 0],
    ["CLAUDE.md", 2, 0],
    ["Packages/DeckCore/Sources/DeckCore/Dynamic.swift", 12, 2],
    ["Packages/DeckCore/Sources/DeckCore/DynamicPages.swift", 3, 0],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioMixer.swift", 3, 0],
    ["Packages/DeckCore/Sources/DeckCore/FinalCut.swift", 337, 0],
    ["Packages/DeckCore/Sources/DeckCore/HostSession.swift", 4, 0],
    ["Packages/DeckCore/Sources/DeckCore/PageEditing.swift", 4, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/FinalCutShuttleDownshiftTests.swift", 26, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/FinalCutStripAndShuttleTests.swift", 109, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/FinalCutTests.swift", 77, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/FinalCutWorkflowTests.swift", 30, 0],
    ["docs/config.md", 19, 0],
    ["docs/protocol.md", 13, 0],
    ["docs/security.md", 9, 0]
   ]
  },
  {
   "baslik": "Ajan kuralları ve SwiftUI becerileri eklendi",
   "commit": "chore: add agent workflow rules and SwiftUI skills (#136)",
   "tarih": "2026-12-14",
   "once": "Projede çalışan ajanların ortak bir düzeni yoktu.",
   "sonra": "AGENTS.md'de ortak çalışma kuralları, repoda iki SwiftUI becerisi var.",
   "dosyalar": [
    [".agents/agents/hydrogen-worker.md", 30, 0],
    [".agents/skills/bitir/SKILL.md", 37, 0],
    [".agents/skills/deckos-workflow/SKILL.md", 50, 0],
    [".agents/skills/devir/SKILL.md", 30, 0],
    [".claude/settings.json", 4, 0],
    [".claude/skills/ponytail/SKILL.md", 52, 0],
    [".gitignore", 1, 0],
    ["AGENTS.md", 27, 0],
    ["CLAUDE.md", 3, 0],
    ["GEMINI.md", 7, 0],
    ["scripts/check-english.py", 1, 1]
   ]
  },
  {
   "baslik": "AI sekmesi hızlandı, Codex sayfası geri geliyor",
   "commit": "fix(ai): optimize AI tab switch and auto-recover Codex page (#133)",
   "tarih": "2026-12-13",
   "once": "Codex sayfası config'de yoksa kendiliğinden gelmiyordu.",
   "sonra": "Codex kuruluysa sayfa ekleniyor. Kullanıcı sildiyse bu hatırlanıyor.",
   "dosyalar": [
    ["Apps/DeckHost/CodexSetup.swift", 12, 4],
    ["Apps/DeckHost/DeckHostApp.swift", 42, 0],
    ["Apps/DeckHost/HostStore.swift", 75, 25],
    ["Apps/DeckHost/PageEditorView.swift", 5, 0],
    ["Apps/DeckHost/SetupAssistant.swift", 16, 4],
    ["Apps/DeckRemote/DeckRemoteApp.swift", 57, 52],
    ["Packages/DeckCore/Sources/DeckCore/AntigravityPage.swift", 27, 4],
    ["Packages/DeckCore/Sources/DeckCore/Codex.swift", 4, 0],
    ["Packages/DeckCore/Sources/DeckCore/CodexPage.swift", 71, 3],
    ["Packages/DeckCore/Sources/DeckCore/FLStudioMixer.swift", 6, 0],
    ["Packages/DeckCore/Sources/DeckCore/PageEditing.swift", 12, 0],
    ["Packages/DeckCore/Sources/DeckCore/PageTabs.swift", 3, 3],
    ["Packages/DeckCore/Tests/DeckCoreTests/AntigravityPageTests.swift", 36, 0],
    ["Packages/DeckCore/Tests/DeckCoreTests/CodexPageTests.swift", 44, 0],
    ["docs/config.md", 29, 24],
    ["docs/security.md", 5, 3]
   ]
  },
  {
   "baslik": "Üst çubuk yeniden dokunulabilir oldu",
   "commit": "fix(remote): keep iPad DeckTopBar tappable above NowPlayingCard (#135)",
   "tarih": "2026-12-13",
   "once": "Şarkı kapağının görünmeyen taşan kısmı, üst çubuğa giden dokunuşları yutuyordu.",
   "sonra": "Kapak dokunuş almıyor, üst çubuk hep çalışıyor.",
   "dosyalar": [
    ["Apps/DeckRemote/DeckRemoteApp.swift", 2, 0],
    ["Apps/DeckRemote/NowPlayingCard.swift", 5, 0]
   ]
  },
  {
   "baslik": "Antigravity'ye kullanım halkaları geldi",
   "commit": "feat(antigravity): replace token rate with usage rings (#134)",
   "tarih": "2026-12-13",
   "once": "Sayfada token hızı kutusu vardı.",
   "sonra": "Yerine hesabın limitlerini gösteren halkalar geldi. Bunun için ek kurulum gerekmiyor.",
   "dosyalar": [
    ["Apps/DeckHost/AntigravityUsageMonitor.swift", 179, 0],
    ["Apps/DeckHost/DeckHostApp.swift", 3, 0],
    ["Apps/DeckHost/HostServer.swift", 14, 1],
    ["Apps/DeckHost/HostStore.swift", 17, 0],
    ["Apps/DeckHost/PageEditorView.swift", 2, 1],
    ["Apps/DeckHost/SetupAssistant.swift", 2, 2],
    ["Packages/DeckCore/Sources/DeckCore/AntigravityPage.swift", 37, 4],
    ["Packages/DeckCore/Sources/DeckCore/AntigravityTiles.swift", 48, 3],
    ["Packages/DeckCore/Sources/DeckCore/AntigravityUsage.swift", 193, 0],
    ["Packages/DeckCore/Sources/DeckCore/Dashboard.swift", 10, 0],
    ["Packages/DeckCore/Sources/DeckCore/NewLayout.swift", 2, 1],
    ["Packages/DeckCore/Sources/DeckCore/State.swift", 4, 3],
    ["Packages/DeckCore/Tests/DeckCoreTests/AntigravityPageTests.swift", 120, 0],
    ["docs/config.md", 4, 4],
    ["docs/protocol.md", 6, 3],
    ["docs/security.md", 21, 5]
   ]
  },
  {
   "baslik": "Antigravity token sayıları düzeldi",
   "commit": "fix(antigravity): read token counts from transcript on PostInvocation (#132)",
   "tarih": "2026-12-13",
   "once": "Kanca verisinde token sayısı olmayınca hiçbir şey okunmuyordu.",
   "sonra": "Sayılar gerekirse oturum kaydının son satırından okunuyor.",
   "dosyalar": [
    ["Packages/DeckCore/Sources/DeckCore/AntigravityHooks.swift", 46, 9],
    ["Packages/DeckCore/Tests/DeckCoreTests/AntigravityPageTests.swift", 66, 4],
    ["docs/security.md", 8, 4]
   ]
  }
 ]
};
