# deckOS yapılandırma dosyası

Tuşların Mac'te ne yaptığı yalnızca bu dosyada tanımlanır (security.md K2). iPad bu dosyayı hiç
görmez; host ondan yalnızca yerleşimi ve tuş durumlarını gönderir (protocol.md 7.1, security.md K1).

- Yer: `~/Library/Application Support/deckOS/config.json` (dosya `0600`, klasör `0700`,
  security.md 6).
- İlk açılışta örnek bir yerleşim yazılır. Dosya yoksa yeniden yazılır; silmek örneği geri getirir.
- Düzenleme: menü çubuğunda deckOS → "Yapılandırmayı aç…" (JSON için varsayılan
  düzenleyicide açar, yoksa Finder'da gösterir; TextEdit kullanırsan akıllı tırnakları kapat,
  yoksa JSON bozulur). Kaydettikten
  sonra "Yeniden yükle" (⌘R). Bağlı iPad yeni yerleşimi hemen alır.
- Dosya okunamaz (izin yok, dosya yerine klasör) ya da geçersizse dosyaya dokunulmaz, menüde
  nedeni yazar ve çalışan yapılandırma korunur (açılışta ise örnek yerleşim yalnızca bellekte
  kullanılır). Örnek yalnızca dosya hiç yokken yazılır.
- Görsel düzenleyici sonraki aşamalarda gelecek.

## Biçim

```json
{
  "schemaVersion": 1,
  "pages": [ { "pageID": "main", "title": "Ana", "controls": [
    { "controlID": "safari", "kind": "key", "col": 0, "row": 0, "title": "Safari",
      "action": { "type": "app.open", "bundleID": "com.apple.Safari" } }
  ] } ],
  "settings": { "allowScripts": false, "allowVPN": false }
}
```

| Alan | Anlam |
|---|---|
| `controlID` | Benzersiz kimlik (her sayfada değil, dosyanın tamamında). |
| `kind` | `key`; Mixr ses eylemleri için `fader` ve `rotary` de (aşağıda). |
| `col`, `row` | Izgara 5 sütun × 3 satır; `col` 0...4, `row` 0...2. `colSpan`/`rowSpan` isteğe bağlı. |
| `title` | Tuşta görünen yazı. |
| `action` | Aşağıdaki eylemlerden biri. Yoksa tuş boş ve devre dışıdır. |
| `enabled` | İsteğe bağlı, varsayılan `true`. |
| `vpn` | İsteğe bağlı, yalnızca `push` kutucuğunda: `"hide"` ise VPN'den bağlı iPad yalnızca başlığı ve "Gizli" yazısını görür (security.md 5.11). |
| `confirmOnMac` | İsteğe bağlı. `true` ise eylem Mac'te "Çalıştır" denince çalışır (K8). Yazılmazsa geri alınamayan sistem eylemlerinde `true`, diğerlerinde `false`. Yalnızca `key`: fader ya da döner kontrolde `true` ise yapılandırma geçersiz olur (her değer için Mac'te soru açılmaz). |

`pages` birden çok sayfa tutabilir; iPad önce ilk sayfayı gösterir. Sayfalar arasında sayfa
tuşlarıyla geçilir (aşağıda). Her sayfa aynı 5 × 3 ızgarayı kullanır.

### Ayarlar (`settings`)

| Alan | Varsayılan | Anlam |
|---|---|---|
| `allowScripts` | `false` | Kabuk ve AppleScript eylemlerine izin ver (K4). Betikler henüz çalışmıyor. |
| `allowVPN` | `false` | VPN üzerinden erişime izin ver (security.md 9). Menüdeki anahtar bu alanı yazar. |
| `allowScriptsOverVPN` | `false` | Uzaktan (VPN) bağlantılarda betik çalıştır (security.md 9). Yalnızca dosyadan açılır. |
| `claudeReplies` | `false` | iPad'den Claude'a sabit cevap (`claude.reply`, security.md 5.16). Menüdeki anahtar bu alanı yazar. |
| `claudeApprovals` | `false` | Claude Code izin sorularını iPad'e gönder (security.md 5.5). Menüdeki anahtar bu alanı yazar. Hangi iPad'in cevaplayabileceği cihaz başına, menüden seçilir. |
| `obsPort` | `4455` | OBS WebSocket portu, 1024-65535 (yalnızca `127.0.0.1`, security.md 5.12). İçe aktarmada korunur. |
| `idleHomeMinutes` | `5` | Bu kadar dakika dokunulmayan iPad ilk sayfaya döner. `0` kapatır, en fazla 240. Bir otomatik sayfa kuralı geçerliyken dönülmez. |

İçe aktarılan bir yapılandırmada `allowScripts`, `allowVPN`, `allowScriptsOverVPN` ve `claudeApprovals` her zaman kapalı gelir (K4).

## Sayfalar (Aşama 5)

```json
{ "controlID": "medya", "kind": "key", "col": 0, "row": 2, "title": "Medya ›",
  "action": { "type": "page", "pageID": "media" } },
{ "controlID": "geri", "kind": "key", "col": 0, "row": 0, "title": "‹ Geri",
  "action": { "type": "page", "back": true } },
{ "controlID": "sonraki-sayfa", "kind": "key", "col": 4, "row": 0, "title": "›",
  "action": { "type": "page", "direction": "next" } }
```

| `action` | Ne yapar |
|---|---|
| `{ "type": "page", "pageID": "…" }` | O sayfaya gider. `pageID` dosyada olmalı. |
| `{ "type": "page", "back": true }` | Bir önceki sayfaya döner; geçmiş yoksa ilk sayfaya. |
| `{ "type": "page", "direction": "next" }` / `"previous"` | Dosyadaki sıraya göre sonraki / önceki sayfa; uçlarda başa ya da sona sarar. |

