# deckOS kurulum ve test rehberi

Bu rehber DeckHost'u (Mac) ve DeckRemote'u (iPad) kaynaktan kurar ve Aşama 2-5'in her
özelliğini adım adım dener. Henüz hazır indirme yok, iki uygulama da Xcode ile derlenir. Biçim
ayrıntıları: [config.md](config.md); güvenlik kuralları: [security.md](security.md).

## 0. Gerekenler

| Ne | Neden |
|---|---|
| macOS 14.2 ya da daha yeni bir Mac | DeckHost ve Mixr bunu ister |
| Xcode 16 ya da daha yeni (App Store) | İki uygulamayı derlemek; bir kez açıp kurulumu bitirmesini bekle |
| iPadOS 17 ya da daha yeni bir iPad ve USB kablosu | DeckRemote'u ilk kez yüklemek için |
| Apple hesabı (Xcode → Settings → Accounts'a ekli) | iPad'e yüklemek için imza. Ücretsiz hesapla yüklenen uygulama 7 günde çalışmaz olur; ücretli hesapla 1 yıl |
| Homebrew | XcodeGen kurmak için |
| Aynı Wi-Fi | Mac ve iPad yerel ağda birbirini görmeli |
| (Aşama 5 için) Tailscale, Mac ve iPad'de aynı hesapla | Uzaktan erişim testi |

## 1. Kaynak kodu ve araçlar

Terminal'de:

```sh
brew install xcodegen
git clone https://github.com/efegunay/deckOS.git
cd deckOS
xcodegen generate
```

`xcodegen generate` `deckOS.xcodeproj`'u üretir (repoda yok). Kodu sonra güncellediğinde
(`git pull`) bu komutu yeniden çalıştır.

`xcodebuild` "developer directory" hatası verirse:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

## 2. İmza ayarı (bir kez, her `xcodegen generate`'ten sonra tekrar)

1. `open deckOS.xcodeproj`
2. Soldaki listede en üstteki **deckOS** projesine tıkla, **TARGETS** altında **DeckHost**'u seç.
3. **Signing & Capabilities** sekmesi: **Automatically manage signing** açık, **Team** olarak
   kendi hesabını seç.
4. Aynısını **DeckRemote** için yap.

`xcodegen generate` takım seçimini siler; yeniden ürettiysen bu adımı tekrarla.

## 3. Mixr'ı kur ya da güncelle (Mixr tuşları için)

Mixr tuşları, fader ve döner için Mixr'ın yerel API'li sürümü gerekir (Mixr PR #11). Kurulu
Mixr'ı aynı komutla güncellersin:

```sh
curl -fsSL https://raw.githubusercontent.com/efegunay/mixr/main/scripts/install.sh | bash
```

Mixr açılınca menü çubuğundaki simgesinden **Allow Access** ile ses yakalama iznini ver. Mixr
açıkken API soketi şurada olmalı:

```sh
ls -l ~/Library/Application\ Support/Mixr/control.sock
```

Çıktı `srw-------` ile başlamalı (yalnızca senin kullanıcın).

## 4. DeckHost'u Mac'te çalıştır

1. Xcode'da üstteki şema seçicide **DeckHost** ve hedef olarak **My Mac**'i seç, **Run** (⌘R).
2. Pencere açılmaz; menü çubuğunda ızgara simgesi (deckOS) belirir. Menüde
   "deckOS: Eşleşmiş cihaz yok" yazar.
3. İlk açılışta host anahtarı Keychain'de oluşturulur. macOS "DeckHost anahtarı kullanmak
   istiyor" diye sorarsa **Her Zaman İzin Ver**'i seç.
4. Örnek yapılandırma `~/Library/Application Support/deckOS/config.json`'a yazılır (iki sayfa:
   "Ana" ve "Medya").
5. Erişilebilirlik izni: kısayol, medya tuşları ve ekran kilidi bunu ister. macOS ilk açılışta
   sorar. Sormazsa menüden **Erişilebilirlik izni ver…** ile Sistem Ayarları'nda DeckHost'u aç.

Not: Xcode'dan her yeni derleme macOS'a "başka bir uygulama" gibi görünebilir. Tuşlar
"İzin gerekli" yazmaya devam ederse Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik'te
DeckHost'u **–** ile sil ve menüden yeniden izin ver.

Kalıcı kullanım için (Xcode açık kalmasın): Xcode'da **Product → Archive**, sonra
**Distribute App → Custom → Copy App** ile `DeckHost.app`'i `/Applications`'a kopyala ve oradan
aç. Girişte açılması için: Sistem Ayarları → Genel → Giriş Öğeleri → **+** → DeckHost.

## 5. DeckRemote'u iPad'e yükle

1. iPad'i kabloyla Mac'e bağla, iPad'de "Bu bilgisayara güven"i onayla.
2. iPad'de Geliştirici Modu'nu aç: Ayarlar → Gizlilik ve Güvenlik → **Geliştirici Modu** → aç,
   iPad yeniden başlar, açılınca **Aç**'ı onayla. (Seçenek görünmüyorsa önce 3. adımı dene;
   Xcode cihazı görünce seçenek belirir.)
