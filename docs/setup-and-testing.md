# deckOS kurulum ve deneme rehberi

DeckHost'u (Mac) ve DeckRemote'u (iPad) kurar, Claude Code ve Mixr'a bağlar, sonra her özelliği
sırayla dener. Biçim ayrıntıları: [config.md](config.md), [protocol.md](protocol.md); güvenlik
kuralları: [security.md](security.md); imza ve notarization: [release.md](release.md).

Kullandığım adlar Mac panelindeki ve iPad'deki yazıların aynısıdır. Bir adım "Beklenen"i vermezse
adım numarasını ve ekran görüntüsünü not et, sonraki adıma geç (adımlar birbirini bozmaz).

## 1. Kurulum

### 1.1 Gerekenler

- macOS 14.2+ Mac, Xcode 16+ (App Store; bir kez aç, kurulumu bitirsin), XcodeGen
  (`brew install xcodegen`).
- Xcode > Settings > Accounts'ta ücretli takımın Apple hesabı. Mac'te Developer ID Application
  sertifikası ve `notarytool` profili gerekir; bir kerelik hazırlık [release.md](release.md) 1.
- iPadOS 17+ iPad, Geliştirici Modu açık (Ayarlar > Gizlilik ve Güvenlik), kablo ya da aynı Wi-Fi.
- Mac ve iPad aynı yerel ağda. Evin dışı için Tailscale (1.7).

### 1.2 Mac: DeckHost

```sh
git clone https://github.com/efegunay/deckOS.git ~/deckOS
~/deckOS/scripts/install-host.sh            # derle, Developer ID ile imzala, notarize et, kur, aç
~/deckOS/scripts/install-host.sh --update   # sonra: main'i çek, yeniden derle ve kur
```

- Betik `/Applications/DeckHost.app`'i kurar ve açar; menü çubuğunda deckOS simgesi çıkar.
  Pencere açılmaz.
- Eski bir Apple Development kurulumundan geçiş (`--new-identity`, bir kez yeniden eşleşme):
  [release.md](release.md) 2. Kontrol: `spctl --assess -vv /Applications/DeckHost.app` →
  `source=Notarized Developer ID`.
- Güncellemede eşleşme ve izinler kalır. Ağaç temiz olmalı; farklı bir dalı denemek için dalı
  alıp `install-host.sh`'ı `--update`'siz çalıştır (betik "not main" uyarısı verir).
- Eski Xcode derlemeleri Spotlight'ta ikinci kopya olarak çıkmasın diye bir kez Xcode > Product >
  Clean Build Folder yap.

### 1.3 iPad: DeckRemote

iPad'i bağla, kilidini aç:

```sh
~/deckOS/scripts/install-remote.sh            # ilk kurulum
~/deckOS/scripts/install-remote.sh --update   # sonra
```

- Takımla imzalar, profil bitişini denetler (ücretli hesapta 1 yıl), kurar ve açar.
- Kurulum "başka takımla kurulmuş" diye reddedilirse iPad'de deckOS'u sil, betiği yeniden çalıştır
  ([release.md](release.md) 4). Birden fazla iPad varsa `DECKOS_DEVICE=<kimlik> ~/deckOS/scripts/install-remote.sh`.
- İlk açılışta iPad **Yerel Ağ** (ve eşleştirirken **Kamera**) izni sorar: **İzin Ver**.

### 1.4 Mixr (uygulama başına ses)