- Sayfa tuşu yalnızca o iPad'in görünümünü değiştirir; Mac'te bir şey çalışmaz (protocol.md 7.3,
  security.md 5). İki iPad farklı sayfalarda olabilir.
- iPad üstte sayfa adını ve her sayfa için bir nokta gösterir. iPad'de sola/sağa kaydırmak ya da
  bir noktaya dokunmak dosyadaki sırayla sonraki/önceki ya da o sayfaya geçer (uçlarda sarmaz;
  protocol.md 7.3). Menü sayfalarına kaydırılamaz; menüdeyken kaydırma ve nokta dokunuşu yok sayılır (çıkış "‹ Geri").
- Yapılandırma yeniden yüklenince iPad aynı sayfada kalır; sayfa silindiyse ilk sayfaya döner.

### Otomatik sayfa (`autoPages`)

Mac'te bir şey olunca iPad'i bir sayfaya götüren kurallar. Kurallar yalnızca bu dosyadadır;
iPad yalnızca kaydırma ve sayfa noktalarıyla sayfa isteyebilir (protocol.md 7.3, K1).

Kuralları elle yazmak gerekmez: Mac panelinde **Otomatik sayfalar → Düzenle…** penceresi kural
ekler, siler, sırasını değiştirir ve `settings.idleHomeMinutes`'ı seçer. Her değişiklik dosyaya
hemen yazılır ve yeniden yüklemeden geçerli olur. Menü anahtarlarında olduğu gibi dosya düzenli
biçimde yeniden yazılır: bilinmeyen alanlar ve okunurken atlanan bozuk kurallar düşer; yüklenemeyen
dosyaya ya da elle değiştirilip yeniden yüklenmemiş kurallara yazılmaz (önce Yeniden yükle). Pencere aynı koşul için ikinci kuralı (yalnızca ilki çalışırdı),
dosyada olmayan sayfayı ve paket kimliği gibi görünmeyen `app`'i reddeder. `app.front` için çalışan
uygulamalardan seçilir ya da paket kimliği yazılır; dosyaya yalnızca paket kimliği gider.

```json
"autoPages": [
  { "when": "claude.waiting", "page": "claude" },
  { "when": "app.front", "app": "us.zoom.xos", "page": "toplanti" },
  { "when": "media.playing", "page": "muzik" }
]
```

| `when` | Ne zaman geçerli |
|---|---|
| `claude.waiting` | Bir Claude Code oturumu seni bekliyor (oturum listesi hook'ları, Pano) ya da açık bir izin sorusu var |
| `media.playing` | Müzik ya da Spotify çalıyor (Şimdi Çalıyor kartının verisi) |
| `app.front` | `app` alanındaki paket kimliğine sahip uygulama Mac'te öndeki uygulama |

- Sıra önemlidir: aynı anda birden fazla kural geçerliyse listedeki ilki kazanır. Dosyada olmayan
  sayfaya giden, `when`'i bilinmeyen ya da `app.front` olup `app`'i olmayan kural yok sayılır; en
  fazla 16 kural okunur.
- Kural geçerli olunca her bağlı iPad o sayfaya gider; son 15 saniyede dokunulan iPad beklenir,
  parmağın altında sayfa değişmez. Kural bitince iPad hâlâ o sayfadaysa önceki sayfasına döner;
  sen başka sayfaya geçtiysen yerinde kalır.
- `claude.waiting` ve `media.playing` için ilgili veri kaynağı açık olmalı (Claude köprüsü kurulu,
  Şimdi Çalıyor kutucuğu var).
- iPad ayrıca 22:00-07:00 arasında 2 dakika dokunulmayınca karartılmış bir gece saati gösterir;
  dokununca kalkar. Şarjdayken ve Mac'e bağlıyken iPad ekranı kapanmaz.

## Dinamik sayfalar (Aşama 6)

Kontrollerini Mac'in o anki durumundan deckOS'un ürettiği sayfalar. `controls` yazılmaz:

```json
{ "pageID": "apps", "title": "Uygulamalar", "dynamic": "apps" },
{ "pageID": "audio", "title": "Ses", "dynamic": "audio" }
```

Bu sayfalara normal sayfa tuşlarıyla gidilir (ör. `{ "type": "page", "pageID": "apps" }`);
her dinamik sayfada sağ altta "‹ Geri" tuşu kendiliğinden vardır.

**Uygulamalar (`apps`)**: Dock'ta görünen her açık uygulama bir tuştur (en fazla 13; fazlası
için "Daha ›"). Tuşa basınca menü açılır:

| Tuş | Ne yapar |
|---|---|
| Öne getir | Uygulamayı öne getirir (gizliyse gösterir). |
| → ekran adı | Uygulamanın pencerelerini o ekrana taşır ve öne getirir. Bağlı olmayan ekran görünmez; Mac'in kendi ekranı "Mac ekranı" yazar. Erişilebilirlik izni gerekir. |
| Kapat | Normal çıkış: uygulama kaydedilmemiş iş varsa kendisi sorar. Finder'da devre dışı. |
| ‹ Geri | Uygulama listesine döner. |

Menü, basıldığı anda tuşta olan uygulamaya bağlıdır; liste o sırada değişse de başka bir
uygulamayı kapatmaz (security.md 5.1).

**Ses (`audio`)**: Mixr'ın bildirdiği, ses çalan her uygulama bir sütundur (en fazla 4; fazlası
için "Daha ›"). Sütunda fader (uygulama sesi), sessiz tuşu ve çıkış tuşu vardır. Çıkış tuşu bir
menü açar: "Sistem çıkışı" ya da bağlı ses cihazlarından biri seçilir (seçili olan "Seçili"
rozeti taşır). Müzik ve Spotify için menüde "Oynat/Duraklat" da vardır (ilk kullanımda macOS
Otomasyon izni sorar). Sağdaki sütun sistem çıkışının sesi ve "‹ Geri"dir.

