# deckOS yapılandırma dosyası

Tuşların Mac'te ne yaptığı yalnızca bu dosyada tanımlanır (security.md K2). iPad bu dosyayı hiç
görmez; host ondan yalnızca yerleşimi ve tuş durumlarını gönderir (protocol.md 7.1, security.md K1).

- Yer: `~/Library/Application Support/deckOS/config.json` (dosya `0600`, klasör `0700`,
  security.md 6).
- İlk açılışta örnek bir yerleşim yazılır. Dosya yoksa yeniden yazılır; silmek örneği geri getirir.
- Düzenleme: menü çubuğunda deckOS → "Yapılandırmayı düzenle…" (JSON için varsayılan
  düzenleyicide açar, yoksa Finder'da gösterir; TextEdit kullanırsan akıllı tırnakları kapat,
  yoksa JSON bozulur). Kaydettikten
  sonra "Yapılandırmayı yeniden yükle" (⌘R). Bağlı iPad yeni yerleşimi hemen alır.
- Dosya okunamaz ya da geçersizse dosyaya dokunulmaz, menüde nedeni yazar ve çalışan yapılandırma
  korunur (açılışta ise örnek yerleşim kullanılır).
- Görsel düzenleyici sonraki aşamalarda gelecek.

## Biçim

```json
{
  "schemaVersion": 1,
  "pages": [ { "pageID": "main", "title": "Ana", "controls": [
    { "controlID": "safari", "kind": "key", "col": 0, "row": 0, "title": "Safari",
      "action": { "type": "app.open", "bundleID": "com.apple.Safari" } }
  ] } ],
  "settings": { "allowScripts": false }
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
| `confirmOnMac` | İsteğe bağlı. `true` ise eylem Mac'te "Çalıştır" denince çalışır (K8). Yazılmazsa geri alınamayan sistem eylemlerinde `true`, diğerlerinde `false`. |

v1'de tek sayfa kullanılır; sayfa/klasör tuşları sonraki aşamadadır.

## Eylemler (Aşama 3)

### Uygulama aç / uygulamaya geç

```json
{ "type": "app.open", "bundleID": "com.apple.Safari" }
```

Uygulama kapalıysa açar, açıksa öne getirir (gizliyse gösterir). `bundleID`'yi bulmak için
Terminal'de: `osascript -e 'id of app "Safari"'`.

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

- `appID`: Mixr'ın uygulama kimliği, yani bundle ID (`osascript -e 'id of app "Music"'`).
- `outputUID`: çıkış cihazının Core Audio UID'si. `step`: -1...1, sıfır olamaz.
- Fader ve döner iPad'de Mixr'daki güncel değeri gösterir; ses Mixr menüsünden değişse de
  güncellenir.

## Bu aşamada çalışmayanlar

Yapılandırma modeli şunları zaten tanır ama host henüz çalıştırmaz; kontrol devre dışı görünür:
`url.open`, `media.key`, `system.volume`, `system.mute`, `page`, kabuk ve AppleScript betikleri
(`script.*`, K4).