3. Xcode'da şema **DeckRemote**, hedef olarak iPad'ini seç, **Run**.
4. Ücretsiz Apple hesabıyla ilk açılışta iPad "Güvenilmeyen Geliştirici" der: Ayarlar → Genel →
   **VPN ve Cihaz Yönetimi** → geliştirici sertifikan → **Güven**. Sonra uygulamayı tekrar aç.
5. İlk açılışta iPad **Yerel Ağ** izni sorar: **İzin Ver**. (Reddettiysen: Ayarlar → Gizlilik ve
   Güvenlik → Yerel Ağ → deckOS.)

İlk yüklemeden sonra kablo gerekmez; Xcode aynı Wi-Fi'de iPad'e kablosuz da yükleyebilir.

## 6. Eşleştir (Aşama 2)

1. Mac'te menüden **Yeni cihaz eşleştir…**: QR'lı bir pencere açılır (2 dakika geçerli, tek
   kullanımlık).
2. iPad'de **Kodu okut**, kamera izni ver ve QR'ı okut.
3. iPad ve Mac aynı 6 haneli kodu gösterir. Aynıysa Mac'te **Ekle**.
4. Beklenen: Mac'te "“iPad adı” eşleşti.", menüde "deckOS: Dinleniyor"; iPad'de üstte **Bağlı**
   ve "Ana" sayfasının tuşları.

Olumsuz denemeler (güvenlik):

- QR'ı 2 dakikadan sonra okut: iPad "Kodun süresi dolmuş" ya da "eşleştirme kapalı" der.
- Kodlar eşleşirken Mac'te **Reddet**: iPad "Eşleştirme reddedildi" der; aynı QR bir daha
  çalışmaz.
- Mac'te **Cihazlar → Kaldır: iPad adı**: iPad hemen bağlantıyı kaybeder ve "Mac'e
  bağlanılamıyor" der (başka eşleşmiş cihaz yoksa Mac dinlemeyi de bırakır). Başka bir cihaz
  eşleşmiş kaldıysa iPad "Mac bu iPad'i tanımıyor. Yeniden eşleştir." der. Sonra iPad'de
  **Bu Mac'i unut** ile baştan eşleştir.

## 7. Temel eylemler (Aşama 3)

"Ana" sayfasında dene:

| Tuş | Beklenen |
|---|---|
| Safari, Finder, Notlar, Müzik, Hesap Makinesi | Uygulama açılır ya da öne gelir |
| Spotlight | Spotlight açılır (⌘Space) |
| Ekran görüntüsü | Ekran görüntüsü aracı (⇧⌘4) |
| Ekranı kilitle | Mac kilitlenir |
| Uyku | Mac uyur |

- Erişilebilirlik iznini kapat: Spotlight, Ekran görüntüsü ve Ekranı kilitle tuşları 1-2 saniye
  içinde "İzin gerekli" yazar ve basılamaz. İzni açınca kendiliğinden geri gelir.