- Çalmayı durduran uygulama, Mac'te açık kaldıkça "Çalmıyor" olarak yerinde kalır. Müzik ve
  Spotify açıkken hiç çalmasalar da görünür (oynat tuşu için).
- Tarayıcı ve GeForce NOW için oynat/duraklat yoktur (güvenilir bir genel yol yok); sesi ve
  sessizi kullan.
- Mixr kapalıyken sütunlar "Mixr kapalı" yazar.

## Pano kutucukları

Bir `key`'e `show` eklenirse tuş, Mac'teki veriyi gösteren bir kutucuk olur (protocol.md 7.6).
`colSpan: 2` ile iki hücre genişlikte durabilir. `title` yazılmazsa varsayılan başlık kullanılır.
`action` isteğe bağlıdır; yoksa kutucuk yalnızca gösterir.

```json
{ "pageID": "pano", "title": "Pano", "controls": [
  { "controlID": "claude5", "kind": "key", "col": 0, "row": 0, "colSpan": 2, "show": "claude.fiveHour" },
  { "controlID": "claudeWeek", "kind": "key", "col": 2, "row": 0, "show": "claude.sevenDay" },
  { "controlID": "claudeSessions", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "show": "claude.sessions" },
  { "controlID": "deckos", "kind": "key", "col": 4, "row": 2, "show": "deckos.connection" },
  { "controlID": "panoGeri", "kind": "key", "col": 0, "row": 2, "title": "‹ Geri", "action": { "type": "page", "back": true } }
] }
```

| `show` | Gösterir |
|---|---|
| `claude.fiveHour` | Claude 5 saatlik kullanım limitinin yüzde kaçı kullanıldı, ne zaman sıfırlanır; bu hızla ne zaman dolar (tempo çentiği, protocol.md 7.6) |
| `claude.sevenDay` | Haftalık limit, aynı biçimde. Bu iki kutucuk (ya da `claude.offMac`) varken DeckHost 10 dakikada bir `claude -p /usage` çalıştırır, böylece Mac'te oturum yokken de güncel kalır (security.md 5.17) |
| `claude.offMac` | Mac dışı Claude kullanımı (bulut oturumları, claude.ai) tahmini: bugün kaç dolar ve token, 5 saatlik limitin yüzde kaçı. Mac'teki oturumların yüzde başına harcamasıyla kalibre olur; ilk Mac oturumuna kadar yalnızca yüzde gösterir |
| `codex.fiveHour`, `codex.sevenDay` | Codex'in 5 saatlik ve haftalık kullanım limiti, Claude'unkilerle aynı biçimde (tempo dahil). Mac'te Codex CLI kurulu ve ChatGPT ile giriş yapılmış olmalı; DeckHost `codex app-server`'ı yalnızca bu kutucuk varken çalıştırır (security.md 5.15) |
| `claude.sessions` | Mac'te son 10 dakikada çalışan Claude Code oturumu sayısı, model, bağlam doluluğu, tahmini maliyet (liste fiyatıyla, gerçek fatura değil) |
| `deckos.connection` | Bu iPad'in bağlantısı (yerel ağ ya da VPN) ve eşleşmiş cihaz sayısı |
| `claude.sessionList` | Claude Code oturumları: hangisi seni bekliyor (kırmızı), hangisi çalışıyor, hangisi boşta; proje klasör adı ve süre. Kutucuk 2 satır yükseklikte (`rowSpan`) ya da geniş olursa daha çok satır sığar |
| `media.nowPlaying` | Şimdi Çalıyor kartı: Müzik ya da Spotify'da çalan şarkı, kapak, ilerleme; geri, oynat/duraklat, ileri düğmeleri o uygulamayı yönetir (security.md 5.6). Kart için `colSpan: 2`, `rowSpan: 2` önerilir; `action` gerekmez |
| `weather` | Hava durumu: sıcaklık, durum, en yüksek/en düşük; kutucuk en az 2 hücre genişse ve 2 satır yükseklikteyse saatlik şerit, 3 satırsa 7 günlük liste de. Şehir Mac panelinde "Hava durumu → Şehir" ile ya da `settings.weatherCity` ile seçilir (varsayılan İstanbul). Veri Open-Meteo'dan (security.md 5.7) |
| `mac.cpu`, `mac.gpu`, `mac.memory`, `mac.network` | Bu Mac'in işlemci, grafik işlemci, bellek ve ağ kullanımı; son 2 dakikanın Borsa tarzı grafiği. Sıcaklık ve güç gösterilmez (genel API yok, security.md 5.8). `colSpan: 2` önerilir |
| `calendar.next` | Takvim: bugünün günü, sıradaki en fazla 3 etkinlik (48 saat içinde) ve ilkine geri sayım. İlk açılışta macOS takvim izni sorar. VPN'den bağlıyken etkinlik adları gizlenir (security.md 5.9). `colSpan: 2` önerilir |
| `clock` | Kilit ekranı saati: tarih, büyük saat (iPad'in kendi saati) ve tarihin yanında kısa durum özeti: Claude 5 saatlik kullanım, bekleyen izin ya da oturum, çalan şarkı (protocol.md 7.6). `colSpan: 2`, `rowSpan: 2` önerilir |
| `mac.topApps` | Son 1 dakikada en çok işlemci kullanan en fazla 5 uygulama, ikonları ve yüzdeleriyle (Ekran Süresi gibi). Yalnızca Dock'ta görünen uygulamalar sayılır, arka plan süreçleri değil (security.md 5.8). `rowSpan: 2` önerilir |
| `claude.tokenRate` | Mac'teki Claude Code oturumlarının son 60 saniyede harcadığı token (tümü; çıktı ve önbellekten okuma ayrıca) ve son 10 dakikanın küçük grafiği |
| `push` | Mac'teki bir betiğin `127.0.0.1:4318`'e ittiği değer; ad `"push": "<ad>"` alanında (aşağıda, Ev ve stüdyo araçları) |

**Akıllı yığın:** aynı hücreye birden çok kutucuk koymak için onlara aynı `stack` adını ver ve
hepsine aynı `col`, `row`, `colSpan`, `rowSpan`'ı yaz. iPad bir tanesini gösterir; yukarı / aşağı
kaydırınca sıradakine geçer (iPadOS Akıllı Yığını gibi). Yığında `claude.sessionList` ya da
`media.nowPlaying` varsa, bekleyen Claude oturumu olunca ya da şarkı çalmaya başlayınca yığın
kendiliğinden o kutucuğa döner (son dokunuştan 15 sn sonra). Kurallar: bir yığında 2-6 kutucuk,
hepsi `key` (fader ve döner olmaz), hepsi aynı hücrede; başka bir kontrol yığının alanına kısmen
de olsa giremez. Ad sayfa içinde geçerlidir. Bu kurallara uymayan yapılandırma yüklenmez, menü
hatayı yazar. `stack` taşımayan kontrollerin üst üste binmesi eskisi gibi denetlenmez.

```json
{ "controlID": "yiginMuzik", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2,
  "stack": "sag", "show": "media.nowPlaying" },
{ "controlID": "yiginClaude", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2,
  "stack": "sag", "show": "claude.sessionList" },
{ "controlID": "yiginHava", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2,
  "stack": "sag", "show": "weather" }
```

**Claude Code bağlantısı:** DeckHost panelinde "Claude Code köprüsü" satırındaki "Kur…"a bas. Panoya şu
satırlar kopyalanır; `~/.claude/settings.json`'daki en dış `{ }` içine ekle (zaten bir `env`
bloğun varsa satırlarını ona ekle, ikinci bir `env` yazma):