Mixr ayrı bir uygulamadır ([efegunay/mixr](https://github.com/efegunay/mixr)): sesin tek sahibi odur.
DeckHost ona yerel bir soketle komut yollar. Ses sayfası, fader'lar ve Mixr tuşları Mixr açıkken
çalışır; Mixr yokken geri kalan her şey çalışır.

```sh
curl -fsSL https://raw.githubusercontent.com/efegunay/mixr/main/scripts/install.sh | bash
```

- Mixr'ı kaynaktan derler, `/Applications/Mixr.app`'e koyar ve açar. Güncellemek için aynı komut.
  (Homebrew seçeneği: Mixr README'sinde.)
- Menü çubuğundaki Mixr simgesi > **Allow Access** > macOS'un ses kaydı iznini ver. Güncellemeden
  sonra macOS izni yeniden isteyebilir.
- Kontrol (Mixr açıkken): `ls -l ~/Library/Application\ Support/Mixr/control.sock` satırı
  `srw-------` ile başlar. Yoksa Mixr kapalı ya da eski sürümdür; kurulum komutunu yeniden çalıştır.

### 1.5 Eşleştir

1. Mac'te deckOS simgesi > **Cihaz eşleştir…**: QR'lı pencere (2 dakika, tek kullanımlık).
2. iPad'de **Kodu okut**, QR'ı okut.
3. İki ekranda aynı 6 haneli kod çıkar. Aynıysa Mac'te **Ekle**.
4. Beklenen: Mac'te "“iPad adı” eşleşti.", panelin üstünde yeşil nokta ve "1 iPad bağlı"; iPad'de
   üstte sayfa adı, yeşil nokta ve Mac'in adı, altında "Ana" sayfasının tuşları.

macOS ilk açılışta "DeckHost anahtarı kullanmak istiyor" derse **Her Zaman İzin Ver**. Erişilebilirlik,
Otomasyon ve Takvim izinleri ilgili tuşu ilk kullanırken sorulur (bölüm 2'de yeri yazar).

### 1.6 Claude Code'u bağla

Pano'daki Claude kutucukları (limitler, token, oturumlar, izin kartı) tek bir adımla bağlanır:

1. Mac panelinde **Claude Code köprüsü** satırındaki **Kur…**'e bas. DeckHost
   `~/Library/Application Support/deckOS/bin/` altına üç betik yazar (`deckos-claude-bridge`,
   `deckos-claude-hook`, `deckos-claude-permission`, hepsi `-rwx------`) ve `statusLine`, `env` ve
   `hooks` ayarlarını panoya kopyalar. Satırda "Ayar panoya kopyalandı: ~/.claude/settings.json
   içine ekle." yazar.
2. `~/.claude/settings.json`'ı aç (yedeğini al) ve panodakini en dış `{ }` içine yapıştır. DeckHost bu
   dosyaya kendisi yazmaz. Zaten `env` ya da `hooks` bloğun varsa satırları onlara ekle, ikinci blok
   yazma. Zaten bir `statusLine` komutun varsa köprünün arkasına argüman olarak ver:
   `"command": "'…/deckos-claude-bridge' '~/.claude/statusline.sh'"`.
3. Claude Code'u yeniden başlat (`env` yalnızca yeni oturumlarda geçerli). Betikler değişirse
   (güncelleme sonrası) **Kur…**'e yeniden bas.
4. İzin kartı için (isteğe bağlı, varsayılan kapalı): panelde Cihazlar listesinde iPad'in altındaki
   **Claude'a cevap verebilir** kutusunu işaretle ve **Claude izin sorularını iPad'e
   gönder** anahtarını aç. Hook yalnızca `default` ve `acceptEdits` izin modunda iPad'e sorar.

### 1.7 Uzaktan erişim (VPN, isteğe bağlı)

1. Mac'e ve iPad'e Tailscale kur, ikisinde aynı hesapla bağlan.
2. Mac panelinde **VPN üzerinden erişime izin ver**'i aç. Altında "Uzak adres: 100.x.y.z"
   yazmalı ("Tailscale adresi bulunamadı" = Tailscale bağlı değil).
3. iPad'de dişli > **Uzaktan erişim** > bu adresi (ya da MagicDNS adını) yaz > **Kaydet**.
   Adres açıkken eşleştirdiysen QR zaten taşır.

Deneme: bölüm 2.16.

### 1.8 Deneme sayfaları

Örnek yapılandırmada Pano yok. Denemeler için panelde **Yapılandırmayı aç…** ile `config.json`'ı aç
(yedeğini al: `cp config.json config.yedek.json`; TextEdit'te akıllı tırnaklar kapalı olsun),
`"pages"` listesinin sonuna şu beş sayfayı ekle (öncekinin `}`'sinden sonra virgül), kaydet, panelde
**Yeniden yükle** (⌘R). Beklenen: panelde hata yok; iPad'de beş sayfa noktası daha çıkar.

```json
{ "pageID": "pano", "title": "Pano", "controls": [
  { "controlID": "claude5", "kind": "key", "col": 0, "row": 0, "colSpan": 2, "show": "claude.fiveHour" },
  { "controlID": "claudeWeek", "kind": "key", "col": 2, "row": 0, "show": "claude.sevenDay" },
  { "controlID": "claudeSessions", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "show": "claude.sessions" },
  { "controlID": "claudeTokens", "kind": "key", "col": 0, "row": 1, "colSpan": 2, "show": "claude.tokenRate" },
  { "controlID": "claudeList", "kind": "key", "col": 2, "row": 1, "colSpan": 2, "rowSpan": 2,
    "show": "claude.sessionList" },
  { "controlID": "baglanti", "kind": "key", "col": 4, "row": 1, "show": "deckos.connection" } ] },
{ "pageID": "durum", "title": "Durum", "controls": [
  { "controlID": "cpu", "kind": "key", "col": 0, "row": 0, "colSpan": 2, "show": "mac.cpu" },
  { "controlID": "gpu", "kind": "key", "col": 2, "row": 0, "colSpan": 2, "show": "mac.gpu" },
  { "controlID": "bellek", "kind": "key", "col": 0, "row": 1, "colSpan": 2, "show": "mac.memory" },
  { "controlID": "ag", "kind": "key", "col": 2, "row": 1, "colSpan": 2, "show": "mac.network" },
  { "controlID": "enCok", "kind": "key", "col": 4, "row": 0, "rowSpan": 3, "show": "mac.topApps" } ] },
{ "pageID": "kartlar", "title": "Kartlar", "controls": [
  { "controlID": "hava", "kind": "key", "col": 0, "row": 0, "colSpan": 2, "rowSpan": 3, "show": "weather" },
  { "controlID": "takvim", "kind": "key", "col": 2, "row": 0, "colSpan": 3, "rowSpan": 2,
    "show": "calendar.next" } ] },
{ "pageID": "saat", "title": "Saat", "controls": [
  { "controlID": "saat", "kind": "key", "col": 0, "row": 0, "colSpan": 3, "rowSpan": 2, "show": "clock" },
  { "controlID": "yMuzik", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2, "stack": "sag",
    "show": "media.nowPlaying" },
  { "controlID": "yOturum", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2, "stack": "sag",
    "show": "claude.sessionList" },
  { "controlID": "yHava", "kind": "key", "col": 3, "row": 0, "colSpan": 2, "rowSpan": 2, "stack": "sag",
    "show": "weather" } ] },
{ "pageID": "muzik", "title": "Müzik", "controls": [
  { "controlID": "oynatici", "kind": "key", "col": 0, "row": 0, "colSpan": 5, "rowSpan": 3,
    "show": "media.nowPlaying" } ] }
```

Bölüm 2.14 için ayrıca (en dış `{ }` içine, `"pages"`'ten sonra) şunu ekleyeceksin; şimdilik ekleme,
iPad kendiliğinden sayfa değiştirirse diğer denemeler karışır:

```json
"autoPages": [
  { "when": "claude.waiting", "page": "pano" },
  { "when": "app.front", "app": "com.apple.Safari", "page": "durum" },
  { "when": "media.playing", "page": "muzik" }
],
"settings": { "idleHomeMinutes": 1 }
```

(`settings` zaten varsa `idleHomeMinutes`'ı onun içine yaz.) Denemeler bitince
`cp config.yedek.json config.json` ve **Yeniden yükle**.

## 2. Deneme listesi

### 2.1 Eşleştirme ve bağlantı

1. Mac'te **Cihaz eşleştir…**, QR'ın fotoğrafını çek; 2 dakika bekle (Mac QR'ı gizler) ve fotoğrafı okut. Beklenen: iPad "Mac'te eşleştirme kapalı
   ya da kodun süresi doldu." der. Kodlar çıkınca Mac'te **Reddet**: iPad "Eşleştirme reddedildi."
2. Panelde iPad satırındaki ⓧ > **Vazgeç**. Beklenen: satır "“…” kaldırılsın mı?" der, hiçbir şey silinmez.
3. iPad'i ana ekrana at. Beklenen: panelde "Bağlı" yerine "1 dk önce" gibi bir zaman, menü çubuğu simgesi
   boş ızgara. Geri dön: birkaç sn'de yeniden bağlanır. Mac'te **deckOS’tan çık**, yeniden aç:
   iPad "Mac'e bağlanılamıyor"/"Mac aranıyor…" der, Mac açılınca yeşil nokta döner.
4. (Yıkıcı, sonda) iPad'de **Bu Mac'i unut** > **Unut** ya da Mac'te ⓧ > **Kaldır**. Beklenen: iPad "Mac bu iPad'i
   tanımıyor. Yeniden eşleştir." der; yeniden eşleştir.

### 2.2 iPad görünümü, ayarlar, sesler

1. Ana sayfa. Beklenen: üstte "Ana" · yeşil nokta · Mac'in adı, sağda dişli; altta sayfa noktaları.
   Uygulama tuşlarında uygulamanın renkli ikonu ve adı; diğerlerinde yuvarlak renkli düğme ve beyaz
   sembol (medya pembe, sayfa mavi, kilit gri, uyku çivit, kapat kırmızı, yeniden başlat turuncu).
2. Bir tuşa bas ve tut. Beklenen: tuş küçülüp kararır, tık sesi gelir (iPad'de titreşim motoru yok, ses
   onun yerini tutar); bırakınca eylem bir kez çalışır, parmak tuşun dışına kayarsa da.
3. Dişli. Beklenen: Ayarlar: Mac adı ve durum, **Uzaktan erişim**, **Görünüm**, **Sesler**, kırmızı
   **Bu Mac'i unut**. Uzaktan erişime `http://x` yaz > **Kaydet**: kırmızı uyarı. Eski değeri yaz.
4. **Görünüm** > **Açık**. Beklenen: açık duvar kâğıdı, beyaz kartlar; ses fader'ları, Şimdi Çalıyor ve
   Hava kartları koyu kalır. **Otomatik** iPad'in modunu izler; **Koyu** varsayılandır.
5. **Sesler**'i kapat: tuşa basınca ses yok; aç: geri gelir. iPad sessizdeyken sesler çalmaz.
6. iPad'i döndür: ızgara ekranı doldurur. Erişilebilirlik: Daha Büyük Metin yazıları büyütür ama
   taşırmaz; Hareketi Azalt tuşu küçültmez, yalnızca karartır; VoiceOver sayfa adını "başlık", sayfa
   tuşunu "Medya, sayfa" okur, çift dokunuş basar.

### 2.3 Temel eylemler

macOS Erişilebilirlik ve Otomasyon izinlerini ilk kullanımda sorar. Panelde "Erişilebilirlik izni
gerekli" çıkarsa **İzin ver…** ile Sistem Ayarları'nda DeckHost'u aç.

1. Safari, Finder, Notlar, Müzik, Hesap Makinesi. Beklenen: uygulama açılır ya da öne gelir.
2. Spotlight ve Ekran görüntüsü. Beklenen: Spotlight (⌘Space) ve ekran görüntüsü aracı (⇧⌘4) açılır.
3. Erişilebilirlik iznini kapat. Beklenen: Spotlight, Ekran görüntüsü, Ekranı kilitle ve medya tuşları
   1-2 sn içinde soluklaşır, altlarında turuncu "İzin gerekli" yazar, basılamaz; paneldeki satır ve
   menü çubuğu simgesi (⚠) uyarır. İzni açınca kendiliğinden geri gelir. (Tuşlar izin verilmişken de
   "İzin gerekli" derse: Sistem Ayarları > Erişilebilirlik'te DeckHost'u **–** ile sil, **İzin ver…**.)
4. **Ekranı kilitle**. Beklenen: Mac kilitlenir. **Uyku** en sona: Mac uyur.
5. Onay penceresi: `config.json`'a geri alınamayan bir eylem ekle, ör. `{ "controlID": "kapat",
   "kind": "key", "col": 4, "row": 1, "title": "Kapat", "action": { "type": "system",
   "action": "shutDown" } }`, **Yeniden yükle**, tuşa bas. Beklenen: Mac'te "… çalıştırılsın mı?"
   penceresi, varsayılan düğme **Vazgeç**; Vazgeç ya da 30 sn beklemek hiçbir şey yapmaz. Denemeden
   sonra tuşu sil.
6. Apple Shortcuts (varsa): `{ "type": "shortcuts.run", "name": "Kestirmenin adı" }` tuşu.
   Beklenen: kestirme çalışır; başarısızsa iPad'de "Eylem Mac'te çalışmadı" görünür.

### 2.4 Sayfalar, kaydırma, genel görünüm

1. **Medya ›**. Beklenen: "Medya" sayfası, nokta ilerler. **‹ Geri**: "Ana"ya döner.
2. Boş bir hücreden sola kaydır. Beklenen: sonraki sayfa; son sayfada kaydırma bir şey yapmaz
   (başa sarmaz). Sağa kaydır: önceki; ilk sayfada bir şey yapmaz. Kısa ya da çok dikey hareket sayfa
   değiştirmez.
3. Bir tuşun üstünden başlayan kaydırma sayfa değiştirmez. Ses sayfasında fader sürüklerken de
   değişmez.
4. Alttaki bir noktaya dokun. Beklenen: o sayfaya gider. Geçerli sayfanın noktası bir şey yapmaz.
5. Noktalara yarım saniye basılı tut. Beklenen: buzlu cam üstünde "Gitmek için bir sayfaya dokun"
   ve **Bitti**; her sayfanın küçük önizlemesi ve adı, geçerli sayfada mavi çerçeve. Menü sayfaları
   (uygulama ve ses menüsü) listede yok. Bir önizlemeye dokun: o sayfa açılır. **Bitti**: sayfa
   değişmez.
6. Yapılandırmayı yeniden yükle. Beklenen: iPad aynı sayfada kalır. Menüdeyken (2.7) kaydırma yok sayılır.

### 2.5 Medya tuşları

Müzik'te bir şarkı çalarken **Medya** sayfasında:

1. **Oynat/Duraklat**, **Sonraki**, **Önceki**. Beklenen: çalma duraklar/devam eder, parça değişir.
2. **Ses +**, **Ses −**, **Sessiz**. Beklenen: sistem sesi değişir, ekranda macOS ses göstergesi çıkar.
   İzin yoksa "İzin gerekli" (2.3).

### 2.6 Mixr

Mixr açık (1.4), Müzik'te şarkı çalıyor. `config.json`'a yeni bir `mixr` sayfası ekle ve
[config.md](config.md) "Mixr eylemleri" örneğindeki Müzik sessiz tuşu, Müzik fader'ı ve sistem sesi
döneri oraya koy (Ana sayfaya koyma: hücreler oradaki tuşlarla çakışır ve yapılandırma bunu reddetmez),
sayfaya giden bir tuş ekle, **Yeniden yükle**.

1. Fader'ı sürükle. Beklenen: yalnızca Müzik'in sesi değişir; Mixr menüsündeki kaydırıcı da kayar;
   bırakınca değer geri zıplamaz.
2. Mixr menüsünden Müzik sesini değiştir. Beklenen: iPad'deki fader aynı değere gelir.
3. Sessiz tuşu. Beklenen: Müzik susar, tuşta "Sessiz"; tekrar basınca açılır.
4. Döneri çevir. Beklenen: sistem sesi adım adım artar/azalır.
5. Müzik'i durdur. Beklenen: Müzik kontrolleri "Çalmıyor" yazar, basılamaz.
6. Mixr'dan çık. Beklenen: kontroller "Mixr kapalı" yazar; Mixr'ı açınca en geç 5 sn'de geri gelir.

### 2.7 Dinamik sayfalar: Uygulamalar ve Ses

**Uygulamalar ›** (en fazla 13 uygulama, fazlası için **Daha ›**):

1. Sayfayı aç. Beklenen: Dock'ta açık her uygulama kendi ikonuyla bir tuş. Mac'te bir uygulama aç/kapat:
   tuş 1 sn içinde gelir/gider, diğerleri yer değiştirmez.
2. Bir uygulamaya bas (Chrome gibi). Beklenen: menü: başlıkta uygulama, **Öne getir**, **Kapat**,
   bağlı her ekran için **→ ekran adı** (Mac'in kendi ekranı "→ Mac ekranı"; kapağı kapatınca gizlenir).
3. **→ ekran adı**'na bas, sonra bir başkasına. Beklenen: pencereler o ekrana gider, uygulama öne gelir,
   **iPad menüde kalır**. (Tam ekran pencere taşınmaz. İzin yoksa "İzin gerekli", 2.3.)
   Donan uygulama: Terminal'de `kill -STOP <pid>` (pid: `pgrep -x TextEdit`), iPad'den o uygulamayı
   başka ekrana taşı, hemen ardından başka tuşlara bas. Beklenen: diğer tuşlar gecikmeden çalışır,
   taşıma ~2 sn içinde başarısız olur. Sonra `kill -CONT <pid>`.
4. **Öne getir**. Beklenen: uygulama öne gelir, menü açık kalır. **‹ Geri**: listeye döner.
5. TextEdit'e bir şey yaz (kaydetme), iPad'den **Kapat**. Beklenen: uygulama "kaydedilsin mi?" diye
   sorar (zorla kapanmaz); kaydedilecek şeyi olmayan uygulama kapanır ve iPad listeye döner.
   Finder'da **Kapat** soluk.
6. Menü açıkken uygulamayı Mac'ten ⌘Q ile kapat. Beklenen: başlıkta "Kapandı", menü tuşları soluk,
   basınca bir şey olmaz; **‹ Geri** çalışır.
7. `app.open` tuşuna `"display": "LG"` (ya da `"builtin"`) ekle ([config.md](config.md)). Beklenen:
   uygulama açılır ve penceresi o ekrana gider; ekran bağlı değilse yalnızca açılır, hata yok.

**Ses ›** (Mixr açık; Müzik'te şarkı, tarayıcıda video çal):

1. Sayfayı aç. Beklenen: ses çalan her uygulama bir sütun (en fazla 4, **Daha ›**): uygulama ikonu,
   fader, **Sessiz**, çıkış cihazı tuşu; en sağda sistem çıkışı ve **‹ Geri**. Fader Denetim Merkezi
   gibi, alttan ses seviyesi kadar dolu; yüzde ve ad okunur.
2. Bir fader'ı sürükle. Beklenen: dolgu parmağı izler, yalnızca o uygulamanın sesi değişir.
3. **Sessiz**. Beklenen: uygulama susar, tuş **Sesi aç** olur, fader'da "Sessiz".
4. Videoyu duraklat. Beklenen: sütun yerinde kalır, "Çalmıyor" yazar, soluk; tarayıcıyı kapatınca
   sütun gider.
5. Müzik sütununun alt (çıkış) tuşu. Beklenen: menü: **Oynat/Duraklat** ("Çalıyor" rozeti), **Sessiz**,
   **Sistem çıkışı** ve bağlı cihazlar (seçili olanda "Seçili"). Bir cihaz seç: ses oraya geçer,
   **menü açık kalır**, "Seçili" kayar. **Oynat/Duraklat** ve **Sessiz** de menüde bırakır. İlk
   seferde macOS "Müzik'i denetlemek istiyor" der: **İzin Ver**.

### 2.8 Pano: Claude Code

Önce 1.6 tamam olsun. iPad'de **Pano** sayfası.

**Limitler, oturumlar, token:**

1. Veri yokken. Beklenen: limit kutuları "Veri bekleniyor", oturumlar "Aktif oturum yok", token
   "Veri bekleniyor", bağlantı kutusu "Yerel ağ" ve "N eşleşmiş cihaz". Kutulara dokunmak bir şey yapmaz.
2. Köprüyü Claude Code olmadan dene (5 saatlik %42, haftalık %61):

   ```sh
   now=$(date +%s); printf '{"session_id":"deneme-1","cwd":"/gizli/yol","model":{"display_name":"Opus 5.5"},"cost":{"total_cost_usd":3.12},"context_window":{"used_percentage":38},"rate_limits":{"five_hour":{"used_percentage":42,"resets_at":%d},"seven_day":{"used_percentage":61,"resets_at":%d}}}' $((now+8400)) $((now+259200)) | ~/Library/Application\ Support/deckOS/bin/deckos-claude-bridge
   ```

   Beklenen (2-3 sn): 5 saat "%42" ve "Sıfırlanma …", haftalık "%61", oturumlar "1 aktif · Opus 5.5" ve
   "Bağlam %38 · $3,12". "/gizli/yol" ya da "deneme-1" hiçbir yerde yazmaz.
   `ls -la ~/Library/Application\ Support/deckOS/claude/`: klasör `drwx------`, dosya `-rw-------`.
   Temizle: `rm ~/Library/Application\ Support/deckOS/claude/deneme-1.json`.
3. Gerçek Claude: `cd ~/deckOS && claude`, kısa bir soru sor. Beklenen: 2-3 sn içinde oturum kutusu
   "1 aktif · model" ve bağlam/maliyet; Pro/Max'te limit kutuları claude.ai > Ayarlar > Kullanım ile
   aynı yüzdeyi gösterir. Terminaldeki status line eskisi gibi görünür. İkinci `claude`: "2 aktif".
   Oturumlar kapanınca limitler kalır, 10 dk sonra "Aktif oturum yok".
4. Tempo çentiği (5 saat ve haftalık). Beklenen: göstergenin üstünde ince beyaz çentik (pencerenin geçen
   kısmı), altında "Bu hızla yeter" (gri) ya da "Bu hızla HH:MM civarı dolar" (kırmızı; gösterge çentiği
   geçmişse kırmızı). Pencere yeni başladıysa (ilk %5: 5 saatlikte 15 dk, haftalıkta ~8 saat) ya da kullanım %1'in altındaysa çentik yok.
5. Token/dk: `lsof -nP -iTCP:4318 -sTCP:LISTEN` yalnızca `127.0.0.1:4318` göstermeli (`*:4318` olmamalı).
   Claude'da birkaç soru sor. Beklenen: ~15 sn içinde büyük sayı (ör. "13,8 bin"), altında "çıktı … ·
   önbellek …", grafik yükselir; bir dk boşta kalınca sayı 0'a iner. Dış istekler reddedilir:
   `curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: evil.example' -H 'Content-Type: application/json'
   -d '{}' http://127.0.0.1:4318/v1/metrics` → `421`; `Content-Type: text/plain` → `415`;
   `/v1/traces` → `404`; Mac'in LAN IP'siyle `:4318` → bağlanamaz.

**Oturum listesi ve detay:**

6. Yeni `claude` oturumu. Beklenen: "1 boşta", satırda klasör adı ve süre; soru sorarken "çalışıyor"
   (turuncu), bitince boşta (gri). İzin isteyen bir şey iste: "1 bekliyor", satır kırmızı ve en üstte;
   izin verince çalışıyora döner. `/exit`: satır kaybolur. DeckHost kapalıyken Claude Code normal
   çalışır, hata vermez.
7. Bir satıra dokun. Beklenen: alttan sayfa: başlık klasör adı; Durum, Başladı, Son etkinlik, Model,
   Bağlam, Tahmini maliyet, Token (Giriş / Önbellek / Çıkış). Gelmemiş değerin satırı yok. Araç adı,
   komut ya da yol **görünmez**. **Bitti** kapatır. Satırın üstünden yana kaydırmak sayfa açmaz.

**İzin kartı** (1.6 adım 4 açık; `claude --permission-mode default` ile başlat, her adımda "Şu komutu
Bash ile çalıştır: …" de):

8. Kurulum: `ls -l ~/Library/Application\ Support/deckOS/run/`: klasör `drwx------`, `claude.sock`
   `srw-------`; panelde "Claude izin soruları kapalı: …" yok.
9. `touch /tmp/deckos-izin-1.txt`. Beklenen: iPad'de hangi sayfada olursan ol ortada kart: `klasör · Bash`,
   sağda 60 sn'den geri sayım, komut eş aralıklı yazıyla; uyarı sesi. **İzin ver** yaklaşık yarım sn
   sonra etkinleşir; bas: kart kapanır, komut çalışır. `touch /tmp/deckos-izin-2.txt` + **Reddet**:
   Claude "iPad'den reddedildi" der, dosya yok.
10. Write aracı ya da `echo 'düzeltme' > /tmp/x`. Beklenen: **İzin ver yok**, yalnızca **Reddet**;
    "Dosya değişikliği: Mac'te onayla" / "Özel karakter: Mac'te onayla". Terminalden onaylarsan kart
    kendiliğinden kapanır. WebFetch `https://example.com/`: İzin ver var; `https://user@example.com/`:
    "Adres doğrulanamadı: Mac'te onayla".
11. Süre ve kuyruk. Hiçbir şeye basma: 60 sn'de kart kapanır, terminal normal soruyu sorar (kart
    açıkken terminal sorusunu hemen göstermeyebilir, security.md 5.5 açık noktası; gördüğünü not et).
    İki oturumda iki soru: kartta "1/2"; ilkini cevapla, ikincisi gelir, İzin ver yine yarım sn bekler.
12. Kart açıkken iPad'i ana ekrana al, uygulama değiştiriciyi aç. Beklenen: önizlemede kart görünmez;
    dönünce kart kalan süresiyle gelir. Cihaz kutusunu ya da paneldeki anahtarı kapatmak kartı hemen
    kapatır, terminal sorar. DeckHost kapalıyken terminal **hemen** sorar. VPN'deki iPad'e kart gitmez.
    Temizlik: `rm -f /tmp/deckos-izin-*.txt`.

### 2.9 Şimdi Çalıyor

Kart "Saat" yığınında (ilk kutu) ve "Müzik" sayfasında. Müzik (Apple Music), varsa Spotify.

1. Müzik ve Spotify kapalıyken. Beklenen: "Çalan yok", "Müzik ya da Spotify", düğmeler soluk; **Oynat**'a
   basmak Müzik'i **açmaz**.
2. Müzik'te şarkı çal (macOS "Müzik'i denetlemek istiyor" derse **İzin Ver**). Beklenen: kapak, ad,
   sanatçı, uygulama ikonu, ilerleme çubuğu ve süreler, arka planda kapağın bulanık rengi; süre Mac'teki
   Müzik'le ±1 sn aynı.
3. ⏸, ⏭, ⏮. Beklenen: duraklar/devam eder; yeni şarkı 1-3 sn'de gelir; ⏮ başa ya da öncekine döner.
   Mac'te sar/duraklat: kart en geç 3 sn'de uyar. Başka sayfaya geçip dönmek süreyi bozmaz.
4. Çalmayı durdur ya da Müzik'ten çık, 30 sn bekle. Beklenen: "Çalan yok"; Müzik kendiliğinden açılmaz.
5. "Müzik" sayfası (5×3 tek kutu). Beklenen: tam ekran oynatıcı: solda büyük kapak, sağda ad ve
   "Sanatçı — Albüm", ilerleme, büyük ⏮ ⏸ ⏭.
6. Sistem Ayarları > Gizlilik ve Güvenlik > Otomasyon > DeckHost > Müzik'i kapat: çalarken bile
   "Çalan yok"; aç: 15 sn'de geri gelir.
7. Spotify, Müzik duraklatılmışken çalınca kart Spotify'a geçer ve düğmeler onu yönetir; Müzik'i
   çalınca Müzik'e döner.

### 2.10 Hava durumu

Mac internete bağlı olmalı. "Kartlar" sayfası (2×3 büyük kutu) ve "Saat" yığını.

1. Birkaç sn içinde (önce "Veri bekleniyor") İstanbul gelir. Beklenen: büyük kutuda şehir, sıcaklık,
   durum, Y/D, "Şimdi" ve 5 saatlik şerit, "Bugün" ve 6 günlük liste (renkli aralık çubuğu); 3×2
   kutuda saatlik şerit, gün listesi yok; küçük (2×1) kutuda tek satır ("9° · Parçalı bulutlu").
   Değerler telefondaki Hava ile ±1-2° uyuşur.
2. Panel > **Hava durumu**. Beklenen: **Şehir** kutusunda "İstanbul", altında "Open-Meteo'dan, 30
   dakikada bir". `Ankara` yaz, Return: kutular "Veri bekleniyor", birkaç sn'de Ankara.
   `Asdfgh`: panelde "Şehir bulunamadı: Asdfgh". Kutuyu boşalt: "İstanbul" geri yazılır.

### 2.11 Takvim

Takvim'e önümüzdeki 48 saate 2-3 etkinlik ekle (biri 30 dk sonra, biri yarın, biri tüm gün).

1. DeckHost'ta "takviminize erişmek istiyor" çıkar: **İzin Ver**. Beklenen (geniş kutu): solda gün adı
   ve büyük gün numarası, kırmızı geri sayım ("25 dk sonra"); sağda en fazla 3 etkinlik, takvim
   renginde çubuk, saat ("22:25 – 22:55", "Yarın · 09:30 – 10:00", "Tüm gün"). Etkinlik yoksa
   "Yaklaşan etkinlik yok".
2. Etkinliği değiştir/sil, iptal et ya da daveti reddet. Beklenen: birkaç sn'de güncellenir; iptal ve
   reddedilen görünmez; geri sayım dakikada bir azalır.
3. VPN'den bağlı iPad'de (2.16) etkinlik adları "Etkinlik" olur; saatler ve geri sayım kalır, yerel
   ağdaki iPad adları görmeye devam eder.
4. Sistem Ayarları > Gizlilik ve Güvenlik > Takvimler > DeckHost'u kapat, DeckHost'u yeniden başlat.
   Beklenen: "Takvim izni gerekli". Aç.

### 2.12 Sistem ve en çok CPU

"Durum" sayfası.

1. Birkaç sn'de dört kutu dolar, her birinde çizgi grafik (CPU ve GPU yeşil, bellek mavi, ağ turuncu;
   son 2 dakika, 2 sn'de bir kayar). Etkinlik Monitörü ile karşılaştır: CPU "%14" ve "Kullanıcı %9 ·
   Sistem %5"; bellek "21,2 GB" / "64,0 GB içinden" (Kullanılan Bellek); ağ "↓ … KB/s" "↑ …";
   GPU Pencere > GPU Geçmişi ile kabaca aynı ("Veri yok" yazarsa o Mac GPU değerini bildirmiyor).
2. Yük ver (büyük indirme, 4K video). Beklenen: ağ ve GPU çizgisi yükselir. VPN açıksa ağ hızı
   Etkinlik Monitörü'nün iki katı olmamalı.
3. **En çok CPU** (sağ sütun). Beklenen: ~10 sn içinde en fazla 5 uygulama: ikon, ad, mavi çubuk,
   yüzde (Mac'in toplam işlemcisine göre, küçük görünebilir). Ağır bir şey çalıştır (Safari'de video,
   derleme): birkaç döngüde o uygulama yukarı çıkar. Arka plan süreçleri ve Dock'ta görünmeyenler yok.

### 2.13 Saat ve akıllı yığın

"Saat" sayfası: solda saat kutusu, sağda yığın (Müzik, Claude oturumları, Hava).

1. Saat. Beklenen: kartsız, duvar kâğıdı üstünde Türkçe tarih ("Perşembe 11 Aralık") ve büyük saat
   (iPad'in saatiyle aynı, 24 saat). Claude'da soru sor: en geç 1 dk'da tarihin yanında "· ✦ %NN"
   (5 saatlik kutudaki yüzde; tempodan öndeyse turuncu). Müzik çalınca "· ♪ Şarkı adı"; duraklatınca
   kaybolur. Bekleyen soru varsa kırmızı "⚠ 1 oturum bekliyor" ("⚠ 1 izin bekliyor" iPad'den izin açıksa).
   Sığmayan öğeler sondan gizlenir, satır iki satıra taşmaz.
2. Yığın. Beklenen: sağda tek kutucuk (ilki, Müzik), sağ kenarda 3 dikey nokta. Yukarı kaydır: Claude
   oturumları, sonra Hava; son kutuda bir şey olmaz (sarmaz); aşağı kaydırınca geri gelir. Kaydırırken
   Mac'te hiçbir şey olmaz.
3. Müzik kartında **Duraklat**'a dokun: müzik durur; düğme olmayan yere dokunmak bir şey yapmaz.
   Düğmenin üstünden başlayıp yukarı kaydır: müzik durmaz, yığın döner.
4. Kendiliğinden öne gelme: müziği durdur, yığını Hava'ya çevir, 15 sn dokunma, müziği başlat.
   Beklenen: yığın birkaç sn'de Müzik'e döner. Hava'dayken 15 sn dolmadan başlatırsan son dokunuştan
   15 sn sonra döner; müzik zaten çalarken Hava'da kalır. Bekleyen Claude oturumu da yığını oturumlara
   çevirir.
5. Yığına tek kutucuk bırak (Claude ve Hava'yı sil), **Yeniden yükle**. Beklenen: panelde "Yığın
   kurallara uymuyor (saat sayfası, sag)…"; iPad eski yapılandırmayla sürer. Yedekten geri al.

### 2.14 Otomatik sayfa, boşta ana sayfa, gece saati

1.8'deki `autoPages` ve `idleHomeMinutes: 1` ayarlarını ekle, **Yeniden yükle**. iPad ilk sayfada,
15 sn dokunma.

1. Mac'te Safari'ye geç. Beklenen: 1-2 sn'de iPad "Durum" sayfasına geçer ve kısa bir "tink" çalar.
   Finder'a geç: önceki sayfaya döner.
2. İPad'e dokun, hemen Safari'ye geç. Beklenen: iPad hemen geçmez, son dokunuştan 15 sn sonra geçer.
   Safari öndeyken kendin başka sayfaya geçersen, Finder'a geçince senin sayfanda kalır.
3. Kendi bastığın sayfa tuşu ve kaydırma "tink" çalmaz (yalnızca tık). Uygulamayı arka plana alıp
   açarken de çalmaz.
4. Müzik çal (Safari önde değilken). Beklenen: iPad "Müzik" sayfasına geçer; durdurunca döner.
5. Claude bir izin/soru için bekleyince "Pano"ya geçer.
6. Boşta ana sayfa: 2. sayfaya geç, 1 dk dokunma (Safari önde değil, müzik çalmıyor). Beklenen: ilk
   sayfaya döner. (Varsayılan 5 dk; `0` kapatır.)
7. Gece saati (22:00-07:00 arası): 2 dk dokunma. Beklenen: siyah zeminde kısık kırmızımsı tarih ve
   büyük saat; birkaç noktayı kayar. Saate dokun: deck döner ve dokunduğun yerdeki tuş **çalışmaz**.
   Claude izin kartı gelirse saat kalkar. Şarjdayken ve bağlıyken iPad ekranı kararmaz; şarjdan
   çıkınca normal Otomatik Kilit çalışır.

### 2.15 Mac paneli, Girişte aç, güncelleme

1. Menü çubuğu simgesi. Beklenen: "deckOS" ve "N iPad bağlı" (yoksa "Dinleniyor"/"Eşleşmiş cihaz yok");
   gruplar: Cihazlar, Uzaktan erişim, Ekranlar (adlar, Mac ekranı "(builtin)"), Hava durumu, Claude Code
   köprüsü, Girişte aç; altta **Yapılandırmayı aç…**, **Yeniden yükle ⌘R**, **deckOS’tan çık ⌘Q**.
   VPN anahtarı açılınca altında "Uzak adres: 100.x.y.z" ve "Uzaktan bağlantılarda betikler kapalı."
2. config.json'ı boz (virgül sil), **Yeniden yükle**. Beklenen: panelde "config.json yüklenmedi", neden
   ve **Düzenle…**; iPad eski yapılandırmayla sürer.
3. **Girişte aç**. Beklenen: deckOS bir kez kapanıp açılır (menü simgesi 1-2 sn kaybolur), not
   "Girişte ve çökerse deckOS kendiliğinden açılır."; Giriş Öğeleri'nde DeckHost var; Mac yeniden
   başlayınca deckOS açılır, iPad bağlanır. Giriş Öğeleri'nden elle kapatırsan **Ayarlar…** çıkar.
   (Yalnızca `/Applications`'taki kopyada.)
   - Çökme: Terminal'de `pkill -KILL -x DeckHost`. Beklenen: ~10 sn içinde deckOS kendiliğinden
     açılır, iPad yeniden bağlanır.
   - **deckOS’tan çık ⌘Q**. Beklenen: kapalı kalır. Finder'dan açınca açılır; sonra yine
     `pkill -KILL -x DeckHost` ile yeniden açıldığını gör.
   - Anahtarı kapat. Beklenen: deckOS bir kez kapanıp açılır; `pkill -KILL -x DeckHost` sonrası
     artık açılmaz (Finder'dan aç).
4. `~/deckOS/scripts/install-host.sh --update`. Beklenen: derler, imzalar, notarize eder, DeckHost'u
   kapatıp kurar ve açar; iPad birkaç sn kopar, kendiliğinden bağlanır; eşleşme ve izinler kalır.

### 2.16 Uzaktan erişim (VPN)

1.7 tamam, Mac'te `lsof -nP -iTCP:48590 -sTCP:LISTEN` DeckHost'u göstermeli.

1. iPad'de Wi-Fi'ı kapat (hücresel), Tailscale açık kalsın. Beklenen: "Mac aranıyor…" → ~2 sn sonra
   "Bağlanılıyor…" → **Bağlı**. Uygulama, medya ve sayfa tuşları çalışır; Pano bağlantı kutusu "VPN".
2. Mac'te VPN anahtarını kapat. Beklenen: uzaktaki iPad hemen kopar ve bağlanamaz. iPad'de Tailscale'i
   kapat: "Mac'e bağlanılamıyor". Yanlış bir Tailscale cihazının adresini yaz: bağlanmaz (sertifika
   sabitleme).

### 2.17 Claude'a sabit cevap (channels)

Bir kez: panelde **Claude'a cevaplara izin ver** satırında **Kur…**; panodaki iki satırı Terminal'de
çalıştır (`claude mcp add …` ve `alias claude-deck=…`), alias'ı `~/.zshrc`'ye de ekle. Anahtarı aç,
Cihazlar listesinde iPad'in altındaki **Claude'a cevap verebilir**'i işaretle. `config.json`'da bir
sayfaya ekle, **Yeniden yükle**:

```json
{ "controlID": "devam", "kind": "key", "col": 0, "row": 0, "title": "Devam",
  "action": { "type": "claude.reply", "text": "Devam et" } },
{ "controlID": "hedef", "kind": "key", "col": 1, "row": 0, "title": "Oturum",
  "action": { "type": "claude.target" } }
```

1. Bir proje klasöründe `claude-deck`. Beklenen: açılışta development channels onayı; onaylayınca
   panelde "1 oturum bağlı"; iPad'de **Devam** tuşunda `→ <klasör adı>`. `ps -o ppid= -p $(pgrep -f
   'DeckHost --claude-channel')` çıktısı `claude` sürecinin pid'i olmalı (`ps -p <pid> -o comm=`).
2. Claude boştayken **Devam**'a bas. Beklenen: terminalde `<channel source="deckos">Devam et` görünür,
   Claude hemen devam eder.
3. Claude uzun bir iş yaparken bas. Beklenen: mesaj tur bitince okunur; 3 sn içinde ikinci basış
   gitmez.
4. Claude bir izin sorusu (ya da çoktan seçmeli soru) açmışken bas. Beklenen: soru terminalde açık
   kalır, cevap sayılmaz; soruyu cevaplayınca mesaj sonra okunur.
5. İkinci bir klasörde ikinci `claude-deck`. Beklenen: hedef yeni oturum; **Oturum** tuşu "2 oturum"
   der, basınca hedef değişir ve **Devam** yeni klasörü gösterir. Bir oturumdan çık (`/exit`):
   panel "1 oturum bağlı", hedef kalan oturuma döner.
6. Düz `claude` ile açılan oturum aday olmaz. Anahtarı kapat: tuşlar "Mac'te kapalı", basılamaz.
   iPad'in işaretini kaldır: basış hata verir. VPN'den bağlıyken: basış hata verir.
7. DeckHost'tan çık, 10 sn sonra aç. Beklenen: oturumlar ~5 sn içinde yeniden bağlanır.

## 3. Sorun giderme

- **iPad "Mac aranıyor…"da kalır:** Aynı Wi-Fi mi (misafir ağlar cihazları ayırır)? iPad'de Ayarlar >
  Gizlilik ve Güvenlik > Yerel Ağ > deckOS açık mı? Panelde "Dinleniyor" ya da "N iPad bağlı" mı?
- **"Bulunan Mac'in kimliği eşleşmiyor…":** Mac'in anahtarı değişti (yeni imza, silinmiş anahtar) ya da
  başka bir cihaz Mac gibi davranıyor. Mac'e yeni sürüm kurduysan yeniden eşleştir (aşağıda)
- **"Mac bu iPad'i tanımıyor":** iPad Mac'ten kaldırılmış: yeniden eşleştir (aşağıda)
- **"Bulunan Mac eşleşilen Mac değil":** Ağda aynı adlı başka bir deckOS var; doğru Mac'in açık olduğundan
  emin ol, gerekirse unutup eşleştir
- **Tuşlar "İzin gerekli":** Sistem Ayarları > Gizlilik ve Güvenlik > Erişilebilirlik'te DeckHost'u aç; hâlâ
  yazıyorsa **–** ile sil, panelde **İzin ver…**. Kapat/yeniden başlat/oturumu kapat için Otomasyon izni
- **Tuşlar sönük, rozetsiz:** Bağlantı yok ya da eylem henüz desteklenmiyor (`url.open`, `system.volume`,
  `system.mute`, betikler)
- **Mixr kontrolleri "Mixr kapalı":** Mixr açık mı? `control.sock` var mı (1.4)? Eski sürümse kurulum
  komutuyla güncelle
- **Pano'da "Veri bekleniyor":** Köprü ayarı `~/.claude/settings.json`'da mı (1.6), `claude` yeniden
  başlatıldı mı? Limitler yalnızca Pro/Max'te ve bir oturumun ilk yanıtından sonra gelir
- **Panelde "config.json yüklenmedi":** Nedeni satırda yazar; satırdaki **Düzenle…** ile düzelt, **Yeniden yükle**.
  Eski yapılandırma çalışmayı sürdürür
- **Panelde "Claude izin soruları kapalı: …":** Soket kurulamadı (`run/` klasörü ya da yol uzunluğu); nedeni
  satırda. Terminal soruyu eskisi gibi sorar
- **Uzaktan "Bağlanılıyor…"da kalır:** Mac'te VPN anahtarı açık mı, adres görünüyor mu, iPad'deki adres
  doğru mu, iki cihaz da Tailscale'de mi, `lsof -nP -iTCP:48590 -sTCP:LISTEN` DeckHost'u gösteriyor mu

Günlükler (Konsol'da ya da Terminal'de):

```sh
log stream --predicate 'subsystem == "com.efegunay.deckos.host"' --level info
```

Claude izin kartı için kategoriyi daralt: `AND category == "claude-permission"`. Yeniden eşleştirme:
iPad'de Ayarlar > **Bu Mac'i unut** > **Unut**, Mac'te **Cihaz eşleştir…** ile QR'ı okut, sonra Mac
panelinden eski iPad kaydını kaldır.