- Mac'te onay: `config.json`'a geri alınamayan bir sistem eylemi ekle (bölüm 11'deki yöntemle),
  ör. `{ "controlID": "kapat", "kind": "key", "col": 2, "row": 2, "title": "Kapat",
  "action": { "type": "system", "action": "shutDown" } }`. Tuşa basınca Mac'te "çalıştırılsın mı?"
  penceresi açılır; **Vazgeç** (ya da 30 s beklemek) hiçbir şey yapmaz.
- Apple Shortcuts: Kestirmeler'deki bir kestirmeyi
  `{ "type": "shortcuts.run", "name": "Kestirmenin adı" }` ile bağla.

## 8. Mixr tuşları (Aşama 4)

1. Mixr açık olsun ve Müzik'te bir şarkı çalsın.
2. `config.json`'a [config.md](config.md)'deki "Mixr eylemleri" örneğini ekle (Müzik sessiz tuşu,
   Müzik fader'ı, sistem sesi döneri). Izgarada boş yerlere koy: fader `col: 4, row: 0,
   rowSpan: 3` istiyorsa o sütundaki tuşları kaldır ya da başka sayfaya koy.
3. Menüden **Yapılandırmayı yeniden yükle** (⌘R).

| Deneme | Beklenen |
|---|---|
| Fader'ı sürükle | Müzik'in sesi değişir; Mixr menüsündeki kaydırıcı da kayar |
| Mixr menüsünden Müzik sesini değiştir | iPad'deki fader aynı değere gelir |
| Sessiz tuşu | Müzik susar, tuşta "Sessiz" rozeti; tekrar basınca açılır |
| Döneri yukarı/sağa çevir | Sistem sesi adım adım artar |
| Müzik'i durdur (ses çalmasın) | Müzik kontrolleri "Çalmıyor" yazar |
| Mixr'dan çık | Mixr kontrolleri "Mixr kapalı" yazar; Mixr'ı açınca en geç 5 s'de geri gelir |

## 9. Sayfalar ve medya tuşları (Aşama 5)

Örnek yapılandırmada "Ana" sayfasının sol alt köşesinde **Medya ›** tuşu var. Daha önce kendi
`config.json`'unu yazdıysan örnek yeniden yazılmaz: dosyayı yedekleyip silersen DeckHost
açılışta yenisini yazar.

| Deneme | Beklenen |
|---|---|
| **Medya ›** | iPad "Medya" sayfasına geçer; üstte sayfa adı ve 2 nokta, ikincisi dolu |
| **‹ Geri** | "Ana" sayfasına döner |
| Müzik'te şarkı çalarken **Oynat/Duraklat** | Duraklar / devam eder |
| **Sonraki**, **Önceki** | Parça değişir |
| **Ses +**, **Ses −**, **Sessiz** | Sistem sesi değişir, ekranda macOS ses göstergesi çıkar |
| Medya sayfasındayken menüden yapılandırmayı yeniden yükle | iPad Medya sayfasında kalır |
| İki iPad varsa birinde sayfa değiştir | Diğeri kendi sayfasında kalır |

Medya tuşları da Erişilebilirlik ister; izin yoksa "İzin gerekli" yazarlar. Sayfalar arasında
kaydırarak geçilmez; geçiş yalnızca sayfa tuşlarıyladır.

## 10. Uzaktan erişim (Aşama 5, Tailscale)

### Hazırlık

1. Mac'e ve iPad'e Tailscale'i kur ([tailscale.com/download](https://tailscale.com/download)),
   ikisinde aynı hesapla giriş yap, ikisi de "Connected" olsun.
2. Mac'te deckOS menüsü → **VPN üzerinden erişime izin ver**'i aç. Menüde
   "Uzak adres: 100.x.y.z" görünmeli (birkaç saniye sürebilir). "Tailscale adresi bulunamadı"
   yazıyorsa Tailscale bağlı değildir.
3. iPad'de üstte **Uzaktan erişim** → bu adresi yaz (ya da Tailscale'deki MagicDNS adını, ör.
   `mac-adi.tailnet-adi.ts.net`) → **Kaydet**. (Bu ayar açıkken yeniden eşleştirirsen QR adresi
   zaten taşır.)

### Port kontrolü (önce bunu dene)

Mac'te Terminal:

```sh
lsof -nP -iTCP:48590 -sTCP:LISTEN
```

DeckHost listede olmalı. Sonra:

1. iPad yerel ağda **bağlıyken** VPN ayarını kapatıp yeniden aç.
2. Menüye bak: "Uzak adres: …" mı, yoksa "Port 48590 kullanımda; uzaktan erişim çalışmaz." mı
   yazıyor? İkincisini görürsen bunu bildir (bilinen bir olasılık). Bu durumda yerel ağ çalışmaya
   devam eder ve host portu 60 s'de bir yeniden dener; iPad uygulamasını kapatıp 1-2 dakika sonra
   menüye yeniden bak.

Portu başka bir uygulama tutuyorsa ne olduğunu görmek için: DeckHost'tan çık, Terminal'de
`nc -l 48590` çalıştır, DeckHost'u aç. Menü "Port 48590 kullanımda" demeli ve iPad yerel ağda yine
bağlanmalı. `nc`'yi Ctrl-C ile kapat; en geç 1 dakikada menü "Uzak adres: …"a döner.

### Evin dışından bağlanma

1. iPad'de Wi-Fi'yi kapat (hücresel ya da başka bir ağ). Tailscale iPad'de açık kalsın.
2. deckOS'u aç: "Mac aranıyor…" → 2 s sonra "Bağlanılıyor…" → **Bağlı**.
3. Bir uygulama tuşuna, medya tuşuna ve sayfa tuşuna bas: hepsi çalışmalı.

Olumsuz denemeler:

- Mac'te VPN ayarını kapat: uzaktaki iPad hemen bağlantıyı kaybeder ve bağlanamaz.
- iPad'de Tailscale'i kapat: "Mac'e bağlanılamıyor".
- Uzak adres yerine yanlış bir Tailscale cihazının adresini yaz: iPad bağlanmaz (sertifika
  sabitleme).
- Kayıtlı uzak adresi silmek için **Uzaktan erişim**'de alanı boşaltıp **Kaydet**.

Betik eylemleri (kabuk, AppleScript) henüz yok; uzaktan bağlantılarda zaten kapalı kalacaklar.

## 11. `config.json` düzenleme

1. Menü → **Yapılandırmayı düzenle…**: dosya varsayılan JSON düzenleyicide açılır (yoksa
   Finder'da gösterilir). TextEdit kullanırsan Düzen → Yazım ve Dil Bilgisi → Akıllı Tırnaklar'ı
   kapat.
2. Kaydet, menüden **Yapılandırmayı yeniden yükle** (⌘R). iPad hemen yeni yerleşimi alır.
3. Hata varsa menüde "config.json yüklenmedi: neden" yazar ve eski yapılandırma çalışmaya devam
   eder.

Not: menüdeki VPN anahtarı dosyayı yeniden yazar (anahtarlar sıralı, düzenli biçimde); dosya o an
okunamıyorsa hiçbir şey yazmaz ve hatayı gösterir.

## 12. Sorun giderme

| Belirti | Ne yap |
|---|---|
| iPad "Mac aranıyor…"da kalıyor | Aynı Wi-Fi mi? iPad'de Yerel Ağ izni açık mı? Mac'te menü "Dinleniyor" mu? Misafir ağları cihazları birbirinden yalıtabilir |
| Mac'te menü "Kapalı" | Eşleşmiş cihaz varken olmamalı; DeckHost'u yeniden aç |
| Tuşlar sönük ve rozetsiz | Bağlantı yok ya da eylem henüz desteklenmiyor (`url.open`, `system.volume`, `system.mute`, betikler) |
| "İzin gerekli" geçmiyor | Bölüm 4'teki Erişilebilirlik notu |
| Mixr kontrolleri "Mixr kapalı" | Mixr açık mı? Soket var mı (bölüm 3)? Mixr Aşama 4 öncesi bir sürümse güncelle |
| "Mac bu iPad'i tanımıyor" ya da kaldırdıktan sonra "Mac'e bağlanılamıyor" | iPad Mac'ten kaldırılmış: iPad'de **Bu Mac'i unut**, yeniden eşleştir |
| Uzaktan "Bağlanılıyor…"da kalıyor | Mac'te VPN ayarı açık mı, menü adres gösteriyor mu, iPad'deki adres doğru mu, iki cihaz da Tailscale'de bağlı mı, port kontrolü (bölüm 10) |

Mac'teki günlükler: Konsol uygulamasında `com.efegunay.deckos.host` alt sistemi ya da Terminal'de

```sh
log stream --predicate 'subsystem == "com.efegunay.deckos.host"' --level info
```