```json
"statusLine": { "type": "command", "command": "'/Users/<sen>/Library/Application Support/deckOS/bin/deckos-claude-bridge'" },
"env": {
    "CLAUDE_CODE_ENABLE_TELEMETRY": "1",
    "OTEL_METRICS_EXPORTER": "otlp",
    "OTEL_EXPORTER_OTLP_METRICS_PROTOCOL": "http/json",
    "OTEL_EXPORTER_OTLP_METRICS_ENDPOINT": "http://127.0.0.1:4318/v1/metrics",
    "OTEL_METRIC_EXPORT_INTERVAL": "10000"
},
"hooks": {
    "SessionStart": [{ "hooks": [{ "type": "command", "command": "'/Users/<sen>/Library/Application Support/deckOS/bin/deckos-claude-hook'", "timeout": 3 }] }],
    "UserPromptSubmit": [ …aynısı… ],
    "PreToolUse": [{ "hooks": [{ "type": "command", "command": "'/Users/<sen>/Library/Application Support/deckOS/bin/deckos-claude-hook'", "async": true }] }],
    "PostToolUse": [ …PreToolUse'un aynısı (async)… ],
    "Notification": [ …aynısı… ],
    "Stop": [ …aynısı… ],
    "SessionEnd": [ …aynısı… ]
}
```

`statusLine` limit ve oturum kutucuklarını, `env` token/dk kutucuğunu, `hooks` oturum listesini
besler (menü tam metni kopyalar; zaten bir `hooks` bloğun varsa olayları ona ekle). `env` değişikliği
yeni başlatılan Claude Code oturumlarında geçerli olur. Token verisi DeckHost'un yalnızca bu
Mac'ten erişilebilen `127.0.0.1:4318` adresine gider (security.md 5.3); başka bir
OpenTelemetry toplayıcın zaten bu portu kullanıyorsa menü "kullanımda" yazar.

`PreToolUse` ve `PostToolUse` her araç çağrısında çalıştığı için `"async": true` ile arka planda
çalışır, Claude Code onları beklemez (security.md 5.4). Bloğu bu satırdan önceki bir sürümle
kopyaladıysan bu iki satırı değiştir ya da "Kur…" ile bloğu yeniden kopyala.

Zaten bir `statusLine` komutun varsa onu kaybetme: köprüden sonra tırnak içinde argüman olarak
ver, terminaldeki görünüm aynı kalır, ör.
`"command": "'…/deckos-claude-bridge' '~/.claude/statusline.sh'"`.

- Limit yüzdeleri yalnızca Claude Pro, Max ya da Ultra aboneliğinde ve bir oturumun ilk
  yanıtından sonra gelir; değer hesabın tamamına aittir (bulutta çalışan oturumlar dahil), ama
  yalnızca Mac'te bir Claude Code oturumu istek attığında tazelenir.
- Status line, Claude Code'un terminal (CLI) özelliğidir.

### Phonebox düzeni

Pano sayfalarını phonebox sırasına dizmek için Mac Terminal'de, repo klasöründe:

```sh
python3 scripts/pano-layout.py            # önce görmek için: --dry-run
```

Sonra menü çubuğunda deckOS → "Yeniden yükle" (⌘R). Sayfa sırası şöyle olur:

| Sayfa | İçerik |
|---|---|
| Ana | Kilit ekranı saati (3 × 2), sağda akıllı yığın (Şimdi Çalıyor, Claude oturumları, hava, takvim), altta CPU, GPU, bellek, ağ ve Claude 5 saatlik |
| Claude | 5 saatlik, haftalık, oturum/bağlam halkaları; token/dk; oturum listesi; bağlantı |
| Durum | CPU, GPU, bellek, ağ grafikleri; En çok CPU; takvim ve hava |
| Müzik | Tam sayfa Şimdi Çalıyor |
| Deck | Senin tuş sayfan (`main`, yoksa dinamik olmayan ilk sayfa); tuşlar, Mixr kontrolleri ve kısayollar olduğu gibi kalır |
| … | Diğer kendi sayfaların, sonra Uygulamalar ve Ses (dinamik) |

- Komut önce dosyanın yanına `config.json.yedek-<tarih>` yedeğini yazar (0600). Geri almak için
  yedeği `config.json` adıyla geri kopyala ve yeniden yükle.
- Test adımlarının eklediği geçici sayfalar (`pageID`'si `Test` ile biten, `muzikTam`) ve eski
  `pano` sayfası silinir; bu sayfalara giden sayfa tuşları ve `autoPages` kuralları da. Ayarlar
  ve diğer alanlar korunur.
- Yeniden çalıştırmak aynı sonucu verir (`ana`, `claude`, `durum`, `muzik` sayfaları yeniden
  yazılır; bu sayfalarda elle yaptığın değişiklik kaybolur).
- Örnek yerleşimden üretilmiş tam dosya: `docs/examples/phonebox-config.json`.

## Eylemler (Aşama 3)

### Uygulama aç / uygulamaya geç

```json
{ "type": "app.open", "bundleID": "com.apple.Safari" }
```

Uygulama kapalıysa açar, açıksa öne getirir (gizliyse gösterir). `bundleID`'yi bulmak için
Terminal'de: `osascript -e 'id of app "Safari"'`.

İsteğe bağlı `display` ile uygulamanın penceresi o ekrana taşınır (Aşama 6):

```json
{ "type": "app.open", "bundleID": "com.apple.Safari", "display": "LG" }
```

- `display`: ekran adının bir parçası (büyük/küçük harf fark etmez), ya da Mac'in kendi ekranı
  için `builtin`. Bağlı ekranların adları deckOS menüsünde "Ekranlar" altında yazar.
- Ekran bağlı değilse (ör. MacBook kapağı kapalı) uygulama yalnızca açılır, macOS onu ana ekrana
  koyar.
- Pencere taşımak Erişilebilirlik izni ister; izin yoksa tuş "İzin gerekli" yazar. Tam ekran
  pencereler taşınmaz.

### Klavye kısayolu

```json
{ "type": "keyboard.shortcut", "shortcut": { "keyCode": 21, "modifiers": ["command", "shift"] } }
```

- `keyCode`: macOS sanal tuş kodu (`kVK_*`, 0...127). Sık kullanılanlar: A 0, S 1, D 2, F 3,
  H 4, G 5, Z 6, X 7, C 8, V 9, B 11, Q 12, W 13, E 14, R 15, Y 16, T 17, 1 18, 2 19, 3 20,
  4 21, 6 22, 5 23, 9 25, 7 26, 8 28, 0 29, O 31, U 32, I 34, P 35, L 37, J 38, K 40, N 45,
  M 46, Return 36, Tab 48, Space 49, Delete 51, Escape 53, F1 122, F2 120, F3 99, F4 118,
  F5 96, F6 97, ← 123, → 124, ↓ 125, ↑ 126.
- `modifiers`: `command`, `option`, `control`, `shift`, `function`.
- Erişilebilirlik izni gerekir (security.md 10). İzin yokken tuş iPad'de "İzin gerekli" yazar ve
  basılamaz; menüde "Erişilebilirlik izni ver…" ayarı açar. İzin verilince tuş kendiliğinden
  etkinleşir.

### Apple Shortcuts (ev otomasyonu dahil)

```json
{ "type": "shortcuts.run", "name": "Işıkları kapat" }
```

- Kestirmeler uygulamasındaki adla birebir aynı olmalı. Host `/usr/bin/shortcuts run <ad>`'ı
  kabuk olmadan, argv ile çalıştırır (security.md 5). Ad `-` ile başlayamaz.
- Ev (HomeKit) sahneleri ve aygıtları için Kestirmeler'de bir kestirme oluşturup burada adını
  yaz. Kestirme Mac'te çalışır; Ev aksesuarları Mac'teki Ev hesabından kontrol edilir.
- Çıktı iPad'e gönderilmez; `shortcuts` komutu 30 s sonra durdurulur (Kestirmeler'e devredilmiş
  iş yine de bitebilir). Çalışırken aynı tuşa yeniden
  basmak yok sayılır; aynı anda en fazla 4 kestirme çalışır (K8). Başarısız olursa iPad'de
  "Eylem Mac'te çalışmadı" görünür.

### Sistem eylemleri

```json
{ "type": "system", "action": "lockScreen" }
```

| `action` | Ne yapar | İzin | Mac'te onay (varsayılan) |
|---|---|---|---|
| `lockScreen` | Ekranı kilitler (Control-Command-Q) | Erişilebilirlik | hayır |
| `sleep` | Uyku (`pmset sleepnow`) | yok | hayır |
| `quitAllApps` | Finder dışındaki uygulamalardan normal çıkış | yok | evet |
| `logOut` | Oturumu kapatır | Otomasyon | evet |
| `restart` | Yeniden başlatır | Otomasyon | evet |
| `shutDown` | Kapatır | Otomasyon | evet |

Geri alınamayan eylemler (son dördü) varsayılan olarak Mac'te onay ister (security.md K8, karar
2026-12-10): Mac'te "… çalıştırılsın mı?" penceresi açılır, varsayılan düğme "Vazgeç"tir ve 30 s
içinde onaylanmazsa iptal edilir. Onay beklerken yapılandırma yeniden yüklenip tuşun eylemi
değişirse eski eylem çalışmaz. Otomasyon iznini macOS ilk kullanımda sorar; reddedilirse
Sistem Ayarları → Gizlilik ve Güvenlik → Otomasyon'dan açılır.

### Claude'a sabit cevap

```json
{ "type": "claude.reply", "text": "Devam et" }
{ "type": "claude.target" }
```

`claude.reply` Mac'te açık Claude Code oturumuna bu metni gönderir; Claude onu senin talimatın
gibi okur (security.md 5.16). Tuş cevabın gideceği oturumun klasör adını gösterir (`→ deckOS`);
açık oturum yoksa `Açık oturum yok` yazar. Birden çok oturum açıksa `claude.target` tuşu hedefi sıradakine
geçirir; varsayılan hedef en son açılan oturumdur.

- Bir kez: deckOS panelinde "Claude'a cevaplara izin ver" satırındaki **Kur…**, kanalı ekleyen
  `claude mcp add` komutunu ve `claude-deck` takma adını panoya kopyalar; ikisini de Terminal'de çalıştır (takma
  adı `~/.zshrc`'ye ekle).
- Cevap gönderilecek oturumları `claude-deck` ile başlat (`claude --dangerously-load-development-channels
  server:deckos`; araştırma önizlemesi, açılışta bir onay sorar). Düz `claude` ile ya da `-p` ile
  açılan oturumlar cevap almaz. Team/Enterprise planlarında yöneticinin channels'ı açması gerekir.
- Menüde "Claude'a cevaplara izin ver"i (`settings.claudeReplies`) aç ve iPad'i "Claude'a cevap
  verebilir" olarak işaretle. Yalnızca yerel ağdan çalışır (VPN'de çalışmaz).
- `text`: 1-500 Unicode karakteri, en fazla 6 satır; harf, rakam, noktalama, simge, boşluk ve
  satır sonu. Görünmez karakterli metin ve renkli emoji (ör. ❤️) yüklenmez.
- Claude çalışıyorsa mesaj tur bitince okunur. Cevap bir izin sorusunu cevaplamaz; onlar için
  izin kartı var (security.md 5.5). Basış "gönderildi" demektir, Claude'un okuduğunu değil.
- İçe aktarılan yapılandırmada kapalı gelir.
- Bu iki tuşta `show` kullanılamaz (yapılandırma yüklenmez): tuş hedef oturumu gösterir.
  `"confirmOnMac": true` ile cevap Mac'te "Çalıştır" denince gider (K8).

## Mixr eylemleri (Aşama 4)

Uygulama başına ses, sessize alma ve çıkış cihazı [Mixr](https://github.com/efegunay/mixr)
üzerinden çalışır; Mixr açık olmalıdır (yerel API'si, protocol.md 9). Mixr kapalıyken bu
kontroller iPad'de "Mixr kapalı", uygulama o an ses çalmıyorsa "Çalmıyor" yazar ve basılamaz.
DeckHost Mixr'ı 5 s arayla yeniden arar.

```json
{ "controlID": "muzik-sessiz", "kind": "key", "col": 0, "row": 1, "title": "Müzik",
  "action": { "type": "mixr.app.mute", "appID": "com.apple.Music" } },
{ "controlID": "muzik-ses", "kind": "fader", "col": 4, "row": 0, "rowSpan": 3, "title": "Müzik",
  "action": { "type": "mixr.app.volume", "appID": "com.apple.Music" } },
{ "controlID": "ses", "kind": "rotary", "col": 3, "row": 0, "title": "Ses",
  "action": { "type": "mixr.output.volume", "step": 0.02 } }
```

| `type` | Alanlar | Kontrol | Ne yapar |
|---|---|---|---|
| `mixr.app.volume` | `appID`, `step`? | `key`, `fader`, `rotary` | Fader sesi ayarlar; döner her adımda `step` (yoksa 0,02) kadar değiştirir; tuş `step` kadar (ör. `0.1` ya da `-0.1`) değiştirir, `step` yoksa bir şey yapmaz. |
| `mixr.app.mute` | `appID` | `key` | Uygulamayı sessize alır / açar. |
| `mixr.app.output` | `appID`, `outputUID`? | `key` | Uygulamanın sesini bu cihaza yollar; `outputUID` yoksa sistem çıkışını izler. |
| `mixr.output.volume` | `step`? | `key`, `fader`, `rotary` | Sistem çıkış sesi, aynı kurallarla. |
| `mixr.output.mute` | yok | `key` | Sistem çıkışını sessize alır / açar. |
| `mixr.input.mute` | yok | `key` | Mikrofonu (sistem girişi) sessize alır / açar. |
| `mixr.input.talk` | yok | `key` | Bas-konuş: tuş basılıyken mikrofon açık, bırakınca sessiz. Mixr 3 s yenileme gelmezse, en geç 60 s sonra kendisi kapatır. `confirmOnMac` ile çalışmaz. |

- `appID`: Mixr'ın uygulama kimliği, yani bundle ID (`osascript -e 'id of app "Music"'`).
- `outputUID`: çıkış cihazının Core Audio UID'si. `step`: -1...1, sıfır olamaz.
- Fader ve döner iPad'de Mixr'daki güncel değeri gösterir; ses Mixr menüsünden değişse de
  güncellenir.

## Medya tuşları (Aşama 5)

```json
{ "controlID": "oynat", "kind": "key", "col": 2, "row": 1, "title": "Oynat/Duraklat",
  "action": { "type": "media.key", "key": "playPause" } }
```

| `key` | Ne yapar |
|---|---|
| `playPause` | Oynat / duraklat |
| `next`, `previous` | Sonraki / önceki parça |
| `volumeUp`, `volumeDown` | Sistem sesini bir adım açar / kısar (ekranda ses göstergesi çıkar) |
| `mute` | Sistem sesini kapatır / açar |

- Mac klavyesindeki medya tuşlarıyla aynı olayı gönderir: o an "Şimdi Çalıyor"u tutan uygulama
  (Müzik, Spotify, tarayıcıdaki video…) yanıt verir.
- Erişilebilirlik izni gerekir (security.md 10); izin yoksa tuş "İzin gerekli" yazar.
- Ses için fader ya da döner istiyorsan `mixr.output.volume` kullan (Mixr açık olmalı).

## Uzaktan erişim (Aşama 5)

Evin dışındayken iPad, Mac'e yalnızca kendi VPN'in üzerinden bağlanabilir (ör. Tailscale; iki
cihaz da aynı tailnet'te olmalı). Port yönlendirme ya da internete açık port yoktur
(security.md 9).

1. Mac'te deckOS menüsünden "VPN üzerinden erişime izin ver"i aç. Menü Mac'in Tailscale adresini
   gösterir (ör. `100.101.102.103`). Ayar `config.json`'a `settings.allowVPN` olarak yazılır
   (menü dosyayı düzenli biçimde yeniden yazar; bilinmeyen alanlar korunmaz).
2. iPad'de "Uzaktan erişim"e bu adresi ya da MagicDNS adını (ör. `mac.tailnet.ts.net`) yaz. Ayar
   açıkken oluşturulan eşleştirme QR'ı adresi zaten taşır.
3. iPad önce yerel ağda (Bonjour) arar; 2 saniyede bulamazsa bu adrese bağlanır (TCP 48590).

- Eşleştirme, sertifika sabitleme ve cihaz anahtarı uzaktan da aynıdır.
- VPN üzerinden gelen bağlantılarda kabuk ve AppleScript betikleri çalışmaz; açmak için
  `settings.allowScriptsOverVPN` (betikler henüz zaten yok). Diğer eylemler çalışır.
- Ayar kapatılınca VPN bağlantıları hemen kapanır. 48590 portu başka bir uygulamadaysa menü bunu
  yazar; yerel ağ yine çalışır, uzaktan erişim çalışmaz.

## Ev ve stüdyo araçları (Aşama C)

**Durum: tasarım.** Bu bölümdeki eylemler ayrı PR'larla gelir; her alt bölüm, kodu birleşince
çalışır. O zamana kadar bu tipleri yazmak yapılandırmayı geçersiz kılar (menü hatayı yazar). Açık/kapalı olan şeyler (OBS sahnesi, kayıt, ışık) iPad'de tuşu
vurgulu çizer.

### İtilen değerler (`push` kutucuğu)

**Durum: çalışıyor.**

Mac'teki bir betik, Kestirmeler ya da cron kutucuğa değer gönderir (security.md 5.11):

```json
{ "controlID": "derleme", "kind": "key", "col": 0, "row": 1, "title": "Derleme",
  "show": "push", "push": "derleme" }
```

```sh
curl -s -X POST http://127.0.0.1:4318/v1/push/derleme \
  -H @"$HOME/Library/Application Support/deckOS/push-auth" \
  -H 'Content-Type: application/json' \
  -d '{"text":"Geçti","detail":"main · 2 dk","value":1,"tint":"green","ttl":3600}'
```

- `push`: ad, küçük harf, rakam ve `-`, en fazla 32 karakter. Yapılandırmada olmayan ada itilen
  değer reddedilir (404).
- Gövde alanları hepsi isteğe bağlı: `text` (büyük satır), `detail` (küçük satır), her biri en
  fazla 48 karakter; `value` 0-1 gösterge; `tint` `green`, `blue`, `orange`, `pink`, `purple`;
  `ttl` saniye (en fazla 1 gün), dolunca kutucuk "Veri yok" der; `ttl` yoksa değer bir sonraki
  itmeye ya da DeckHost yeniden başlayana kadar kalır. `{}` değeri siler.
- `push-auth` dosyası token'ı başlık satırı olarak tutar (`-H @dosya`, token komut satırında görünmez).
  Menüde "İtme örneğini kopyala" bu örneği panoya koyar, "Token'ı yenile" yenisini yazar. Yalnızca
  bu Mac'ten (`127.0.0.1`) çalışır.

### OBS Studio

**Durum: çalışıyor.**

OBS'te Araçlar → WebSocket Sunucu Ayarları'nda sunucuyu aç ve parola belirle; deckOS menüsünde
"OBS parolasını gir…" ile aynı parolayı gir (Keychain'de durur). OBS bu Mac'te çalışmalı.

```json
{ "controlID": "sahne-kamera", "kind": "key", "col": 0, "row": 0, "title": "Kamera",
  "action": { "type": "obs.scene", "scene": "Kamera" } },
{ "controlID": "kayit", "kind": "key", "col": 1, "row": 0, "title": "Kayıt",
  "action": { "type": "obs.record" } },
{ "controlID": "mikrofon", "kind": "key", "col": 2, "row": 0, "title": "Mikrofon",
  "action": { "type": "obs.input.mute", "input": "Mic/Aux" } }
```

| `type` | Alanlar | Ne yapar | Vurgulu |
|---|---|---|---|
| `obs.scene` | `scene` | Program sahnesini değiştirir | Sahne geçerliyken |
| `obs.record` | - | Kaydı başlatır / durdurur | Kayıt sürerken |
| `obs.recordPause` | - | Kaydı duraklatır / sürdürür | Duraklatılmışken |
| `obs.stream` | - | Yayını başlatır / durdurur | Yayındayken |
| `obs.virtualCam` | - | Sanal kamerayı açar / kapatır | Açıkken |
| `obs.input.mute` | `input` | Ses girişini sessize alır / açar | Sessizken |

- `settings.obsPort`: OBS WebSocket portu, varsayılan 4455. Sahne ve giriş adları 1-256 bayt.
- OBS'te kimlik doğrulama kapalıysa da bağlanır, menü uyarır.
- OBS kapalıyken tuşlar "OBS kapalı", parola yanlışsa "Parola" yazar.
- Yayını yanlışlıkla durdurmamak için tuşa `"confirmOnMac": true` ekleyebilirsin.

### MIDI

**Durum: çalışıyor.**

deckOS, Mac'te "deckOS" adlı bir MIDI kaynağı açar; DAW'da (Logic, Ableton…) giriş olarak seç.

```json
{ "controlID": "kayit-arm", "kind": "key", "col": 0, "row": 2, "title": "Arm",
  "action": { "type": "midi.note", "channel": 1, "note": 60 } },
{ "controlID": "filtre", "kind": "fader", "col": 4, "row": 0, "rowSpan": 3, "title": "Filtre",
  "action": { "type": "midi.cc", "channel": 1, "controller": 74 } }
```

| `type` | Alanlar | Kontrol | Ne yapar |
|---|---|---|---|
| `midi.note` | `channel` 1-16, `note` 0-127, `velocity`? 1-127 (100) | `key` | Basınca nota açılır, bırakınca kapanır |
| `midi.cc` | `channel`, `controller` 0-127, `value`? 0-127, `toggle`? | `key`, `fader`, `rotary` | Fader 0-127 gönderir; döner her adımda `step` (yoksa 1/127) kadar değiştirir; tuş `value`'yu gönderir, `toggle: true` ise 127 ile 0 arasında geçer (vurgulu = 127) |
| `midi.program` | `channel`, `program` 0-127 | `key` | Program değiştirir |

- `midi.cc` tuşunda `step` (-1...1, 127 ile çarpılır) da verilebilir: her basış değeri o kadar
  değiştirir. `value`, `toggle` ve `step` yoksa tuş bir şey göndermez.
- `midi.note` tuşu `"confirmOnMac": true` alamaz (nota, Mac'te "Çalıştır"ı beklerken tuş bırakılırsa
  kapanmazdı); yapılandırma geçersiz olur.
- Bağlantı koparsa, tuş iptal edilirse ya da yapılandırma değişirse basılı nota kapatılır.

### OSC

**Durum: çalışıyor.**

```json
{ "controlID": "isik", "kind": "key", "col": 1, "row": 2, "title": "Sahne 1",
  "action": { "type": "osc.send", "host": "127.0.0.1", "port": 8000,
              "address": "/cue/1/go", "args": [] } },
{ "controlID": "osc-fader", "kind": "fader", "col": 3, "row": 0, "rowSpan": 3, "title": "Master",
  "action": { "type": "osc.send", "host": "192.168.1.20", "port": 7000,
              "address": "/master/level", "min": 0, "max": 1 } }
```

- `host`: yalnızca IP adresi (ad değil); bu Mac (`127.0.0.1`, `::1`) ya da ev ağındaki bir adres
  (`192.168.x.x`, `10.x.x.x`, `172.16-31.x.x`, `169.254.x.x`, IPv6 ULA `fd…`). İnternet ve VPN
  (Tailscale) adresleri yapılandırmayı geçersiz kılar (security.md 5.13). `port` 1024-65535.
- `address`: `/` ile başlar, yalnızca yazdırılabilir ASCII, boşluk ve `#*,?[]{}` içermez, en fazla
  128 karakter.
- `args`: tuşa basınca gönderilen en fazla 8 sabit değer, ör. `[1, 0.5, "go", true]` (tamsayı,
  ondalık, metin, bool; metin en fazla 128 bayt, kontrol karakteri yok). Fader ve döner bunlara ek olarak `min`-`max` (varsayılan 0-1) aralığında tek bir
  ondalık sayı gönderir; döner her adımda `step` (yoksa 0,02) kadar değiştirir.
- `toggle: true` (yalnızca tuş): her basışta sonuna `true` / `false` ekleyip geçer (vurgulu = `true`).

### HomeKit (Ev)

Ev aksesuarları DeckHome yardımcısıyla çalışır (security.md 5.14); `scripts/install-home.sh` (HomeKit PR'ıyla gelecek) kurar,
ilk açılışta Ev izni sorar. Aksesuar ve sahne adları Ev uygulamasındakiyle aynı yazılır.

```json
{ "controlID": "salon", "kind": "key", "col": 0, "row": 0, "title": "Salon",
  "action": { "type": "home.toggle", "accessory": "Tavan lambası", "room": "Salon" } },
{ "controlID": "salon-parlaklik", "kind": "fader", "col": 4, "row": 0, "rowSpan": 3, "title": "Parlaklık",
  "action": { "type": "home.brightness", "accessory": "Tavan lambası", "room": "Salon" } },
{ "controlID": "aksam", "kind": "key", "col": 1, "row": 0, "title": "Akşam",
  "action": { "type": "home.scene", "scene": "Akşam" } }
```

| `type` | Alanlar | Kontrol | Ne yapar |
|---|---|---|---|
| `home.toggle` | `accessory`, `room`?, `service`? | `key` | Işığı, prizi, anahtarı ya da fanı açar / kapatır (vurgulu = açık) |
| `home.brightness` | `accessory`, `room`?, `service`?, `step`? | `key`, `fader`, `rotary` | Işık parlaklığı; tuş `step` kadar (ör. `0.1`) değiştirir, `step` yoksa bir şey yapmaz |
| `home.scene` | `scene` | `key` | Ev sahnesini çalıştırır |

- Kilitler, garaj kapısı, perde/kapı motorları, alarm ve kameralar deckOS'ta yoktur; bunlara
  dokunan sahneler de çalışmaz (güvenlik, security.md 5.14).
- Aynı adda iki aksesuar varsa `room` ekle; yine birden çoksa tuş "Bulunamadı" yazar.
- Bir aksesuarda birden çok hizmet varsa (ışıklı tavan fanı, çok prizli uzatma) `service` ile hizmet
  adını yaz (Ev'de görünen ad, ör. `"Işık"`); yazmazsan ilk uygun hizmet kullanılır.
- Yalnızca Ev uygulamasındaki birincil ev görünür. Adlar 1-64 karakter.
- DeckHome kapalıysa tuşlar "Ev kapalı" yazar. Yalnızca sahne çalıştırmak istiyorsan Kestirmeler
  (`shortcuts.run`) de çalışır, ama durum göstermez.

## Bu aşamada çalışmayanlar

Yapılandırma modeli şunları zaten tanır ama host henüz çalıştırmaz; kontrol devre dışı görünür:
`url.open`, `system.volume`, `system.mute`, kabuk ve AppleScript betikleri (`script.*`, K4).
