# deckOS güvenlik tasarımı (v1 taslağı)

Durum: Aşama 0 tasarım belgesi. Mesaj biçimleri [protocol.md](protocol.md) içindedir; bu belge
tehdit modelini, eşleştirmeyi, kimlik doğrulamayı ve ağdan eylem tetiklemenin sınırlarını
tanımlar. İki belge çelişirse bu belge kazanır.

deckOS'ta yerel ağdan gelen bir mesaj Mac'te uygulama açabilir, kısayol tuşu gönderebilir ve
kullanıcının tanımladığı betikleri çalıştırabilir. Eşleştirme zayıfsa bu, yerel ağdaki herkese
Mac'te komut çalıştırma imkanı demektir. Bu yüzden aşağıdaki kurallar "olsa iyi olur" değil,
uygulamanın kabul ölçütüdür.

## 1. Varlıklar

| Varlık | Nerede | Neden önemli |
|---|---|---|
| Mac'te eylem çalıştırma yetkisi | DeckHost | Ele geçirilirse kullanıcı adına kod çalıştırılır. |
| Host TLS özel anahtarı | Mac Keychain | Çalınırsa host taklit edilebilir. |
| Cihaz özel anahtarı | iPad Secure Enclave | Çalınırsa saldırgan eşleşmiş cihaz gibi bağlanır. |
| Eşleşmiş cihaz listesi | Mac, Application Support | Değiştirilirse yabancı cihaz eklenir. |
| Yapılandırma (eylem tanımları, betikler) | Mac, Application Support | Değiştirilirse tuşlara keyfi komut bağlanır. |
| Eşleştirme sırrı | Mac ekranı, QR | 120 s içinde ele geçirilirse cihaz eklenmeye çalışılır. |

## 2. Tehdit modeli

### Saldırganlar

| # | Saldırgan / durum | Ne yapabilir | Karşı önlem |
|---|---|---|---|
| T1 | Aynı yerel ağdaki herhangi bir cihaz | Host portuna doğrudan bağlanır, mesaj gönderir | Cihaz anahtarıyla kimlik doğrulama (bölüm 4.3); doğrulamadan önce yalnızca el sıkışma mesajları (K6) |
| T2 | Ağda ortadaki adam (ARP/DNS sahteciliği, sahte Wi-Fi) | Trafiği okumaya, değiştirmeye çalışır | TLS 1.3 ve QR'daki parmak izine sabitleme (bölüm 4.1) |
| T3 | Sahte Bonjour ilanı | iPad'i kendi sunucusuna yönlendirir | Sabitleme; `hid` eşleşse bile parmak izi tutmazsa bağlantı kesilir, iPad yeniden denemeyi sürdürür (3 başarısız denemeden sonra yalnızca yeniden eşleştirme ipucu gösterir, bölüm 4.1 göç) |
| T4 | QR'ın fotoğrafını çeken kişi | Kendi cihazını eşleştirmeye çalışır | Tek kullanımlık, 120 s geçerli sır; Mac'te ekranda onay ve iki ekranda aynı doğrulama kodu (bölüm 4.2) |
| T5 | Kaybolan ya da çalınan iPad | Eşleşmiş cihaz olarak bağlanır | Mac'ten cihaz iptali (bölüm 4.4); iPad yalnızca tanımlı tuşlara basabilir (K1); Mac'te işaretliyse Claude Code izin sorularını cevaplayabilir (bölüm 5.5) ve Claude'a Mac'te tanımlı sabit cevapları gönderebilir (bölüm 5.16) |
| T6 | Kaydedilmiş trafiği yeniden oynatma | Eski bir "bas" mesajını tekrar gönderir | TLS; bağlantı başına rastgele meydan okuma ve TLS kanal bağlama (bölüm 4.3) |
| T7 | Kötü niyetli ya da bozuk remote istemcisi | Beklenmeyen değer, bilinmeyen kontrol, sel gönderir | Sınırlar, değer kırpma, bilinmeyeni reddetme (K1, bölüm 7) |
| T8 | Paylaşılan kötü niyetli yapılandırma dosyası | İçe aktarılınca tuşlara komut ya da Claude'a talimat bağlar | İçe aktarılan betik ve `claude.reply` eylemleri kapalı gelir (K4); cevap metninde görünmez karakter yok (bölüm 5.16) |
| T9 | Mac'teki başka bir kullanıcı hesabı | Mixr soketine bağlanır | Soket izinleri ve uid kontrolü (bölüm 8) |
| T10 | Gecikmiş paketler, kopan bağlantı | Eski basma geç çalışır ya da tuş basılı kalır | Kuyruksuz teslim ve kopunca `cancel` (K7) |
| T11 | Hizmet engelleme (bağlantı ya da mesaj seli) | Host'u meşgul eder | Bağlantı, boyut, hız ve süre sınırları (bölüm 7) |
| T12 | Mac'te çalışan bir web sayfası ya da başka kullanıcının süreci (Aşama C) | `127.0.0.1:4318`'e sahte değer iter; OBS kapalıyken 4455'i tutup OBS parolasının meydan okuma yanıtını alır; DeckHome soketine bağlanıp ev aksesuarlarını değiştirmeye çalışır | İtme token'ı ve `Host` denetimi (5.11); yanıt yalnızca parolanın tuzlu özetidir, çevrimdışı deneme riski kabul edildi, güçlü parola önerilir (5.12); soket izinleri, uid ve imza denetimi, güvenli aksesuar yok (5.14) |

### Kapsam dışı

- Mac'te aynı kullanıcı hesabıyla çalışan zararlı yazılım: DeckHost'un yapabildiği her şeyi
  zaten kendisi yapabilir. Yine de yapılandırma ve cihaz listesi dosyaları `0600`'dür.
- Mac'te root ya da kilidi açık Mac'e fiziksel erişim.
- İşletim sistemi, Network.framework, CryptoKit ya da Secure Enclave hataları.
- Kilidi açık iPad'i eline alan kişi: tanımlı tuşlara basabilir ve cihaz işaretliyse açık
  Claude Code izin sorularını cevaplayabilir ve Claude'a sabit cevap gönderebilir (T5 iptal ile
  sınırlanır; isteğe bağlı Mac'te onay K8; bölüm 5.5, 5.16).

## 3. Kurallar

Bu kurallar kodda ve incelemede kontrol edilir. Kural numaraları PR'larda ve testlerde anılır.

### K1. Remote yalnızca girdi gönderir

Remote → host yönünde izinli mesajların tam listesi:

- Kimlik doğrulamadan önce: `hello`, `pair.request`, `auth.response`, `ping`, `pong`.
- Kimlik doğrulamadan sonra: `input` (`controlID`, girdi tipi, sayısal değer), `icon.request`
  (ikon hash'leri), `resync` (son revizyon), `prompt.answer` (`promptID`, boolean), `page.request`
  (`next`/`previous`, host'un verdiği gizli olmayan bir `pageID` ya da sabitleme için `pin`
  boolean'ı), `ping`, `pong`.

Eylemi tetikleyen tek mesaj `input`'tur. Tek istisna `prompt.answer`'dır (bölüm 5.5): Mac'te o
anda açık, host'un ürettiği tek kullanımlık bir Claude Code izin sorusuna evet ya da hayır der;
komutu, aracı ya da kuralı taşımaz ve değiştiremez. Komut metni, betik, dosya yolu, URL, uygulama adı ya da
eylem tanımı taşıyan hiçbir mesaj yoktur ve eklenmez. `page.request` eylem değildir: yalnızca o
bağlantının gösterdiği sayfayı değiştirmeyi ister, Mac'te bir şey çalıştırmaz; hangi sayfanın
gösterileceğine host karar verir ve menü (gizli) sayfalarına götürmez (protocol.md 7.3).
`pin` yalnızca host'un o bağlantıyı kendiliğinden taşımasını (otomatik sayfa, boşta dönüş) durdurur
ya da yeniden başlatır; sayfa seçmez, kural taşımaz, kuralları değiştirmez (K2). Bu
listeye ekleme yapan her değişiklik bu belgeyi de günceller. Host bilinmeyen `controlID`'yi, tipi tutmayan girdiyi, aralık dışı ya da sayı
olmayan değeri reddeder.

Dinamik sayfalarda da (bölüm 5.1) remote yalnızca host'un ürettiği bir yuva kimliği
(`deckos.apps.3`) gönderir. Hangi uygulamanın, ekranın ya da ses cihazının kastedildiğini host
kendi listesinden çözer; pid, bundle ID, uygulama adı ya da cihaz UID'si remote'tan hiç gelmez.

### K2. Eylemler yalnızca Mac'te tanımlanır

Eylem tanımları yalnızca Mac'teki yapılandırmada yaşar ve yalnızca Mac'teki arayüzle ya da
dosyayla değişir. v1'de ağ üzerinden yapılandırma değiştiren mesaj yoktur. İleride iPad'den
düzenleme istenirse ayrı bir tasarım ve güvenlik incelemesi gerekir; bu belge güncellenmeden
eklenmez.

### K3. Ağdan gelen veri komuta girmez

- Kabuk eylemleri `Process` ile sabit `executableURL` ve sabit argüman listesiyle çalışır.
  Kullanıcı Mac'te bir satırlık kabuk komutu tanımlarsa `/bin/sh -c` ile çalışabilir, ama bu
  metne ağdan gelen hiçbir değer (fader değeri, döner adımı, cihaz adı) eklenmez, şablon
  yerine koyma yoktur.
- AppleScript eylemleri de aynı kurala uyar: betik metni Mac'tedir, ağdan değer almaz.
- Değer alan eylemler (ses düzeyi gibi) yalnızca tipli yerleşik eylemlerdir; değer sayı olarak
  ilgili API'ye gider (Mixr API'si, sistem sesi), hiçbir zaman metne dönüştürülüp bir komuta
  eklenmez.

### K4. Betik eylemleri açıkça açılır

- "Betik eylemlerine izin ver" (kabuk ve AppleScript) genel ayarı varsayılan olarak kapalıdır;
  açılırken Mac'te uyarı gösterilir.
- İçe aktarılan bir yapılandırmadaki kabuk ve AppleScript eylemleri ile Claude'a sabit cevaplar
  (`claude.reply`, bölüm 5.16) devre dışı gelir; Mac'te liste halinde, tam metinleriyle
  gösterilir ve kullanıcı her birini tek tek açar. İçe aktarma, kod çalıştırmak demektir; Claude'a
  talimat vermek de öyledir.

### K5. Yetki yükseltme yok

DeckHost oturum açmış kullanıcı olarak çalışır. Root ile çalışan yardımcı (privileged helper),
`sudo`, launchd daemon ya da SUID ikili dosya yoktur. Bir gün gerekirse ayrı tasarım ve
CLAUDE.md "Risky areas" kapsamında ek inceleme alır.

### K6. Kimlik doğrulamadan önce dar yüzey

`auth.ok` gelmeden önce host yalnızca K1'deki kimlik doğrulama öncesi mesajları kabul eder;
başka her mesajda bağlantıyı kapatır. Bu aşamada çerçeve sınırı 8 KiB'tır. Süre sınırı
bağlantıdan sonra 10 s'dir; eşleştirme kipi açıkken geçerli bir `pair.request` gelen bağlantı
için süre, Mac'teki onay beklemesini kapsayacak şekilde `pair.request` geldikten sonra en fazla
90 s'dir.

### K7. Kuyruksuz teslim ve takılı tuş yok

Remote bağlantı yokken girdileri biriktirmez; yeniden bağlanınca eski basmaları göndermez.
Bağlantı bir tuş basılıyken koparsa host o tuş için `cancel` uygular. Bitiren olaylar (`up`,
`cancel`, fader `end`) ne hız sınırıyla ne de yerleşim revizyonu kontrolüyle atılır; yerleşim
değişikliği basılı bir kontrolü silerse host ona `cancel`/`end` uygular (protocol.md 6.4).
Bağlantıyı host kapattığında da (heartbeat zaman aşımı, cihazın kaldırılması, protokol ihlali,
bozuk ya da fazla büyük çerçeve) aynısı olur: basılı tuşlar kapanıştan önce bırakılır, tutulan
MIDI notası note-off alır (5.13). Kapanış tek yoldan geçer ve tekrar kapanış bir şey yapmaz;
aynı tuşu başka bir bağlantı hâlâ basılı tutuyorsa onun notası kapanmaz.

### K8. Eylem sınırları

- Bir betik eylemi en fazla 30 s çalışır, sonra sonlandırılır. Aynı eylem çalışırken gelen yeni
  basma yok sayılır. Aynı anda en fazla 4 betik eylemi çalışır.
- Betik çıktısı (stdout/stderr) remote'a gönderilmez; remote yalnızca başarılı/başarısız
  durumunu görür. Çıktı Mac'te günlüğe yazılabilir.
- Her eyleme "Mac'te onay iste" seçeneği konabilir. Açıksa eylem, Mac'teki bildirim
  onaylanınca çalışır. Varsayılan olarak kapalıdır; yalnızca geri alınamayan sistem
  eylemlerinde açık gelir: kapat, yeniden başlat, oturumu kapat, tüm uygulamaları kapat
  (karar 2026-12-10). Betik eylemleri zaten K4 ile ayrıca kilitlidir.
- Onay yalnızca tuşlarda vardır. Fader ve döner hareket boyunca değer gönderir; her değer için
  soru açılmaz. Bu yüzden `confirmOnMac` taşıyan fader/döner yapılandırması yüklenmez, böyle bir
  kontrol (kodda kurulmuş olsa da) hiç çalışmaz ve DeckHost'un çalıştırıcısı da aynı koşulu
  denetler.

## 4. Eşleştirme ve kimlik doğrulama

### 4.1 Host kimliği ve sabitleme

- Host ilk açılışta bir P-256 anahtarı ve kendinden imzalı X.509 sertifikası (10 yıl geçerli)
  üretir. Özel anahtar Keychain'de, senkronize edilmeyen olarak saklanır. Hedef, veri koruma
  Keychain'i (`kSecUseDataProtectionKeychain`) ve
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`'dir. Bu, takım kimliğiyle imzalanmış ve
  `keychain-access-groups` yetkisi (`<takım>.com.efegunay.deckos.host`, project.yml) bir
  provisioning profile ile onaylanmış bir uygulama ister: Developer ID kurulumu
  (`scripts/install-host.sh`) ve aynı takımla Xcode Run. Anahtar imzaya değil bu erişim grubuna
  bağlıdır; aynı takımın her derlemesi aynı anahtarı bulur, iPad'in sabitlemesi güncellemelerde
  bozulmaz. Yetkisi olmayan derleme (imzasız, ad-hoc) `errSecMissingEntitlement` alır ve dosya
  tabanlı giriş Keychain'ine düşer: orada `kSecAttrAccessible` etkisizdir, koruma yalnızca öğenin
  erişim listesidir (yalnızca DeckHost). Bu yedek yol yalnızca yerel geliştirme içindir (bölüm 14).
- Göç (bölüm 14, karar 2026-12-11): giriş Keychain'indeki eski anahtar taşınmaz. Veri koruma
  Keychain'ine geçen ilk Developer ID kurulumu orada yeni bir anahtar üretir; eşleşmiş iPad bir
  kez yeniden eşleşir. iPad üst üste 3 el sıkışmada sabitlenmiş parmak izinden başka bir sertifika
  görürse durum satırında "Bu Mac'i unut" ile yeniden eşleştirmeyi söyler ama denemeyi bırakmaz
  (sahte Bonjour ilanı bağlantıyı kalıcı durduramasın, T3). Otomatik güven yok: yeni anahtara
  yalnızca Mac'te gösterilen QR ile güvenilir. Eski anahtar silinmez: giriş Keychain'inde etiketle
  arama ve silme yapılmaz (bölüm 4.1 dersi); kullanıcı isterse Anahtar Zinciri Erişimi'nden siler.
- Host her açılışta özel anahtarla bir deneme mesajı imzalar ve sertifikadaki anahtarla doğrular.
  Özel anahtar bulunamazsa ya da sertifikayla eşleşmezse kimlik silinip yeniden üretilir (böyle
  bir kimlikle TLS hiç çalışmamıştır, bozulan sabitleme yoktur). Kilitli ya da erişilemeyen
  Keychain ve reddedilen erişim yalnızca menüde gösterilir, anahtar silinmez.
- `fingerprint` = sertifikanın SubjectPublicKeyInfo'sunun SHA-256'sı.
- Remote, `sec_protocol_options_set_verify_block` ile yalnızca bu parmak izini doğrular: zincir
  ve ana bilgisayar adı kullanılmaz, parmak izi tutmazsa bağlantı hemen kesilir. Sabitlenen
  parmak izi remote'ta Keychain'de saklanır.
- Mac'te "Kimliği sıfırla" yeni `hostID` ve yeni anahtar üretir; bütün eşleşmiş cihazlar silinir
  ve yeniden eşleşmelidir.

### 4.2 Eşleştirme

1. Kullanıcı Mac'te "Cihaz eşleştir…"i seçer. Host eşleştirme kipine girer: 120 s, tek
   kullanımlık, 32 bayt rastgele sır `s` üretir. Kip açık değilken `pair.*` mesajları
   `pairing_closed` ile reddedilir.
2. Mac ekranında QR gösterilir:
   `deckos://pair?v=1&hid=<hostID>&fp=<fingerprint>&s=<s, base64url>&exp=<unix saniye>&n=<host adı>`
   (ileride uzaktan erişim için isteğe bağlı `a=<adres>`). Sır yalnızca ekranda görünür; günlüğe,
   panoya ya da dosyaya yazılmaz. Elle girilen kısa PIN v1'de yoktur: parmak izi taşımadığı için
   ortadaki adama açıktır.
3. iPad QR'ı okur, Secure Enclave'de cihaz anahtarı (P-256, dışa aktarılamaz,
   `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) üretir ve `hid`'i Bonjour'da arar.
   Parmak izine sabitlenmiş TLS bağlantısı kurar ve `hello` gönderir.
4. Remote, TLS dışa aktarıcısından (exporter) kanal bağlama değeri alır:
   `cb = TLS-Exporter(label "EXPORTER-deckos-v1", context yok, 32 bayt)`
   (Network.framework: `sec_protocol_metadata_create_secret`).
5. Remote `pair.request` gönderir:
   ```json
   { "type": "pair.request", "id": 2, "body": {
     "hostID": "…", "deviceName": "Efe'nin iPad'i",
     "publicKey": "<X9.63 sıkıştırılmamış, base64url>",
     "proof": "<HMAC-SHA256(s, T_pair), base64url>",
     "signature": "<ECDSA-P256-SHA256(cihaz anahtarı, T_pair), base64url>" } }
   ```
   `T_pair = enc("deckos-pair-v1") ‖ enc(hostID) ‖ enc(publicKey) ‖ enc(cb)`; `enc(x)` = 4 bayt
   büyük-endian uzunluk + `x`'in baytları. Etiketler ve `hostID` UTF-8 metin olarak; `publicKey`
   (X9.63, 65 bayt), `nonce` ve `cb` base64url değil ham baytları olarak girer. Bütün imzalar
   (`pair.request`, `auth.response`) ECDSA-P256-SHA256'nın ham `r ‖ s` biçimidir (64 bayt, DER
   değil), sonra base64url (dolgusuz). Bu kodlama DeckCore'da tek bir fonksiyondur
   (`Transcript`) ve test vektörleriyle sınanır.
6. Host `proof`'u sabit zamanlı karşılaştırır ve imzayı doğrular. Hatalıysa `pairing_rejected`
   döner ve bağlantıyı kapatır. Aynı kaynak adresten 3 hatalı `proof` o adresi eşleştirme
   kipinin sonuna kadar engeller; toplam 10 hatalı `proof` sırrı geçersiz kılar ve kipi kapatır
   (256 bit sır zaten tahmin edilemez; sınır, sırrın sonsuz denenmesini önler). Birden çok
   kaynak adres kullanan biri kipi yine de kapatabilir; bu bilinen bir ödünleşimdir, kullanıcı
   eşleştirmeyi yeniden başlatır ve günlükte denemeler görünür. Host aynı anda tek bir geçerli
   `pair.request` işler; Mac'te onay beklenirken gelen diğerleri `busy` alır.
7. Host Mac ekranında onay ister: cihaz adı ve `cb`'den türetilen 6 haneli doğrulama kodu
   (`HMAC-SHA256(cb, "deckos-sas-v1")`'in ilk 4 baytı mod 10^6). iPad aynı kodu gösterir. Kodlar
   aynıysa kullanıcı Mac'te "Ekle"ye basar. Onay 60 s içinde gelmezse istek reddedilir.
8. Onaylanınca host cihaz kaydını yazar (`deviceID` = açık anahtarın SHA-256'sı, ad, açık
   anahtar, eşleşme tarihi, son görülme), sırrı siler, kipi kapatır ve `pair.accept { deviceID }`
   gönderir. Aynı bağlantıda hemen 4.3'teki kimlik doğrulama başlar.

### 4.3 Her bağlantıda kimlik doğrulama

1. Host `auth.challenge { "nonce": "<32 bayt rastgele, base64url>" }` gönderir.
2. Remote `auth.response { "deviceID": "…", "signature": "…" }` döner;
   imza `T_auth = enc("deckos-auth-v1") ‖ enc(hostID) ‖ enc(nonce) ‖ enc(cb)` üzerinde
   ECDSA-P256-SHA256'dır.
3. Host cihazı bulur, iptal edilmemiş olduğunu ve imzayı doğrular, `auth.ok` gönderir.
   Bilinmeyen cihaz ve yanlış imza için aynı hata (`auth_failed`) döner ve bağlantı kapanır;
   hangisinin yanlış olduğu söylenmez.
4. Aynı kaynak adresten 1 dakikada 5 başarısız doğrulamadan sonra o adres 1 dakika reddedilir.

`cb` her TLS oturumunda farklı olduğundan imza başka bir bağlantıda yeniden kullanılamaz;
`nonce` aynı oturumda tekrar oynatmayı önler.

### 4.4 İptal

- Mac'teki "Cihazlar" listesi her cihazın adını, eşleşme tarihini ve son görülmesini gösterir.
  "Kaldır" kaydı siler ve o cihazın açık bağlantılarını hemen kapatır.
- iPad'de "Bu Mac'i unut" sabitlenen parmak izini ve cihaz anahtarını siler.
- Cihaz anahtarı yedekten başka bir iPad'e taşınmaz (`ThisDeviceOnly`); yeni iPad yeniden
  eşleşir.

## 5. Ağdan eylem tetikleme

Tetikleme zinciri: kimliği doğrulanmış bağlantı → `input` → host `controlID`'yi kendi
yapılandırmasında bulur → eylem tipine göre çalıştırır. Kurallar K1-K8 bu zincirin her
halkasını sınırlar. Eylem tiplerine göre:

| Eylem | Ağdan gelen ne kullanılır | Ek kural |
|---|---|---|
| Uygulama aç, URL aç | Yalnızca "basıldı" | Hedef Mac'teki yapılandırmada |
| Kısayol tuşu | Yalnızca "basıldı" | Erişilebilirlik izni gerekir |
| Apple Shortcuts | Yalnızca "basıldı" | `/usr/bin/shortcuts run <ad>`, ad Mac'te; argv ile, kabuk yok |
| Medya tuşları, sistem sesi | Basma ya da 0...1 sayı | Değer kırpılır; medya tuşu olayı göndermek Erişilebilirlik izni ister |
| Mixr (uygulama sesi, sessiz, çıkış) | Basma ya da 0...1 sayı | Bölüm 8; değer Mixr'da da kırpılır |
| Kabuk, AppleScript | Yalnızca "basıldı" | K3, K4, K8; varsayılan kapalı |
| Sayfa/klasör | Yalnızca "basıldı" | Yalnızca görünümü değiştirir |
| Uygulama aç, ekran seçerek (`display`) | Yalnızca "basıldı" | Ekran adı Mac'teki yapılandırmada; pencere taşımak Erişilebilirlik izni ister; ekran bağlı değilse yalnızca açılır |
| Dinamik: uygulamayı öne getir, ekrana taşı, kapat | Yalnızca "basıldı" (yuva kimliği) | Bölüm 5.1 |
| Dinamik: oynat/duraklat (Müzik, Spotify) | Yalnızca "basıldı" | Sabit AppleScript metni, izin listesindeki uygulamalar; Otomasyon izni (K3) |
| Dinamik: uygulama sesi, sessiz, çıkış cihazı | Basma ya da 0...1 sayı | Mixr üzerinden (bölüm 8); `appID` ve `outputUID` Mixr'ın kendi listesinden |
| OBS (sahne, kayıt, yayın, sanal kamera, giriş sessiz) | Yalnızca "basıldı" | Bölüm 5.12; sahne/giriş adı Mac'te, yalnızca `127.0.0.1` |
| MIDI nota/CC, OSC mesajı | Basma ya da 0...1 sayı | Bölüm 5.13; sayı 0-127'ye ya da `f`'ye çevrilir, metne girmez; OSC hedefi yalnızca yerel adres |
| HomeKit (aç/kapat, parlaklık, sahne) | Basma ya da 0...1 sayı | Bölüm 5.14; DeckHome üzerinden, kilit/garaj/güvenlik hariç |
| Claude'a sabit cevap (`claude.reply`, `claude.target`) | Yalnızca "basıldı" | Bölüm 5.16; metin Mac'te, hedef oturumu host seçer, `settings.claudeReplies`, işaretli cihaz, VPN'de kapalı, içe aktarmada kapalı |

### 5.1 Dinamik sayfalar (Aşama 6)

- Listeler yalnızca Mac'te oluşur: açık uygulamalar `NSWorkspace` (yalnızca Dock'ta görünen,
  `regular` uygulamalar), ekranlar `NSScreen`, ses çalan uygulamalar ve cihazlar Mixr'ın API'si.
- Menü hedefi basıldığı anda bağlanır (protocol.md 7.5): "Kapat" ve "taşı" yalnızca menüyü
  açarken yuvada olan uygulamaya gider. Host eylemden önce o pid'in hâlâ çalıştığını ve aynı
  bundle ID'yi taşıdığını denetler (pid yeniden kullanılmış olabilir); tutmazsa `action_failed`.
- "Kapat" normal çıkıştır (`NSRunningApplication.terminate`): uygulama kaydedilmemiş iş için
  kendi sorusunu sorar. Zorla kapatma (`forceTerminate`, `kill`) yoktur. Finder listede
  görünür ama "Kapat" onda devre dışıdır. İki dokunuş gerekir (yuva, sonra "Kapat"); "Mac'te
  onay iste" varsayılan olarak kapalıdır, çünkü eylem geri alınabilir (uygulama yeniden açılır)
  ve kayıp riskini uygulamanın kendi sorusu karşılar (K8).
- Pencere taşıma Erişilebilirlik API'siyle (`AXUIElement` konum ve boyut) yalnızca hedef
  uygulamanın standart, küçültülmemiş pencerelerine uygulanır; tam ekran pencereler taşınmaz.
  İzin yoksa ekran tuşları "İzin gerekli" rozetiyle devre dışıdır. Erişilebilirlik çağrıları
  hedef uygulamanın cevabını bekler; donan bir uygulama ana kuyruğu, yani tüm tuşları
  dondurmasın diye taşıma arka plandaki tek bir kuyrukta çalışır: her öğe en çok 0,5 s bekler
  (`AXUIElementSetMessagingTimeout`), bir taşıma en çok 2 s sürer, biri sürerken gelen taşıma
  sıraya girmez, `action_failed` alır (K8).
- Oynat/duraklat yalnızca izin listesindeki uygulamalar (Müzik `com.apple.Music`, Spotify
  `com.spotify.client`) için, sabit `tell application id "<bundle ID>" to playpause` metniyle
  çalışır. Metin DeckCore'daki sabittir; ağdan gelen hiçbir değer içine girmez (K3). Tarayıcı ve
  GeForce NOW gibi uygulamalar için güvenilir bir genel API olmadığından yalnızca ses ve sessiz
  sunulur.
- iPad'e giden yeni veri yalnızca görünüm verisidir: uygulama adları, ekran adları, ses cihazı
  adları. VPN üzerinden de gönderilir; gizli sayılmaz ama bu belge onu açıkça kaydeder.
- Bu eylemlerin hepsi tipli yerleşik eylemlerdir; VPN üzerinden de çalışırlar (bölüm 9).

### 5.2 Pano kutucukları ve Claude Code verisi

Pano kutucukları (protocol.md 7.6) iPad'e yeni bir yönde veri götürür: Mac'ten iPad'e gösterim
verisi. Remote'tan Mac'e yeni mesaj yoktur (K1); kutucuğa dokunmak normal `input`'tur.

- Claude Code verisi, Claude Code'un belgeli status line arayüzünden gelir. DeckHost panelinde
  "Claude Code köprüsü" satırındaki "Kur…"
  `~/Library/Application Support/deckOS/bin/deckos-claude-bridge`
  betiğini (0700) yazar ve `statusLine` ayarını panoya kopyalar. `~/.claude/settings.json`'ı
  DeckHost değiştirmez; kullanıcı ekler.
- Betik Claude Code'un stdin'e verdiği JSON'u yorumlamadan, en fazla 64 KiB,
  `~/Library/Application Support/deckOS/claude/<oturum>.json`'a (0600, klasör 0700) yazar. Dosya
  adı yalnızca harf, rakam ve `-`'dir; başka değer `unknown` olur, klasör dışına yazılamaz.
  Kullanıcının kendi status line komutu varsa betiğe argüman olarak verilir ve aynı girdiyle
  çalışır; bu, kullanıcının kendi ayarındaki komuttur, ağdan gelen bir değer değildir (K3).
- Bu dosyalar güvenilmez girdidir: Mac'teki başka bir süreç de yazabilir. DeckHost en yeni 32
  dosyayı, 8 günden eskiyse okumadan, dosya başına 64 KiB sınırıyla okur. `ClaudeStatusSample`
  yalnızca limit yüzdeleri ve sıfırlanma zamanları, tahmini maliyet, bağlam yüzdesi ve model
  adını (en fazla 32 yazdırılabilir karakter) alır; tip tutmayan, sonlu olmayan ya da aralık
  dışı değer atılır veya kırpılır. Sahte bir dosya yalnızca ekrandaki sayıyı bozar; hiçbir eylem
  tetiklemez.
- Status line dosyalarından çalışma klasörü, `transcript_path` ve proje adı DeckCore'a bile
  alınmaz, iPad'e gitmez (oturum listesinin klasör adı için bkz. 5.4). Oturum kimliği yalnızca
  dosya adından ve yalnızca Mac'te, oturum detayı için (5.4) hook olaylarıyla eşleştirmeye
  kullanılır; iPad'e gitmez. Konuşma metni (JSONL kayıtları) hiç okunmaz.
- Kutucuk verisi VPN üzerinden de gider; Claude kullanım yüzdeleri ve bağlantı türü gizli
  sayılmaz ama bu belge onu açıkça kaydeder. Takvim gibi kişisel kutucuklar eklenirken VPN
  kuralı ayrıca belirlenir.

### 5.3 Claude Code token ölçümleri (yerel OTLP alıcısı)

Token/dk kutucuğu Claude Code'un belgeli OpenTelemetry çıkışını kullanır. DeckHost bunun için
ikinci, ayrı bir dinleyici açar; deckOS'un ağ dinleyicisiyle (bölüm 7) ilgisi yoktur.

- Dinleyici yalnızca `127.0.0.1:4318`'e bağlanır (TCP, TLS yok). Başka bir makine, iPad ya da
  VPN ona ulaşamaz. Port doluysa açılmaz, menü bunu söyler; deckOS'un geri kalanı etkilenmez.
- Yalnızca `POST /v1/metrics` (ve oturum listesi için `POST /v1/claude/hooks`, bkz. 5.4; itilen değerler için token'lı `POST /v1/push/<ad>`, bkz. 5.11), `Content-Type: application/json`, `Content-Length` ile kabul
  edilir. Başlık 8 KiB, gövde 1 MiB ile sınırlıdır; chunked ya da sıkıştırılmış gövde,
  başka yol ya da yöntem reddedilir. `Host` başlığı `127.0.0.1:4318` ya da `localhost:4318`
  değilse 421 döner (DNS rebinding: 127.0.0.1'e çözülen bir web sayfası kendi adını gönderir).
  Aynı anda en fazla 16 bağlantı, her biri 10 sn sonra
  kapanır; her yanıttan sonra bağlantı kapanır.
- Gövdeden yalnızca `claude_code.token.usage` veri noktaları alınır (dışa aktarım başına en
  fazla 512): tür (`input`, `output`, `cacheRead`, `cacheCreation`) ve 0-10⁹ aralığındaki sayı.
  Oturum kimliği ve model yalnızca birikimli serileri ayırmak için Mac'te, bellekte tutulur
  (en fazla 256 seri; dolunca 10 dakikadır görülmeyenler silinir); iPad'e yalnızca toplamlar ve 0-1 grafik değerleri gider.
- Oturum detayı için (5.4) DeckHost ayrıca oturum başına üç birikimli toplam tutar (giriş +
  önbellek yazma, önbellekten okuma, çıkış; her biri en fazla 10¹²). Yalnızca oturum listesinde
  (`ClaudeSessionTracker`, en fazla 32) olan oturumlar için tutulur ve oturumla birlikte silinir;
  10 dakikalık pencereden ve 256 serilik sınırdan bağımsızdır: birikimli seriler için oturum içinde
  her serinin (model × tür, oturum başına en fazla 16) kendi son değerini ayrıca tutar, böylece silinen bir seri sonraki noktayı sıfır saydırmaz.
  Yalnızca bellektedir: DeckHost yeniden başlarsa sıfırdan
  sayar. iPad'e oturum kimliği değil, yalnızca bu üç sayı gider.
- Zaman damgaları kullanılmaz: tokenler geliş anına yazılır, gönderen geçmişe ya da geleceğe
  veri koyamaz. Son 10 dakikadan eskisi ve 4096'dan fazla kayıt atılır.
- Mac'teki herhangi bir süreç bu porta sahte sayı gönderebilir; bu yalnızca ekrandaki sayıyı
  bozar, hiçbir eylem tetiklemez. Kimlik doğrulama bu yüzden eklenmedi.
- Claude Code ayarı (`env`) yalnızca ölçümleri açar. İstem, yanıt ve araç ayrıntıları
  varsayılan olarak dışa aktarılmaz; deckOS bunları açan bir ayar önermez ve log ucunu
  (`/v1/logs`) kabul etmez.

### 5.4 Claude Code oturum listesi (hook'lar)

`claude.sessionList` kutucuğu Claude Code'un belgeli hook'larını kullanır. DeckHost panelinde
"Claude Code köprüsü" satırındaki "Kur…" `deckos-claude-hook` betiğini de (0700, köprünün yanında)
yazar ve `hooks` bloğunu panoya kopyalar; `~/.claude/settings.json`'ı DeckHost değiştirmez.

- Olaylar: `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Notification`,
  `Stop`, `SessionEnd`. Her biri betiği **komut hook'u** olarak çalıştırır (senkron olanlarda
  3 sn zaman aşımı).
- **Araç çağrısı olayları arka planda:** `PreToolUse` ve `PostToolUse` her araç çağrısında
  çalışır; bu ikisi `"async": true` ile tanımlanır, Claude Code betiği beklemez (Claude Code
  hooks belgesi, "Run hooks in the background"). Async hook karar veremez; betik zaten hiçbir
  şey yazdırmaz. Zaman aşımı async hook'ta uygulanmaz, süreyi `curl -m 2` sınırlar. Araç çağrısı
  başına çalışmayan olaylar senkron kalır ki sıraları bozulmasın; `PermissionRequest` (5.5)
  senkrondur ve değişmez. Async bir araç olayı ardından gelen `Stop`, izin `Notification`'ı ya da
  `SessionEnd`'den sonra varabilir (süreç zamanlaması, curl'ün 2 sn'si). **Sıralama hook
  zamanıyla:** betik ilk iş olarak `date +%s` alır ve `time` olarak gönderir; Claude Code bir
  oturumun hook'larını sırayla çalıştırdığı için bu zaman üretim sırasını verir. DeckHost onu son
  60 sn ile şimdi arasına sıkıştırır (güvenilmez); 60 sn'den eski zamanlı araç olayı (Mac
  `date` ile `curl` arasında uyudu) durumu hiç değiştirmez. Bir araç olayı, oturumu `running` dışına alan
  son araç-dışı olayın zamanından sonra değilse (aynı saniye de dahil) durumu geri çevirmez;
  ne kadar geç gelirse gelsin. `SessionEnd` almış oturumu hiçbir zamanlı araç olayı geri
  getirmez: kapanan oturum 2 saat (en fazla 64) hatırlanır, yalnızca senkron bir olay
  (`SessionStart` ile devam, istem) onu yeniden açar. Gerçek yeni etkinlik takılmaz: istem ve
  oturum başlangıcı senkrondur, `Stop`'tan sonraki saniyelerde çalışan araç olayları da durumu
  `running` yapar. İzin verildikten sonra aynı saniye içinde biten araç oturumu sonraki olaya
  kadar "bekliyor"da bırakabilir; Claude Code `permission_prompt`'u istem birkaç saniye
  beklediğinde gönderdiği için bu nadirdir. `time` göndermeyen eski betikte eski kural geçerli:
  `running` dışına çıktıktan ya da `SessionEnd`'den sonraki 1 sn içinde gelen araç olayı yok
  sayılır (`ClaudeSessionTracker.lateToolEventWindow`); yeni kural için panelde "Kur…" betiği
  yeniden yazar (`settings.json` değişmez).
- **HTTP hook değil, komut hook'u:** Claude Code bir HTTP hook'un 2xx JSON yanıtını hook kararı
  olarak okur (ör. `PreToolUse`'ta `permissionDecision: "allow"` izin sorusunu atlar). 4318'i
  DeckHost kapalıyken başka bir süreç (başka bir macOS kullanıcısınınki dahil) tutabilir. Bu
  yüzden hook girdisi doğrudan gönderilmez: betik Mac'te `plutil` ile yalnızca dört alanı alır ve
  yalnızca onları (ve hook zamanını) `curl` ile `127.0.0.1:4318/v1/claude/hooks`'a yollar; yanıtı atar, hiçbir şey
  yazdırmaz, her zaman 0 ile çıkar. Böylece portu kim tutarsa tutsun istem, komut, araç verisi
  görmez ve Claude Code'a karar döndüremez.
- Gönderilen alanlar: `session_id` (yalnızca harf, rakam, `-`; değilse hiçbir şey gönderilmez),
  `hook_event_name` (yalnızca harf), `notification_type` (yalnızca `a-z` ve `_`), `cwd`'nin **son
  bileşeni** (kontrol karakterleri, `"` ve `\` atılır); `time`, hook'un çalıştığı an (tam saniye, yalnızca rakam). Portu tutan sahte bir dinleyici en çok
  oturum kimliklerini ve klasör adlarını görür.
- DeckHost tarafında aynı dinleyici ve sınırlar (5.3; aynı anda en fazla 16 bağlantı). Gövde
  güvenilmez girdidir: `ClaudeHookEvent` aynı kuralları yeniden uygular, klasör adını en fazla 32
  karaktere kırpar. Sahte bir istek yalnızca listeyi bozar; hiçbir eylem tetiklemez.
- iPad'e oturum başına klasör adı, durum (`running`, `waiting`, `idle`) ve o durumdaki süre gider
  (Efe kararı, 2026-12-10); eylemi olmayan kutucukta ayrıca oturum detayı (aşağıda; Efe kararı,
  2026-12-11). Oturum kimliği ve tam yol iPad'e gitmez. Kutucuk verisi
  VPN üzerinden de gider; klasör adları da buna dahildir.
- En fazla 32 oturum tutulur; 2 saattir hook gelmeyen oturum düşer (kapanan terminal
  `SessionEnd` göndermeyebilir).
- **Oturum detayı** (protocol.md 7.6 `TileRow.info`): iPad'e oturum başına ayrıca DeckHost'un ilk
  ve son hook'u aldığı an, status line'dan (5.2) model adı, bağlam doluluğu ve tahmini maliyet,
  OTLP'den (5.3) o oturumun token toplamları gider. Eşleştirme Mac'te oturum kimliğiyle yapılır;
  kimlik iPad'e gitmez. `unknown.json` status line dosyası hiçbir oturumla eşleşmez. Araç adı,
  komut, dosya yolu ve istem gitmez; hook betiği değişmez (dört alan). Claude'a sabit cevap
  (5.16) bu listeyi hedef seçmek için kullanmaz.
- Bilinen sınırlar: izin verildikten sonra araç bitene (`PostToolUse`) kadar oturum "bekliyor"
  görünür; Esc ile kesilen tur `Stop` göndermez, oturum yaklaşık 60 sn sonraki `idle_prompt`'a
  ya da yeni isteme kadar "çalışıyor" kalır.

### 5.5 Claude Code izin soruları (iPad'den onay)

iPad'den "İzin ver", Mac'te Claude Code'un bir aracı (ör. bir kabuk komutu) çalıştırmasına izin
vermek demektir. Bu yüzden deckOS'un en hassas yüzeyidir; tasarım Efe tarafından 2026-12-10'da
onaylandı ve merge öncesi Codex incelemesi alır.

**Akış.** Claude Code'un belgeli `PermissionRequest` hook'u `deckos-claude-permission`
betiğini çalıştırır. Claude Code ayarı: `"type": "command"`, `"timeout": 70`,
`"matcher": "Bash|Edit|Write|MultiEdit|NotebookEdit|WebFetch"`. `onFailure` yazılmaz
(`block` olsaydı zaman aşımı bir ret olurdu, terminal sorusu kaybolurdu). Betik hook girdisini
olduğu gibi Mac içi sokete gönderir ve en fazla 65 s bekler; girdi 1 MiB'tan büyükse hiçbir şey
göndermez ve yazmaz (terminal sorar). Metni betik değil DeckHost işler:
`ClaudePermissionRequest` (DeckCore, Linux'ta test edilir) araç adını, `tool_input`'tan yalnızca `command`, `file_path`,
`notebook_path` ve `url` alanlarını ve `cwd`'yi okur, `summary`'yi üretir ve temizler
(protocol.md 7.7). Bash'in `description` alanı ve `permission_suggestions` hiç okunmaz.

**İzin listesi.** Yalnızca `Bash`, `Edit`, `Write`, `MultiEdit`, `NotebookEdit`, `WebFetch`
iPad'e gider. Dosya araçları (`Edit`, `Write`, `MultiEdit`, `NotebookEdit`) iPad'den yalnızca
**reddedilebilir**; onayları Mac'te kalır (Efe kararı, 2026-12-10): iPad dosya içeriğini
göstermez, ve yol hileleri (sembolik bağ, `..`, nokta ile başlayan ayar dosyaları) bir dosya
adını masum gösterebilir. MCP araçları, `AskUserQuestion`, `ExitPlanMode` ve diğer her araç
terminalde kalır. Liste hem hook
`matcher`'ında hem DeckCore'da (test edilir) uygulanır.

**İzin modu.** Hook, Claude Code'un soramadığı ve kendiliğinden reddedeceği çağrılarda da çalışır.
DeckHost yalnızca `permission_mode` `default` ya da `acceptEdits` iken soruyu iPad'e gönderir;
`plan`, `dontAsk`, `bypassPermissions`, `auto`, eksik ya da bilinmeyen değerde hemen `none`
döner (`plan` modunda hook onayının etkisi açık belgelenmediği için dışarıda tutulur). Böylece
iPad, kullanıcının seçtiği "sorma, reddet" kuralını aşamaz.

**Görmeden onay yok.** Host şu durumların her birinde `canAllow: false` gönderir; iPad yalnızca
**Reddet** ve "Mac'te cevapla" gösterir:

- Araç bir dosya aracı (`reason: file`).
- WebFetch URL'si "URL kuralı"na uymuyor (`reason: url`).
- Komut ya da URL 300 karakteri ya da 6 satırı aşıyor (`reason: long`).
- `summary`'de yazdırılabilir ASCII (U+0020-U+007E) ve satır sonu dışında herhangi bir karakter
  var (`reason: characters`): sekme ve diğer kontrol karakterleri, bidi işaretleri, sıfır
  genişlikli ve görünmez boşluklar, sağdan sola harfler, benzer görünen harfler. Bunlar
  silinmez, görünür işaretle gösterilir (protocol.md 7.7). Türkçe harf içeren bir komut da bu
  yüzden Mac'te onaylanır; bilerek seçilen bir sıkılıktır.

**URL kuralı (WebFetch).** iPad ham `url` dizesini gösterir, DeckHost'un yeniden kurduğu bir
URL'yi değil: Claude Code adresi kendi ayrıştırıcısıyla (WHATWG) okur ve iki ayrıştırıcı farklı
okursa iPad başka bir sunucu gösterebilir (`https://attacker.com\x@github.com/`). `canAllow`
yalnızca şunların hepsi doğruysa `true` olur: şema küçük harfle `http` ya da `https`; dizede `\`,
`@`, boşluk ya da kontrol karakteri yok; dize ayrıştırılabiliyor ve host'u boş değil, host'ta `%`
yok (WHATWG host'taki `%`'yi çözer); ayrıştırılıp yeniden kurulan URL ham dizeyle bayt bayt aynı. Biri tutmazsa `reason: url`. Her durum için DeckCore testi
vardır.

**Bozuk girdi.** Gövde geçerli JSON değilse, `hook_event_name` `PermissionRequest` değilse,
`tool_name`, `permission_mode` ya da aracın beklenen alanı (`command`, `url`, `file_path`,
`notebook_path`) yoksa, metin değilse ya da boşsa DeckHost soruyu iPad'e göndermez ve hemen
`none` döner (terminal sorar). Bozuk girdi hiçbir zaman onay olmaz.

**Mac içi kanal: Unix soketi, TCP değil.** Soket
`~/Library/Application Support/deckOS/run/claude.sock`; klasör 0700, soket 0600. Port
kullanılmaz: DeckHost kapalıyken başka bir süreç (başka bir macOS kullanıcısınınki dahil) bir
portu tutup "allow" döndürebilirdi.

- DeckHost bağlanan sürecin kullanıcı kimliğini (`LOCAL_PEERCRED`) kendi kimliğiyle karşılaştırır.
- Betik bağlanmadan önce klasörün ve soketin kendi kullanıcısına ait olduğunu, sembolik bağ
  olmadığını ve soketin gerçekten soket olduğunu kontrol eder (`[ -S ]`, `[ -O ]`, `[ ! -L ]`);
  değilse hiçbir şey yazmaz. Claude Code hook'u durdurursa betik curl'ü de durdurur, böylece
  DeckHost soketin kapandığını görür.
- DeckHost açılışta yalnızca kendi kullanıcısına ait, bağlantı kabul etmeyen bir soketi siler;
  soket olmayan bir dosyayı ya da canlı bir soketi silmez, özelliği kapalı tutar ve menüde
  söyler (Mixr soketi kuralı, bölüm 8). Yol macOS'un 104 baytlık `sun_path` sınırını aşarsa
  özellik açılmaz.
- İstek: HTTP/1.1 `POST /v1/permission`, gövde hook girdisi. Yanıt gövdesi tek kelime:
  `allow`, `deny` ya da `none`. Betik `allow` için sabit
  `{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}`,
  `deny` için sabit ret metnini (`"message":"iPad'den reddedildi"`) yazar; başka her şeyde hiçbir
  şey yazmaz. Her durumda 0 ile çıkar. `updatedInput` ve `updatedPermissions` hiç yazılmaz:
  iPad yalnızca bu seferlik izin verebilir.

**Hiçbir hata izne dönüşmez.** Soket yoksa ya da başkasınınsa, DeckHost kapalıysa, yanıt
bozuksa, süre dolarsa, ayar kapalıysa ya da uygun iPad yoksa betik hiçbir şey yazmaz: Claude Code
normal sorusunu terminalde sorar. `allow` yazmanın tek yolu DeckHost'un `allow` yanıtıdır;
DeckHost bunu yalnızca o soru için, o soruyu gösterdiği bağlantıdan gelen geçerli bir
`prompt.answer {allow: true}` ile verir.

**Hangi cihaz cevaplayabilir.**

- Yalnızca kimliği doğrulanmış, VPN üzerinden **olmayan** ve Mac'te "Claude'a cevap
  verebilir" (eski adı "Claude izinlerine cevap verebilir", 5.16) olarak işaretlenmiş cihazlar soruyu görür. İşaret cihaz başınadır, yeni eşleşen
  cihazda kapalıdır, menüden açılır (`devices.json`). Böylece eşleşmiş ikinci bir iPad (ör. aile
  üyesininki) komut onaylayamaz.
- VPN üzerinden bağlı cihaza soru hiç gösterilmez ve oradan cevap kabul edilmez. Bu v1'de
  ayarla da açılmaz.
- Çalınan ya da kaybolan iPad (T5): kilidi açıksa ve işaretliyse soruları onaylayabilir; Mac'ten
  cihaz iptali (4.4) ya da işaretin kaldırılması bunu hemen keser.

**Sınırlar ve ayarlar.**

- `promptID` 128 bit rastgele, tek kullanımlık, en fazla 60 s ömürlü; aynı anda en fazla 4
  açık soru, fazlası hemen `none` alır.
- Özellik `settings.claudeApprovals` ile açılır (menüde anahtar, varsayılan kapalı; içe
  aktarmada kapalı gelir, K4). Kapatılınca açık sorular `none` alır ve iPad'e `prompt.clear`
  (`cancelled`) gider.
- Betik soketi kapatırsa (Claude Code hook'u öldürdü: terminalden cevap, kesilen tur) DeckHost
  soruyu kapatır ve iPad'e `prompt.clear` (`cancelled`) gönderir.
- Günlük (Mac): zaman, cihaz adı (`.private`), araç, sonuç (`allow`, `deny`, `expired`,
  `cancelled`, `none`). Komut, yol ve klasör adı günlüğe yazılmaz.
- iPad'e giden metin: klasör adı, araç adı, `summary`. Komut metni gizli bilgi taşıyabilir; Efe
  bunu iPad'de görmeyi seçti (2026-12-10). iPad bu metni diske yazmaz, bildirim göstermez,
  etkin olmaktan çıkınca kartı örter, arka plana geçerken siler (protocol.md 7.7).

**Bilinen sınırlar.**

- `folder` yalnızca `cwd`'nin son bileşenidir; bir depo kendine güven veren bir ad verebilir.
  Kararı verdiren `summary`'dir.
- Bash komutu ekranda görünür ama ne yapacağını anlamak kullanıcıya kalır; zararsız görünen bir
  betik çalıştırma (`./build.sh`) betiğin içeriğini göstermez. Bu, terminaldeki soruyla aynıdır.
- Claude Code `Bash` eşleştiricisini `Monitor` komutlarına da uygular; bunlar iPad'e `Bash`
  olarak gelir. İzin vermenin onlarda etkisi yoktur (Claude Code kendi davranışını sürdürür),
  reddetmek çalışır. Girdi ikisini ayırmıyorsa bu kabul edilir.
- Hook, terminali olmayan (`-p`, SDK) çalıştırmalarda da çalışır. `default` modda çalışan böyle
  bir çalıştırmada iPad tek onaylayan olur: cevap verilmezse Claude Code'un kendi davranışı (ret)
  geçerlidir, onaylanırsa komut çalışır. İzin modu kuralı (yukarıda) dışında bu çalıştırmalar
  ayrılamaz.

**Açık nokta (uygulama PR'ında "bitti" şartı).** Hook çalışırken terminaldeki sorunun görünüp
görünmediği ve terminalden cevap verilince Claude Code'un hook'u öldürüp öldürmediği belgelerde
yazmıyor. Uygulamadan önce Mac'te ölçülür. Terminal sorusu hook bitene kadar görünmüyorsa iPad
bağlıyken terminal en fazla 60 s bekler; o zaman süre kısaltılır ya da soru yalnızca deck
ekranı açıkken yönlendirilir.

### 5.6 Şimdi Çalıyor kartı

`media.nowPlaying` kutucuğu (protocol.md 7.6) Mac'te çalan şarkıyı gösterir ve iPad'den geri,
oynat/duraklat, ileri düğmeleriyle o uygulamayı yönetir.
Okuma yalnızca yapılandırmada bir `media.nowPlaying` kutucuğu varken yapılır; `clock` kutucuğunun
özetindeki şarkı adı (protocol.md 7.6) bu okumadan gelir, okumayı kendisi başlatmaz.

- Kaynak yalnızca 5.1'deki izin listesidir: Müzik (`com.apple.Music`) ve Spotify
  (`com.spotify.client`). Sistem geneli "Şimdi Çalıyor" (MediaRemote) özel API'dir ve macOS
  15.4'ten beri üçüncü taraf uygulamalara kapalıdır; kullanılmaz. Tarayıcıdaki ses gösterilmez.
- Okuma DeckCore'daki sabit AppleScript metinleriyle (`PlaybackApp.nowPlayingScript`) yapılır; ağdan ya da
  dosyadan hiçbir değer metne girmez (K3). DeckHost betiği yalnızca uygulama zaten çalışıyorsa
  gönderir (`tell application` kapalı uygulamayı açardı); betiğin kendisi de `running`'i denetler.
  Çalarken 3 sn'de, duraklatılmışken 15 sn'de bir okunur; uygulamaların dağıtık bildirimleri
  (`com.apple.Music.playerInfo`, `com.spotify.client.PlaybackStateChanged`) yalnızca "şimdi oku"
  tetikleyicisidir, içerikleri okunmaz (herhangi bir süreç gönderebilir). Tetik en fazla saniyede
  bir okuma başlatır.
- macOS ilk okumada "DeckHost, Müzik'i denetlemek istiyor" iznini sorar (Otomasyon; aynı izin
  oynat/duraklat için de gerekir). İzin yoksa kart "Çalan yok" yazar, düğmeler soluk olur.
- AppleScript sonucu güvenilmez girdidir (başka bir uygulama aynı bundle ID'yi taşıyamaz ama
  şarkı adını herkes yazabilir): `NowPlayingSample.parse` yalnızca beklenen tipleri alır, metni
  kontrol karakterlerinden arındırıp 80 karaktere kırpar, süre ve konumu 0-24 saat aralığına
  sıkıştırır.
- Kapak: Müzik'te `raw data of artwork 1 of current track`; Spotify'da `artwork url`. URL yalnızca
  `https://i.scdn.co/` ile başlıyorsa, çerezsiz geçici bir oturumla, 5 sn ve 2 MB sınırıyla
  indirilir; yönlendirme izlenmez. Bu, DeckHost'un internete çıkan tek isteğidir ve yalnızca
  kartta bir Spotify parçası gösterilirken, parça başına bir kez olur. Kapak indikten sonra
  çalar yeniden okunur; parça bu arada değiştiyse kapak atılır. Kapak 256×256 PNG'ye çevrilir (256 KiB sınırı, 7.4) ve
  `IconStore`'da en fazla 4 kapak tutulur; eskisi silinir. Çözülemeyen veri atılır.
- Düğmeler: remote `input`'a yalnızca `part` (`previous`, `playPause`, `next`) ekler. Host hedef
  uygulamayı kendi o anki durumundan seçer (en son okunan, çalışan uygulama) ve sabit metni
  gönderir (`back track`/`previous track`, `playpause`, `next track`). Kartta parça yoksa (uygulama
  kapalı, durdurulmuş ya da okunamıyor) `action_failed` döner ve remote düğmeleri soluk çizer;
  DeckHost kapalı bir uygulamayı açmaz, durmuş bir çaları da karttan başlatmaz. Tuş hız sınırı (bölüm 7) geçerlidir.
  Tipli yerleşik eylemlerdir; 5.1'deki oynat/duraklat gibi VPN üzerinden de çalışır.
- iPad'e giden: şarkı, sanatçı, albüm adı, süre, konum, kapak görüntüsü, uygulama ikonu. VPN
  üzerinden de gider; dinlenen müzik gizli sayılmaz ama bu belge onu açıkça kaydeder.

### 5.7 Hava durumu kutusu

`weather` kutucuğu (protocol.md 7.6) Mac panelinde yazılan şehrin havasını gösterir. Konum izni
yoktur, Mac'in konumu okunmaz (Efe'nin kararı, 2026-12-10).

- Veri Open-Meteo'dan gelir (anahtar gerektirmez, ticari olmayan kullanım). DeckHost yalnızca iki
  adrese, https ile gider: `geocoding-api.open-meteo.com` (şehir adı → koordinat, şehir başına bir
  kez) ve `api.open-meteo.com` (tahmin, 30 dakikada bir; hata olursa 5 dakika sonra). Giden tek
  kişisel veri şehir adı ve 2 basamağa yuvarlanmış koordinattır. İstekler yalnızca bir `weather`
  kutucuğu varken yapılır; çerez, önbellek ve yönlendirme yoktur, 10 sn ve 256 KiB sınırı vardır.
- Şehir adı `settings.weatherCity`'dedir; panel yazar, yazdırılamayan karakterler atılır, en fazla
  64 karakter. Ağdan gelen hiçbir değer onu değiştiremez. İçe aktarma bütün `settings` gibi şehri de
  sıfırlar (İstanbul).
- Şehir değişince eski kart hemen silinir ("Veri bekleniyor"); 3 saatten eski kart da silinir
  ("Şimdi" ve "Bugün" yanlış kalmasın). Yenileme zamanı duvar saatine göredir (uykudan sonra
  hemen yenilenir).
- Open-Meteo cevabı güvenilmez girdidir: `OpenMeteo.parseForecast` yalnızca gereken alanları tipli
  okur, −100…100 °C dışını, sonlu olmayanı ve eksik değeri atar, en fazla 6 saat ve 7 gün alır; hava
  kodu sabit bir tablodan simge ve metne çevrilir. Remote'a giden metinler bu tablodan ve
  kullanıcının yazdığı şehir adından gelir.
- Kutucuğun eylemi yoktur. Hava verisi VPN üzerinden de gider; gizli sayılmaz.

### 5.8 Mac istatistik kutuları

`mac.cpu`, `mac.gpu`, `mac.memory`, `mac.network` (protocol.md 7.6) yalnızca bir böyle kutucuk
varken, 2 sn'de bir okunur. DeckHost yalnızca okur; hiçbir şey çalıştırmaz, yazmaz, ek izin istemez.

- CPU `host_processor_info`, bellek `host_statistics64` (uygulama belleği + kablolu + sıkıştırılmış,
  Etkinlik Monitörü gibi), ağ `sysctl NET_RT_IFLIST2` (loopback dışı arayüzlerin 64 bit sayaçları).
  Hepsi genel başlık dosyalarındaki, ayrıcalık gerektirmeyen çağrılardır (`NET_RT_IFLIST2`'nin
  Apple belgesi azdır). Ağda yalnızca açık (`IFF_UP`) arayüzler sayılır; tüneller (`utun`, `ipsec`,
  `ppp`, `gif`, `stf`: VPN trafiği fiziksel arayüzde yeniden sayılır), köprü (`bridge`), AWDL/LLW
  (`awdl`, `llw`), `anpi` ve kişisel erişim noktası (`ap`) arayüzleri sayılmaz.
- GPU kullanımı IOKit kayıt defterinden, GPU sürücüsünün `PerformanceStatistics` sözlüğündeki
  `Device Utilization %` değeridir. Okumak ayrıcalık istemez ama Apple bunu belgelememiştir; bir
  macOS sürümünde kaybolabilir, o zaman kutu "Veri yok" der.
- Sıcaklık (CPU/GPU) ve GPU gücü için genel API yoktur: SMC ve `IOHIDEventSystem` yolları özel
  API'dir ya da root ister. deckOS bunları göstermez. Genel olan tek şey kaba bir ısınma düzeyidir
  (`ProcessInfo.thermalState`: normal, orta, yüksek, kritik); bu sürümde kullanılmaz.
- iPad'e yalnızca sayılar gider (yüzde, bayt); süreç adı, arayüz adı, adres gitmez. VPN üzerinden de
  gider; gizli sayılmaz.
- **İstisna, `mac.topApps`:** yalnızca bu kutucuk varken, 5 sn'de bir `proc_listallpids`,
  `proc_pid_rusage` ve `proc_pidpath` (genel `libproc`, aynı kullanıcının süreçleri; başka
  kullanıcınınkiler okunamaz ve atlanır) ile süreç başına işlemci süresi okunur. Bir süreç,
  çalıştırılabilir dosyası Dock'ta görünen (`NSRunningApplication`, `activationPolicy ==
  .regular`) bir uygulamanın paketinin içindeyse o uygulamaya sayılır (ör. Chrome'un yardımcıları);
  paketin dışındaki XPC servisleri (ör. Safari'nin WebKit süreçleri) sayılmaz, bu yüzden bazı
  uygulamalar düşük görünebilir. Arka plan süreçleri ve komut satırı araçları listeye girmez. Yol
  yalnızca bu eşleştirme için Mac'te, bellekte kullanılır. iPad'e uygulamanın görünen adı (en fazla
  32 karakter), yüzdesi ve ikonu (7.4 akışı, yol ya da bundle ID gitmez) gider; süreç kimliği,
  yol ve argümanlar gitmez. VPN üzerinden de gider.

### 5.9 Takvim kutusu

`calendar.next` kutucuğu (protocol.md 7.6) Mac'teki Takvim'den sıradaki etkinlikleri gösterir.

- DeckHost EventKit'i yalnızca bir `calendar.next` kutucuğu varken kullanır; izni (`tam erişim`,
  macOS 14'te yalnızca okumak için de gereken tek seviye) o an ister. Hardened runtime için
  `com.apple.security.personal-information.calendars` yetkisi vardır. Yalnızca okur, hiçbir şey
  yazmaz; 5 dakikada bir ve Takvim değişince okur.
- Etkinliklerden yalnızca başlık (kontrol ve satır ayırıcı karakterleri atılır, en fazla 60
  karakter ve 240 Unicode skaler), başlangıç, bitiş, tüm gün bilgisi ve takvim rengi (sabit beş
  renkten en yakını) alınır. Konum, notlar, URL ve takvim adı okunmaz, iPad'e gitmez; katılımcı
  listesine yalnızca kullanıcının daveti reddedip reddetmediğine bakmak için bakılır. İptal edilen
  ve reddedilen etkinlikler gösterilmez. En fazla 3 etkinlik, 48 saat içinde.
- Son takvim kutucuğu kaldırılınca okunan etkinlikler bellekten silinir.
- **VPN:** VPN bağlantısında etkinlik başlıkları gönderilmez; yerine `Etkinlik` yazar. Saat, gün ve
  geri sayım gider (Efe'nin kararı, 2026-12-10). Kural host'ta, bağlantı başına uygulanır.
- İzin yoksa kutucuk "Takvim izni gerekli" yazar; DeckHost tekrar sormaz (macOS da sormaz),
  kullanıcı Sistem Ayarları'ndan açar.

### 5.10 Otomatik sayfa ve gece saati

- Kurallar (`autoPages`) yalnızca Mac'teki yapılandırmadadır (K2) ve yalnızca bir bağlantının
  gösterdiği sayfayı değiştirir; hiçbir eylem çalıştırmaz. iPad yalnızca kaydırma ve sayfa
  noktalarıyla `page.request` gönderebilir; o da eylem değildir ve host karar verir (K1). "Bu
  sayfada kal" (`pin`) yalnızca o bağlantı için otomatik geçişleri durdurur; kurallar Mac'te kalır. İçe aktarılan yapılandırmanın kuralları da yalnızca sayfa değiştirebildiği için kapatılmaz.
- `app.front` için DeckHost öndeki uygulamanın paket kimliğini `NSWorkspace`'ten okur (ek izin
  gerekmez); bu kimlik iPad'e gönderilmez, günlüğe yazılmaz.
- Gece saati iPad'de yereldir, Mac'e bir şey göndermez. Bir izin sorusu kartı açıkken gösterilmez,
  böylece soru saatin altında kalmaz.

### 5.11 İtilen değerler (webhook)

`push` kutucuğu (protocol.md 7.6) Mac'teki bir betiğin, Kestirmeler'in ya da başka bir yerel
aracın gönderdiği kısa bir değeri gösterir (ör. derleme durumu, kahve makinesi, kuyruk uzunluğu).
Aşama C, 2026-12-11.

- Uç, token/dk alıcısıyla aynı yerel dinleyicidir (5.3): `127.0.0.1:4318`, yalnızca bu Mac.
  Başka makine, iPad ya da VPN ulaşamaz. Yerel ağa ya da internete açan bir ayar yoktur; gerekirse
  ayrı tasarım ister.
- Yalnızca `POST /v1/push/<ad>`; 5.3'teki başlık, `Host` (DNS rebinding), bağlantı ve süre
  kuralları aynen geçerlidir. Gövde en fazla 4 KiB, `Content-Type: application/json`.
- Kimlik doğrulama: `Authorization: Bearer <token>` zorunludur. Token 32 rastgele bayttır
  (`SecRandomCopyBytes`, base64url), ilk kullanımda
  `~/Library/Application Support/deckOS/push-auth` dosyasına (0600, klasör 0700) hazır başlık satırı
  olarak (`Authorization: Bearer …`) yazılır; böylece `curl -H @dosya` token'ı komut satırına
  (`ps`) koymaz. Menüdeki "İtme örneğini kopyala" bir `curl` örneğini panoya koyar, "Token'ı
  yenile" yenisini yazar. Karşılaştırma sabit sürelidir. Denetim sırası: yöntem/yol/başlıklar, sonra
  token (yanlışsa 401), sonra ad (404); token'sız biri hangi adların tanımlı olduğunu öğrenemez. 5.3'teki ölçüm uçları token istemez (onlar
  yalnızca sayı bozabilir). Token, bir web sayfasının ya da aynı Mac'teki rastgele bir sürecin
  kutucuğu sahte durumla doldurmasını zorlaştırır; aynı kullanıcının dosyayı okuyabilen süreçleri
  kapsam dışıdır (bölüm 2).
- `<ad>` yalnızca küçük harf, rakam ve `-`, 1-32 karakter; yapılandırmada bir `push` kutucuğu o adı
  göstermiyorsa 404 döner ve değer saklanmaz. Böylece bellekteki ad sayısı kutucuk sayısıyla sınırlıdır.
- Gövde güvenilmez girdidir: `PushValue.parse` yalnızca tipli alanları alır: `text` (en fazla 48
  karakter), `detail` (en fazla 48), `value` (0-1, sonlu), `tint` (protocol.md 7.6'daki sabit renkler),
  `ttl` (saniye, 1-86 400). Kontrol karakterleri atılır, fazlası kırpılır, tip tutmayan alan atılır;
  bilinmeyen alan yok sayılır. Gövde bir JSON nesnesi olmalıdır; `{}` (ya da alanların hepsi atılmışsa) değeri siler.
- Değer yalnızca gösterilir: hiçbir eylemi tetiklemez, hiçbir komuta ya da URL'ye girmez (K3).
  Kutucuğun kendi `action`'ı varsa o, değerden bağımsız normal tuştur.
- Yalnızca bellektedir; DeckHost yeniden başlayınca silinir. `ttl` yoksa değer bir sonraki itmeye
  ya da yeniden başlamaya kadar durur; `ttl` dolunca silinir ve kutucuk
  "Veri yok" der. Ad başına saniyede en fazla 10 güncelleme kabul edilir (fazlası 429).
- iPad'e yalnızca `text`, `detail`, `value`, `tint` gider; VPN üzerinden de gider. Gizli değer
  itmek isteyen kullanıcı `push` kutucuğuna `"vpn": "hide"` yazar (alan yalnızca `push`'ta geçerlidir): o zaman VPN bağlantısında kutucuk
  yalnızca başlığı ve "Gizli" yazısını gösterir (5.9 gibi bağlantı başına).

### 5.12 OBS Studio

`obs.*` eylemleri (config.md) OBS'in kendi WebSocket sunucusunu (obs-websocket 5.x, OBS 28+ ile
gelir) kullanır. DeckHost istemcidir; yeni bir dinleyici açılmaz.

- Bağlantı yalnızca `ws://127.0.0.1:<port>`'a (varsayılan 4455, `settings.obsPort`, 1024-65535).
  Başka bir makinedeki OBS desteklenmez: obs-websocket TLS sunmaz, parola ağda açık olmasa da
  oturum şifresizdir.
- Parola (OBS'te "WebSocket sunucu ayarları") Mac menüsündeki "OBS parolasını gir…" ile alınır ve
  host anahtarı gibi veri koruma Keychain'inde (`kSecUseDataProtectionKeychain`, aynı erişim grubu,
  genel parola, servis `com.efegunay.deckos.obs`, `WhenUnlockedThisDeviceOnly`; bölüm 4.1)
  saklanır; yetkisiz derlemede giriş Keychain'i kullanılır; config.json'a, günlüğe ya da iPad'e gitmez. Kimlik doğrulama obs-websocket'in
  meydan okumasıdır (`base64(sha256(base64(sha256(parola + salt)) + challenge))`); parola kablo
  üzerinden gitmez. Hesap DeckCore'da (`OBSProtocol.authResponse`), obs-websocket belgesindeki örnekle test edilir.
- Gönderilen istekler sabit bir listedir: `SetCurrentProgramScene`, `ToggleRecord`,
  `ToggleRecordPause`, `ToggleStream`, `ToggleVirtualCam`, `ToggleInputMute`, `GetCurrentProgramScene`,
  `GetRecordStatus`, `GetStreamStatus`, `GetVirtualCamStatus`, `GetInputMute`. Sahne ve giriş adı
  Mac'teki yapılandırmadan gelir; ağdan (iPad'den) yalnızca "basıldı" gelir (K3). OBS'in
  `CallVendorRequest`, betik ya da ayar değiştiren istekleri kullanılmaz.
- OBS'te kimlik doğrulama kapalıysa (`Hello`'da `authentication` yok) DeckHost yine bağlanır, ama
  menü "OBS parolası kapalı" uyarısı gösterir: o durumda Mac'teki her süreç zaten OBS'i yönetebilir.
- OBS kapalıyken 4455'i başka bir süreç tutabilir ve tek bir meydan okuma yanıtı alabilir; yanıt
  parolanın tuzlu özetidir, çevrimdışı denemeye açıktır. Etki OBS'i yönetmekle sınırlı olduğu için
  kabul edildi (T12); menü güçlü bir parola önerir. İçe aktarılan bir yapılandırmanın `obsPort`'u
  da aynı riski taşır (yalnızca `127.0.0.1`, parola özeti); aynı kabul geçerlidir.
- Yapılandırmadaki sahne ve giriş adları 1-256 bayt, kontrol karakteri yok (`OBSProtocol.isValidName`); tutmayan
  yapılandırma yüklenmez.
- OBS'ten gelen her mesaj güvenilmez girdidir: 1 MiB sınırı, tipli ayrıştırma (`OBSMessage`),
  bilinmeyen op ve olay yok sayılır. Sahne adları yalnızca yapılandırmadakiyle karşılaştırılır;
  iPad'e OBS'ten metin gitmez, yalnızca tuşun açık/kapalı durumu (`active`) ve rozeti.
- OBS kapalıysa tuşlar "OBS kapalı" rozetiyle devre dışıdır; DeckHost, yapılandırmada bir `obs.*`
  eylemi olduğu sürece 5 s arayla yeniden dener; yoksa bağlanmaz.
  Parola yanlışsa menü bunu yazar, yeniden denemez (OBS'i kilitlememek için) ve tuşlar "Parola"
  rozeti gösterir.
- Yayını durdurmak geri alınamaz sayılmaz (yeniden başlatılabilir); `confirmOnMac` varsayılan
  kapalıdır, kullanıcı tuş başına açabilir (K8). VPN üzerinden de çalışır (tipli eylem, bölüm 9).

### 5.13 MIDI ve OSC

DAW, ışık ve video yazılımlarını sürmek için iki çıkış. İkisi de yalnızca gönderir; deckOS MIDI ya
da OSC dinlemez.

- **MIDI:** DeckHost, CoreMIDI'de "deckOS" adlı bir sanal kaynak açar (yalnızca yapılandırmada bir
  `midi.*` eylemi varsa). Ağ yoktur (Ağ MIDI oturumları macOS'un Audio MIDI Setup'ındadır, deckOS
  açmaz). Kanal, nota, kontrol numarası Mac'teki yapılandırmadadır; ağdan gelen tek değer
  fader/döner sayısıdır, 0...1'e kırpılıp 0-127 tamsayıya çevrilir (K3). Basılı nota tuşu koparsa
  ya da iptal edilirse nota kapatılır (K7, takılı nota olmaz).
- **OSC:** UDP ile, OSC 1.0 biçiminde tek mesaj. Hedef yapılandırmadadır ve yalnızca IP adresi
  olarak yazılır (ad çözülmez, IPv6 bölge `%en0` yok); yalnızca loopback, özel IPv4 (`10/8`,
  `172.16/12`, `192.168/16`), IPv4 link-local (`169.254/16`) ve IPv6 ULA (`fc00::/7`) kabul edilir.
  VPN aralıkları (`100.64/10`, `fd7a:115c:a1e0::/48`, bölüm 7) ULA içinde olsa da reddedilir;
  IPv4-mapped IPv6 IPv4 sayılır. Başkası yapılandırmayı geçersiz kılar (`OSC.isAllowedHost`, DeckHost göndermeden önce
  yeniden denetler). Böylece içe
  aktarılan bir yapılandırma internete paket yollatamaz. Özel bir aralık (ör. `10/8`) kullanıcının
  ağına göre bir iş ya da VPN ağına yönlenebilir; bu, Mac'te yazılmış bir hedef olduğu için kabul
  edildi. Port
  1024-65535. Adres `/` ile başlar, yalnızca yazdırılabilir ASCII, OSC'nin özel karakterleri
  (`#*,?[]{}` ve boşluk) olmadan, en fazla 128 bayt.
- OSC argümanları yapılandırmadaki sabit, tipli değerlerdir (`i`, `f`, `s` en fazla 128 bayt ve
  NUL/kontrol karakteri yok, `T`/`F`; en fazla 8 argüman);
  fader ve döner yalnızca tek bir `f` (0...1, ya da `min`-`max` aralığına doğrusal) ekler. Paket en
  fazla 1 KiB; kontrol başına saniyede 30 paket (fader sınırı, protocol.md 2).
- Yanıt beklenmez, gelen UDP okunmaz. Hedefe yol yoksa (UDP akışı bekliyor ya da kapandı) basış tuşta "action_failed" olur ve akış
  sonraki basışta yeniden kurulur; kayıp datagram fark edilmez.

### 5.14 HomeKit (DeckHome yardımcısı)

HomeKit macOS'ta yalnızca Mac Catalyst uygulamalarına açıktır. DeckHost bir AppKit uygulaması
olduğu için aksesuarlara "DeckHome" adlı küçük bir Catalyst yardımcısı üzerinden erişir; mimari
Mixr'la (bölüm 8) aynıdır.

- **İmza:** Apple, HomeKit yetkisini Mac Catalyst için Developer ID profillerine vermez (yalnızca
  App Store ve geliştirme). DeckHome bu yüzden takımın geliştirme profiliyle, profile kayıtlı bu
  Mac için imzalanır (DeckRemote gibi, bölüm 14); `scripts/install-home.sh` kurar. Profil 1 yılda
  biter; betik 30 günden az kaldıysa uyarır. DeckHost'un Developer ID imzası değişmez.
- **Görünüm ve açılış:** DeckHome Dock'ta görünmez (`LSUIElement`), penceresi yoktur; ilk açılışta
  macOS'un Ev izni sorusunu (`NSHomeKitUsageDescription`) gösterir. Notarize edilen DeckHost'un içine
  geliştirme imzalı kod konamayacağı için ayrı bir uygulamadır (`/Applications/DeckHome.app`): kendini
  `SMAppService.mainApp` ile giriş öğesi yapar; DeckHost da yapılandırmada `home.*` eylemi varken
  DeckHome çalışmıyorsa onu `NSWorkspace` ile açar.
- **App Sandbox kapalıdır:** soket `~/Library/Application Support/deckOS/home/`'da durur ve DeckHost
  (sandbox'sız) ona bağlanır. HomeKit dışında yetki istenmez.
- **Uygulanabilirlik (ilk HomeKit PR'ında doğrulanır):** iOS'ta HomeKit yalnızca öndeki
  uygulamaya hizmet eder. Penceresiz `LSUIElement` Catalyst uygulamasının özellik yazıp
  okuyabildiği önce küçük bir denemeyle Efe'nin Mac'inde sınanır. Olmazsa DeckHome menü
  çubuğunda küçük bir simgeyle görünür kalır ve bu bölüm güncellenir.
- **Yerel API:** DeckHome sunucudur, DeckHost istemcidir. Unix soketi
  `~/Library/Application Support/deckOS/home/control.sock` (klasör 0700, soket 0600); bölüm 8'deki
  `getpeereid` uid denetimi, `lstat` sahiplik denetimi, satır 64 KiB, en fazla 4 istemci, ölü soket
  kuralları aynen geçerlidir. Ağ portu yoktur. Mesajlar protocol.md 12'dedir.
- **İmza denetimi:** DeckHome fiziksel cihazları yönettiği için bölüm 8'deki "aynı kullanıcı kapsam
  dışı" gerekçesine (Mixr yalnızca ses değiştirir) yaslanmaz: uid denetimine ek olarak karşı sürecin
  denetim jetonunu (`LOCAL_PEERTOKEN`) okur ve `SecCodeCopyGuestWithAttributes` ile karşının
  takımın imzasını taşıyan DeckHost (`com.efegunay.deckos.host`, takım kimliği) olduğunu doğrular;
  tutmazsa bağlantıyı kapatır. Aynı kullanıcının kodu DeckHost'u başka yoldan sürebilir; bu
  bölüm 2'deki kapsam dışı kuralıdır, denetim yalnızca düz soket bağlantısını kapatır.
- **Kapsam (v1), izin listesi:** yalnızca ışık, priz, anahtar ve fan hizmetlerinin açık/kapalı
  (`PowerState`, fanda `Active`) ve ışıkların parlaklık (`Brightness`) özellikleri. Denetim aksesuar
  değil hizmet başınadır. Listede olmayan her şey (kilit, garaj kapısı, kapı/pencere/perde motoru,
  güvenlik sistemi, kamera, termostat, vana…) listelenmez, değiştirilemez. Bir sahne (`HMActionSet`)
  yalnızca **bütün** eylemleri izin listesindeki hizmet türlerine ve özelliklere yazıyorsa listelenir
  ve çalıştırılır (DeckHome her çalıştırmada yeniden bakar). Sabit liste DeckCore'dadır
  (`HomeServiceKind`), Linux testleriyle. İzin verilen bir değişikliğin tetiklediği HomeKit
  otomasyonları (ör. "ışık açılınca kilidi aç") kullanıcının Ev'deki kendi kuralıdır, kapsam dışıdır.
- Yalnızca Ev uygulamasındaki birincil ev kullanılır.
- **Kimlikler:** yapılandırma aksesuarı ve sahneyi adıyla yazar (`"Salon lambası"`; 1-64 karakter,
  kontrol karakteri yok); DeckHost adı DeckHome'un listesinden hizmetin HomeKit UUID'sine çözer. Ad bulunamazsa ya da birden çok eşleşirse
  tuş "Bulunamadı" rozetiyle devre dışıdır. iPad'e ne UUID ne de ev/oda/aksesuar listesi gider;
  yalnızca yapılandırmadaki başlık, açık/kapalı (`active`) ve parlaklık (`value`).
- Ağdan gelen tek değer parlaklık sayısıdır, 0...1'e kırpılıp 0-100 tamsayıya çevrilir (K3).
  DeckHome isteği HomeKit'e yazmadan önce hizmet türünü izin listesine göre yeniden denetler
  (DeckHost'a da güvenmez).
- HomeKit uzaktan erişimi (Ev merkezi) deckOS'tan bağımsızdır; DeckHome yalnızca Mac'in Ev
  hesabındaki evi görür. VPN üzerinden de çalışır (tipli eylem, bölüm 9). "Mac'te onay iste"
  varsayılan kapalıdır.

### 5.15 Codex kullanım limitleri

`codex.fiveHour` ve `codex.sevenDay` kutucukları (protocol.md 7.6) Codex'in kullanım limitlerini
Claude'unkiler gibi gösterir.

- Kaynak yalnızca OpenAI'ın belgeli arayüzüdür: Codex CLI'ın `codex app-server` komutu (stdio
  üzerinde satır başına bir JSON-RPC mesajı) ve onun `account/rateLimits/read` yöntemi ile
  `account/rateLimits/updated` bildirimi. Belgesiz yollar (`~/.codex/auth.json`'daki jetonu okuyup
  ChatGPT'nin iç uç noktasını çağırmak) kullanılmaz: DeckHost Codex'in oturum dosyalarını okumaz,
  jeton görmez; oturumu ve ağ isteğini Codex kendisi yapar.
- DeckHost app-server'ı yalnızca yapılandırmada bir `codex.*` kutucuğu varken başlatır, son kutucuk
  kalkınca durdurur. DeckHost kapanınca app-server stdin'in kapandığını görüp çıkar.
- Çalıştırılabilir dosya yalnızca sabit yollarda aranır (`CodexAppServer.executableCandidates`:
  Homebrew, `/usr/local/bin`, `~/.local/bin`, `~/.npm-global/bin`, `~/.bun/bin`, Codex.app);
  kabuk yok, PATH araması yok, argüman yalnızca `app-server`. Çocuğun PATH'i dosyanın klasörü ve
  sabit sistem klasörleridir (npm başlatıcısı `node` arar). Bu, kullanıcının kendi kurduğu
  programdır; ağdan ya da iPad'den gelen hiçbir değer yola, argümana ya da yazılan satıra girmez
  (K3).
- DeckHost'un yazdığı satırlar DeckCore'daki sabit metinlerdir: `initialize`, `initialized` ve
  2 dakikada bir `account/rateLimits/read`. Konuşma (`thread/*`, `turn/*`) başlatılmaz, dosya ya da
  komut yöntemi çağrılmaz, sunucudan gelen istekler cevaplanmaz. 20 sn içinde `initialize`
  cevaplanmazsa ya da süreç çıkarsa 30 sn'den 10 dakikaya katlanan bekleyişle yeniden başlatılır.
- App-server çıktısı güvenilmez girdidir: 256 KiB'tan uzun satır okunmadan atılır, stderr
  okunmaz. `CodexAppServer.parse` yalnızca `primary`/`secondary` pencerelerinin `usedPercent`
  (0-100'e sıkıştırılır), `windowDurationMins` (1 dk-31 gün, dışı atılır) ve `resetsAt`
  (pozitif Unix saniyesi) alanlarını alır; plan, kredi, e-posta gibi alanlar çözülmez bile. Tip
  tutmayan pencere atılır; `resetsAt` yoksa (API'de isteğe bağlı) pencere kalır, kutucuk yalnızca
  yüzdeyi gösterir, sıfırlanma ve tempo göstermez. Sahte bir çıktı yalnızca ekrandaki sayıyı bozar.
- Okuma hata dönerse (çoğunlukla Codex'e ChatGPT ile değil API anahtarıyla girilmiştir) kutucuk
  "Limit okunamadı" yazar; daha önce limit okunduysa bu yazı üst üste üçüncü hatada çıkar, o
  zamana kadar son limitler kalır. Codex bulunamazsa "Codex bulunamadı" yazar ve DeckHost 10
  dakikada bir yeniden bakar. App-server hiç cevap vermeden çıkarsa (ör. `app-server`'ı olmayan
  eski bir Codex CLI) "Codex başlamadı" yazar.
- iPad'e yalnızca yüzde, sıfırlanma zamanı ve tempo gider. VPN üzerinden de gider; Claude
  limitleri gibi gizli sayılmaz.

### 5.16 iPad'den Claude'a sabit cevap (Claude Code channels)

iPad'de bir tuşa basınca Mac'te açık bir Claude Code oturumuna kısa, sabit bir mesaj gider
("Devam et", "Testleri çalıştır" gibi). Etkisi o oturuma istem yazmakla aynıdır: Claude araç
kullanabilir. Bu yüzden izin soruları (5.5) kadar hassastır. Tasarım Efe'nin 2026-12-11 kararıyla
Claude Code channels üzerine kuruludur; merge öncesi Codex incelemesi Efe'ye sorulur. Serbest
metin bu bölümün dışındadır; gelirse K1'i değiştirir, ayrı tasarım ister.

**Kaynak: belgeli channels arayüzü.** Claude Code "channels" (araştırma önizlemesi), stdio MCP
sunucusunun çalışan oturuma `notifications/claude/channel` ile mesaj itmesidir. Claude mesajı
`<channel source="deckos">` etiketiyle görür. Kendi kanalımız izin listesinde olmadığı için
oturum `claude --dangerously-load-development-channels server:deckos` ile başlar; Claude Code
açılışta bir onay sorar. Yalnızca etkileşimli oturumlar: `-p` ile bayrak yok sayılır. Pro, Max
ve Ultra planlarında `channelsEnabled` gerekmez; Team/Enterprise'da yönetici açar. Önizleme
olduğu için bayrak ya da sözleşme değişebilir; o zaman yalnızca bu özellik çalışmaz. Terminale
tuş basma, Erişilebilirlik ile yazma, konuşma dosyasına yazma kullanılmaz.

**Kanal yardımcısı.** Kanal sunucusu ayrı bir program değil, DeckHost'un kendisidir:
`DeckHost.app/Contents/MacOS/DeckHost --claude-channel` uygulama arayüzü açmadan yalnızca kanal
olarak çalışır (Node ya da Bun gerekmez).

- MCP `initialize`'da yalnızca `experimental["claude/channel"]: {}` bildirir. Araç (`tools`)
  sunmaz: Claude geri yazamaz, iPad'e metin gelmez. `claude/channel/permission` bildirmez: izinler
  5.5'teki hook ile, kendi kurallarıyla kalır; kanal izin vermez, izin sorusunu ya da Claude'un
  sorusunu (`AskUserQuestion`) cevaplamaz.
- `instructions` sabit metindir: mesajın kullanıcının iPad'den gönderdiği, Mac'te önceden tanımlı
  kısa bir cevap olduğunu söyler. Mesaj `content` olarak, `meta` olmadan itilir.
- Yardımcı DeckHost'a `~/Library/Application Support/deckOS/run/channel.sock` (klasör 0700, soket
  0600) üzerinden bağlanır. Bağlanmadan önce klasörün ve soketin kendi kullanıcısına ait
  olduğunu, sembolik bağ olmadığını ve soketin gerçekten soket olduğunu denetler; bağlanınca
  karşı tarafın kullanıcı kimliğini (`getpeereid`) kendi kimliğiyle karşılaştırır. Eski soket ve
  104 baytlık `sun_path` kuralı 5.5'tekiyle aynıdır.
- DeckHost bağlanan sürecin kullanıcı kimliğini (`LOCAL_PEERCRED`) denetler, süreç kimliğini
  kendisi okur (`LOCAL_PEERPID`); yardımcının beyanına güvenmez. Sürecin çalıştırılabilir dosyası
  (`proc_pidpath`) DeckHost'un kendi dosyası değilse bağlantıyı kapatır. Yardımcının üst süreci
  (`proc_pidinfo`) Claude Code oturumudur; DeckHost o sürecin çalışma klasörünün son bileşenini
  (kontrol karakterleri atılır, en fazla 32 karakter, 5.4 gibi) yalnızca tuşta göstermek için
  okur. Yardımcı hiçbir şey beyan etmez.
- Çerçeve: satır başına bir JSON, en fazla 4 KiB. DeckHost yalnızca `{"text": "..."}` gönderir;
  yardımcı metni aynı kuralla (aşağıda) yeniden denetler, tutmazsa atar. Aynı anda en fazla 16
  yardımcı; 17. bağlantı hemen kapatılır. Yardımcıdan gelen her bayt bağlantıyı kapatır
  (yardımcı hiçbir şey göndermez). Aynı Claude Code sürecinden ikinci yardımcı gelirse ikisi de
  hedef olamaz.
- DeckHost kapalıysa yardımcı 5 sn'de bir yeniden bağlanmayı dener; stdin kapanınca (Claude Code
  çıktı) kendisi de çıkar. `install-host.sh` güncellerken yalnızca menü uygulamasını kapatır:
  adı DeckHost olan ve komut satırı `.../Contents/MacOS/DeckHost --claude-channel` olmayan
  süreç kimliklerine sinyal gönderir. Açık oturumların yardımcıları kapatılmaz; 5 sn'lik
  döngüyle yeni kopyaya bağlanmaları beklenir (Mac'te doğrulanacak). Yardımcı ağ dinlemez,
  DeckHost'tan başka yerden metin almaz.
- DeckHost kapalıyken soket yolunu aynı kullanıcının başka bir süreci tutup yardımcıya metin
  verebilir. Aynı kullanıcının süreçleri `~/.claude` ayarlarını zaten değiştirebildiği için bu
  tehdit modelinin dışındadır (bölüm 2); başka kullanıcı `run/` klasörüne yazamaz ve uid
  denetiminden geçemez.

**Kurulum.** Paneldeki "Claude'a cevaplara izin ver" satırının "Kur…" düğmesi panoya iki satır
koyar (köprünün `settings.json` JSON'una karışmasın diye ayrı düğme, 5.2, 5.4): `claude mcp add --scope user deckos -- <DeckHost yolu>
--claude-channel` ve `alias claude-deck='claude --dangerously-load-development-channels
server:deckos'`. `~/.claude.json`'ı ve kabuk dosyalarını DeckHost değiştirmez. Ayrı takma ad
bilerek seçildi: bayrak her `claude` çağrısına eklenmez.

**Eylem: `claude.reply`.** Cevap metni yalnızca Mac'teki yapılandırmadadır (K2):
`{ "type": "claude.reply", "text": "Devam et" }`. iPad yalnızca tuşa basıldığını bildirir
(`input`); K1 değişmez, yeni mesaj yoktur. Metin ağdan değer almaz (K3).

- **Metin kuralı** (yapılandırma yüklenirken ve yardımcıda): 1-500 Unicode skaleri, en fazla 6
  satır. Yalnızca harf (L), rakam (N), noktalama (P), simge (S), U+0020 boşluk ve satır sonu
  (U+000A). Biçim karakterleri (Cf; sıfır genişlikli, bidi, etiket karakterleri U+E0000-E007F),
  değişken seçiciler, birleşik işaretler (M), diğer boşluklar, özel kullanım ve atanmamış
  karakterler reddedilir; ayrıca Unicode'un `Default_Ignorable_Code_Point` karakterleri ve boş
  görünen U+115F, U+1160, U+3164, U+FFA0, U+2800, U+1D159 da reddedilir. Böylece görünmeyen ek
  metin taşınamaz. Türkçe harfler (L) serbesttir; renkli emoji (U+FE0F, U+200D içerir) yüklenmez.
- **Genel anahtar:** `settings.claudeReplies` (varsayılan kapalı, menüde anahtar). Kapalıyken
  her `claude.reply` ve `claude.target` basışı `action_failed` döner. İçe aktarılan
  yapılandırmada bu ayar kapalı gelir (5.5'teki `claudeApprovals` gibi).
- **İçe aktarılan** yapılandırmadaki `claude.reply` eylemleri betikler gibi kapalı gelir (K4):
  Mac'te metnin tamamıyla listelenir, kullanıcı tek tek açar.
- **Hangi cihaz:** yalnızca Mac'te işaretli cihazlar. 5.5'teki işaret genişler ve adı "Claude'a
  cevap verebilir" olur: tek işaret hem izin sorularını hem sabit cevapları kapsar. Aşağıdaki
  cihaz ve VPN kuralları `claude.target` için de geçerlidir: işaretsiz ya da VPN'den bağlı cihaz
  hedefi değiştiremez. İşaretsiz cihazdan basış `action_failed` döner. Tuş durumu bütün bağlantılara
  aynıdır (protocol.md 8); cihaza göre soluklaştırma yoktur.
- **VPN:** VPN üzerinden gelen bağlantıda `action_failed` (5.5 ile aynı); v1'de açan ayar yok.
- **Hedef oturum host'ta seçilir**, iPad'den gelmez. Adaylar yalnızca bağlı yardımcılardır; hook
  verisi (5.4) hedef seçmede kullanılmaz, çünkü 4318'e başka kullanıcı da yazabilir. Varsayılan
  hedef en son bağlanan yardımcının oturumudur. Birden çok oturum varsa `claude.target`
  eylemi (`{ "type": "claude.target" }`, iPad'den yalnızca basma) hedefi sıradaki oturuma
  geçirir; seçim host'ta tutulur, bütün cihazlar aynı hedefi görür. Hedef oturum kapanınca
  hedef en son bağlanana döner. DeckHost yeniden başlayınca yardımcılar yeniden bağlanır ve
  varsayılan hedef rastgele olabilir; tuş hedefi gösterdiği ve basış gösterilene gittiği için
  yanlış oturuma gitmez.
- **Gördüğün hedefe gider:** tuşun `subtitle`'ı hedefi gösterir (`→ deckOS`; klasör adı aynı olan
  iki oturumda `→ deckOS (2)`), hedef yoksa `Açık oturum yok` ve `enabled: false`. Host her
  bağlantıya en son gönderdiği hedefi tutar; basış anında hedef değişmişse gönderilmez,
  `action_failed` döner ve yeni hedef gider.
- **Zamanlama:** channels teslim onayı vermez; başarı "yardımcı yazdı" demektir. Claude çalışıyorsa
  ya da bir izin sorusunda bekliyorsa mesaj Claude Code'da sıraya girer ve tur bitince yeni bir
  talimat olarak okunur; izin sorusunu cevaplamaz. Bu sırayı deckOS değil Claude Code tutar;
  deckOS'un kendisi basışı biriktirmez (K7). Tuşun `note`'u bunu söyler: "Claude meşgulse tur
  bitince okur".
- **Hız:** oturum başına 3 sn'de en fazla bir cevap; arada gelen basış yok sayılır. Basılı tutma
  tekrarlamaz.
- **Günlük:** yalnızca "claude.reply gönderildi/başarısız" ve `controlID`; metin ve klasör adı
  günlüğe yazılmaz (5.5 ve bölüm 11 ile aynı).

**Bilinen sınırlar.** Bayrakla başlatılmamış oturum aday değildir. Kanal Claude'un cevabını geri
getirmez; sonucu iPad oturum listesinde durum olarak görür. Channels önizlemeden çıkarsa ya da
kanal izin listesine eklenmek eklenti paketlemesi isterse kurulum değişir.

**Bitti şartı (kod PR'ı).** Mac'te doğrulanacaklar: Claude Code stdio MCP sunucusunu kabuk
olmadan doğrudan başlatıyor (yardımcının üst süreci Claude Code); `--dangerously-load-development-channels
server:deckos` user kapsamındaki sunucuyu yüklüyor; mesaj boşta oturumda hemen, çalışan
oturumda tur sonunda okunuyor; bir izin sorusu ya da `AskUserQuestion` açıkken gelen cevap o
sorunun cevabı sayılmıyor (terminalde soru açık kalıyor). Biri tutmazsa kod PR'ı açılmadan bu bölüm güncellenir.

### 5.17 Claude limitleri `/usage` ile ve Mac dışı kullanım tahmini

Claude limit kutucukları (`claude.fiveHour`, `claude.sevenDay`) Mac'te açık bir Claude Code oturumu
yokken de güncel kalır; `claude.offMac` kutucuğu Mac dışındaki (bulut oturumları, claude.ai
sohbetleri, başka bilgisayarlar) kullanımın tahminini gösterir (protocol.md 7.6).

- Kaynak Claude Code'un belgeli arayüzüdür: `claude -p /usage --output-format stream-json`
  çıktısındaki assistant mesajının `usage_report` alanı (Agent SDK `SDKUsageReport`). `/usage`
  yerel bir komuttur: model isteği yapmaz, token harcamaz (Mac'te 2026-12-11'de doğrulandı:
  `total_cost_usd` 0, `num_turns` 0). Belgesiz uç nokta, cookie ya da Claude Code'un oturum
  dosyaları kullanılmaz; oturumu ve ağ isteğini Claude Code kendisi yapar.
- DeckHost komutu yalnızca yapılandırmada bu üç kutucuktan biri varken, 10 dakikada bir çalıştırır
  (kullanım uç noktasının kendi hız sınırı var). Rapor gelmezse bekleyiş bir saate kadar katlanır;
  kutucuk son değeri gösterir. Çalıştırma 60 sn'de, 1 MiB çıktıda kesilir (önce SIGTERM, 3 sn
  sonra SIGKILL; çıktı borusu kapanmasa da okuma süre dolunca biter); stderr okunmaz.
- Çalıştırılabilir dosya yalnızca sabit yollarda aranır (`ClaudeUsageCommand.executableCandidates`:
  `~/.local/bin`, `~/.claude/local`, Homebrew, `/usr/local/bin`, `~/.npm-global/bin`,
  `~/.bun/bin`); kabuk yok, PATH araması yok, argümanlar sabit (K3). Çalışma klasörü DeckHost'un
  Application Support klasörüdür (bir projenin ayarı okunmaz). `--no-session-persistence` dökümü
  diske yazdırmaz; `--strict-mcp-config` hiçbir MCP sunucusunu (5.16'daki `deckos` yardımcısı
  dahil) başlatmaz; çocuğa `DISABLE_AUTOUPDATER=1` verilir; `--settings {"disableAllHooks":true}` bu çalıştırmanın oturum listesine (5.4)
  ve izin hook'una (5.5) düşmesini önler.
- Çıktı güvenilmez girdidir: `ClaudeUsageCommand.parse` yalnızca `rate_limits.limits[]`
  satırlarının `kind` (`session` = 5 saat, `weekly_all` = haftalık; diğerleri atılır), `percent`
  (0-100'e sıkıştırılır) ve `resets_at` (ISO 8601, 2000-2100) alanlarını alır; en fazla 16 satır.
  Oturum toplamları, kredi ve hesap bilgisi çözülmez bile. Sahte bir çıktı yalnızca ekrandaki
  sayıyı bozar.
- Statusline köprüsü (5.2) ve `/usage` raporundan hangisi daha yeniyse kutucuk onu gösterir.
- **Tahmin.** 5 saatlik yüzdenin iki rapor arasındaki artışından, aynı arada Mac'teki oturumların
  harcadığı (statusline `cost.total_cost_usd`, oturum başına artış) düşülür. Yüzde başına dolar,
  yalnızca Mac'in harcadığı aralıklardan öğrenilir (en az %3 ve $0,10); Mac dışı kullanım karışan
  aralık oranı düşürdüğü için son 24 oranın üst çeyreği kullanılır. Oranlar (yalnızca sayılar)
  UserDefaults'ta saklanır. Token tahmini Mac oturumlarının token/dolar oranıyla yapılır. Hepsi
  liste fiyatıyla kaba tahmindir; planın gerçek token bütçesi yayımlanmaz, yüzdeler tam sayıdır.
- iPad'e yalnızca yüzdeler, sıfırlanma zamanı, tempo ve tahmin sayıları gider; VPN üzerinden de.

## 6. Anahtar ve veri saklama

| Veri | Yer | Koruma |
|---|---|---|
| Host özel anahtarı | Mac Keychain (bölüm 4.1) | Senkronize değil; takım imzasında (Developer ID, Xcode Run) veri koruma Keychain'i, `keychain-access-groups` ve `AfterFirstUnlockThisDeviceOnly`; yetkisiz derlemede giriş Keychain'i ve yalnızca DeckHost'a açık erişim listesi |
| Cihaz listesi | `~/Library/Application Support/deckOS/devices.json` | Dosya `0600`, klasör `0700`; açık anahtarlar ve cihaz başına "Claude'a cevap verebilir" işareti (bölüm 5.5, 5.16) |
| Yapılandırma | `~/Library/Application Support/deckOS/config.json` | `0600`; `schemaVersion` alanı |
| Cihaz özel anahtarı | iPad Secure Enclave | Dışa aktarılamaz, `ThisDeviceOnly` |
| Sabitlenen parmak izi, `hostID`, adres | iPad Keychain | `AfterFirstUnlockThisDeviceOnly` |
| İtme token'ı (bölüm 5.11) | `~/Library/Application Support/deckOS/push-auth` (hazır `Authorization` başlık satırı) | Dosya `0600`, klasör `0700`; yalnızca bu Mac'teki betikler için |
| OBS WebSocket parolası (bölüm 5.12) | Mac Keychain, servis `com.efegunay.deckos.obs` | Host anahtarı gibi (bölüm 4.1): veri koruma Keychain'i, erişim grubu, `WhenUnlockedThisDeviceOnly`; yetkisiz derlemede giriş Keychain'i; config.json'a yazılmaz |
| Önbellek (yerleşim, ikonlar) | iPad Caches | Gizli değil; eylem tanımı içermez |

## 7. Ağ yüzeyi ve sınırlar

- Host yalnızca en az bir eşleşmiş cihaz varken ya da eşleştirme kipi açıkken dinler.
- Kaynak adres süzgeci (derinlemesine savunma, kimlik doğrulamanın yerine geçmez): varsayılan
  olarak yalnızca loopback, link-local (`169.254/16`, `fe80::/10`) ve host'un fiziksel ağ
  arayüzlerinden (Wi-Fi, Ethernet) birine doğrudan bağlı bir önekteki adresler kabul edilir.
  Böylece evdeki global IPv6 adresleri de çalışır, ama yönlendirilen uzak adresler girmez. VPN
  arayüzleri (`utun*`) ve onlara ait aralıklar (ör. `100.64.0.0/10`, `fd7a:115c:a1e0::/48`)
  varsayılan olarak reddedilir. Reddedilen bağlantı TLS'den önce kapatılır. VPN için bölüm 9.
  Uygulama (Aşama 5): `SourceAddressFilter` (DeckCore, Linux'ta testli) her bağlantıda Mac'in
  güncel arayüz öneklerine (`getifaddrs`) göre karar verir. Fiziksel arayüz `en*` ve `bridge*`;
  VPN arayüzü `utun*`, `ipsec*`, `ppp*`, `tun*`, `tap*`, `wg*`. IPv4-mapped IPv6 adresi IPv4
  sayılır. VPN aralığı, onunla çakışan fiziksel bir önekten önce gelir: VPN adresi hiçbir zaman
  yerel sayılmaz. Adı çözülmemiş ya da ayrıştırılamayan kaynak reddedilir. Dinleyici ayrıca
  hücresel arayüzleri, ayar kapalıyken VPN (`other`) arayüzlerini de dinlemez.
- Bağlantı, çerçeve boyutu, mesaj hızı ve süre sınırları protocol.md bölüm 2'deki tablodadır.
  Kimliği doğrulanmamış yarım bağlantılar en fazla 8 tanedir; fazlası hemen kapatılır.
- Bonjour TXT kaydı yalnızca `hid` ve `pv` taşır.

## 8. Mixr yerel API

- Unix domain socket `~/Library/Application Support/Mixr/control.sock`; klasör `0700`,
  soket `0600`. Ağ portu yok.
- Mixr her bağlantıda `getpeereid` (`LOCAL_PEERCRED`) ile karşı uid'i okur; kendi uid'inden farklıysa
  kapatır. Aynı kullanıcının diğer süreçleri kapsam dışıdır (bölüm 2): Mixr zaten yalnızca ses
  düzeyi ve çıkış cihazı değiştirir.
- Mixr ad-hoc imzalıdır; bu yüzden karşı sürecin imzasına göre kimlik doğrulama güvenilir değildir
  ve kullanılmaz.
- API yalnızca tipli komutlar içerir (protocol.md bölüm 9); dosya yolu, komut ya da betik almaz.
  Değerler Mixr'ın mevcut `AppVolume.clampedVolume` kuralıyla kırpılır.
- DeckHost yalnızca kendi kullanıcısına ait bir sokete bağlanır (`lstat`: soket ve sahibi aynı
  uid). Gönderdiği `appID`/`outputUID` Mac'teki yapılandırmadan gelir (1...512 bayt, kontrol
  karakteri yok); ağdan gelen tek şey 0...1'e kırpılmış sayıdır (K3).
- Mixr tarafı sınırları: satır 64 KiB, en fazla 4 istemci, okumayan istemci 1 MiB'ta kapatılır,
  `hello` önce gelmezse bağlantı kapanır. Canlı başka bir soket ya da soket olmayan bir dosya
  silinmez.
- Mikrofon (2026-12-11): API sistem giriş cihazını sessize alıp açabilir. Aynı kullanıcının bir
  süreci bunu yapabilir; mikrofonun sesini okuyamaz, yalnızca sessiz ayarını değiştirir. Bas-konuş
  tutuşu bir kiralamadır: en fazla 10 s, yenilenmezse ve her durumda 60 s sonunda, bağlantı
  kapanınca, uykudan uyanınca ya da giriş cihazı değişince mikrofon yeniden sessize alınır. Biten
  bir tutuşu (mutlak sessize alma, uyanma, cihaz değişikliği) aynı basışın gecikmiş yenilemeleri
  yeniden açamaz; yalnızca yeni bir basış (`holdID`, protocol.md 9.2) açar. iPad bu eylemi yalnızca
  Mac'te tanımlı bir tuşla tetikler (K2); ağdan değer gelmez.

## 9. Uzaktan erişim (VPN)

Aşama 5'te eklendi; Mac'teki ayar varsayılan olarak kapalıdır:

- Yalnızca kullanıcının kendi VPN'i (ör. Tailscale) üzerinden. Port yönlendirme, UPnP, NAT
  delme ya da üçüncü taraf aktarma sunucusu kullanılmaz ve önerilmez.
- Kimlik doğrulama ağ yolundan bağımsızdır (bölüm 4); VPN üzerinden aynı sabitleme ve cihaz
  anahtarı kullanılır, ek güvenlik katmanı gerekmez.
- Mac'te "VPN üzerinden erişime izin ver" ayarı kapalıyken VPN arayüzlerinden gelen bağlantılar
  reddedilir (bölüm 7). Açılınca `utun*` arayüzlerinin önekleri (Tailscale için `100.64.0.0/10`
  ve `fd7a:115c:a1e0::/48`) kaynak süzgecine eklenir.
- VPN üzerinden gelen bağlantılarda kabuk ve AppleScript eylemleri varsayılan olarak
  çalışmaz (`action_failed`, Mac'te günlük kaydı). Tipli eylemler (Mixr, uygulama aç, kısayol,
  Shortcuts) çalışır. Kullanıcı bunu Mac'te ayrı bir "uzaktan bağlantılarda betik çalıştır"
  ayarıyla açabilir (karar 2026-12-10).
- VPN üzerinden bağlı iPad'e Claude Code izin soruları gösterilmez ve oradan cevap kabul
  edilmez; v1'de bunu açan bir ayar yoktur (bölüm 5.5).
- Uygulama (Aşama 5): ayarlar `config.json` içinde `settings.allowVPN` ve
  `settings.allowScriptsOverVPN`; içe aktarmada ikisi de kapalı gelir (K4). "VPN üzerinden
  erişime izin ver" menüden açılır, "uzaktan bağlantılarda betik çalıştır" yalnızca dosyadan.
  Kaynak süzgeci bağlantıyı VPN olarak işaretler (`HostConnection.overVPN`); bu bağlantıda
  betik kontrolleri devre dışı görünür ve basılırsa `action_failed` döner. Ayar kapatılınca açık
  VPN bağlantıları hemen kapatılır.
- Host sabit TCP 48590'da dinler (protocol.md 2). Port yalnızca Mac'in kendi arayüzlerinde
  açılır; internete açılması için kullanıcının yönlendirici ayarı gerekir, deckOS bunu yapmaz ve
  süzgeç internet adreslerini zaten reddeder.
- Remote'un sakladığı uzak adres (QR `a` ya da elle) yalnızca nereye bağlanılacağını söyler.
  Sahte bir adres ya da DNS yanıtı saldırgana bağlantı açtırsa da sabitleme (4.1) TLS'yi keser.
  Eşleştirme VPN üzerinden de aynıdır: QR'ı görmek ve Mac'te onay gerekir.

## 10. İzinler

### macOS (DeckHost)

| İzin / ayar | Neden | Nasıl |
|---|---|---|
| Yerel Ağ (macOS 15+) | Dinleme ve Bonjour; ev ağındaki bir OSC hedefine gönderim (bölüm 5.13) | `NSLocalNetworkUsageDescription`, `NSBonjourServices` = `_deckos._tcp` |
| Erişilebilirlik | Kısayol ve medya tuşu olayı göndermek, pencereyi başka ekrana taşımak (bölüm 5.1) | TCC; ayar yoksa tuş "izin gerekli" rozeti gösterir |
| Otomasyon (Apple Events) | AppleScript; Müzik ve Spotify'da oynat/duraklat (bölüm 5.1), hedef uygulama başına | `NSAppleEventsUsageDescription` ve hardened runtime yetkisi `com.apple.security.automation.apple-events` |
| Keychain | Host anahtarı | Kendi öğeleri; ek yetki yok |
| Hardened runtime | Notarize ve kod enjeksiyonuna karşı | Açık |
| App Sandbox | Kapalı | Erişilebilirlik ile olay gönderme, keyfi Apple Events ve kabuk eylemleri sandbox ile çalışmaz. Bu, K1-K8'i daha önemli kılar. |

DeckHost ses yakalama izni istemez; ses Mixr'dadır.

DeckHost Ev (HomeKit) izni istemez; o DeckHome'dadır (bölüm 5.14): `NSHomeKitUsageDescription`,
`com.apple.developer.homekit` yetkisi, geliştirme profili. MIDI ve OSC ek izin istemez (OSC yerel
ağ adresine giderse macOS 15+ Yerel Ağ izni zaten DeckHost'ta vardır).

### iPadOS (DeckRemote)

| İzin | Neden | Nasıl |
|---|---|---|
| Yerel Ağ | Bonjour ve bağlantı | `NSLocalNetworkUsageDescription`, `NSBonjourServices` = `_deckos._tcp` |
| Kamera | Eşleştirme QR'ı | `NSCameraUsageDescription` |

## 11. Günlükler

- `os.Logger` kullanılır. Eşleştirme sırrı, QR içeriği, `nonce`, imzalar, `cb`, özel anahtarlar
  ve betik içeriği hiçbir zaman günlüğe yazılmaz.
- Başarısız doğrulama, eşleştirme reddi, sınır aşımı ve iptal edilen cihazın bağlanma denemesi
  kaynak adresle birlikte günlüğe yazılır (cihaz adı `privacy: .private`).

## 12. Uygulama ve inceleme kuralları

- Eşleştirme, kimlik doğrulama, dinleyici, eylem çalıştırıcı, Keychain ve Mixr soket istemcisi
  kodu eklendiğinde yolları CLAUDE.md "Risky areas" altına yazılır. Bu koda dokunan her PR,
  proje talimatlarının 4. kuralına göre (`.claude/lead-instructions.md`, kural 4) merge öncesi
  ek bir Codex incelemesi alır.
- Claude Code izin soruları (bölüm 5.5): izin listesi, izin modu, `summary` ve URL kuralı,
  karakter işaretleme ve `canAllow` kuralları DeckCore'da (`ClaudePermissionRequest`) Linux
  testleriyle kapsanır; soket sunucusu ve betik CLAUDE.md "Risky areas"a yazılır.
- Claude'a sabit cevap (bölüm 5.16): metin kuralı, hedef seçimi ve sırası, "hedef değişti"
  denetimi, ayar/cihaz/VPN kapıları DeckCore'da Linux testleriyle kapsanır; yardımcı modu ve
  soket sunucusu CLAUDE.md "Risky areas"a yazılır.
- Kriptografi CryptoKit ile yapılır; Linux'ta DeckCore testleri için aynı API'yi veren
  `swift-crypto` kullanılır (yalnızca Linux'ta bağlanır). Kendi kriptografi ilkelimizi yazmayız.
  Host sertifikası DeckCore'da DER olarak kurulur (`HostCertificate`), imzayı Keychain'deki host
  anahtarı atar; özel anahtar DeckCore'dan geçmez.
- Aşama 2 (ince dilim) durumu: eşleştirme, kimlik doğrulama, kimlik doğrulama öncesi sınırlar,
  `key` `down` hız sınırı ve basılı tuş kaydı uygulandı. Kaynak adres süzgecinin (bölüm 7) yalnızca
  VPN ve hücresel arayüzleri dinlememe kısmı var (`prohibitedInterfaceTypes`); önek denetimi
  Aşama 5'te, `icon.request` bayt bütçesi (bağlantı başına 32 MiB/dk) Aşama 7'de eklendi. Fader/döner hız sınırı
  (kontrol başına 30/s) ve sürüklenen fader kaydı Aşama 4'te eklendi. WebSocket yolu
  (`/v1`) host'ta denetlenmez. WebSocket ileti sınırı bağlantı başına tek değer olduğu için kimlik doğrulama
  öncesinde de 1 MiB'a kadar çerçeve tamponlanır, sonra 8 KiB denetimiyle bağlantı kapanır. Host
  anahtarı için veri koruma Keychain'i `keychain-access-groups` yetkisi ister; Aşama A'da (imzalı
  dağıtım) eklendi (bölüm 4.1, 14).
- Aşama 3 (temel eylemler) durumu: `app.open`, `keyboard.shortcut`, `shortcuts.run` ve `system`
  eylemleri çalışır (`Apps/DeckHost/ActionRunner.swift`). Kestirmeler ve `pmset` K8'in 30 s,
  tek-çalışma ve en fazla 4 sınırına uyar (`RunningActions`). "Mac'te onay iste" engellemeyen bir
  uyarı penceresidir; varsayılan düğme "Vazgeç", 30 s'de yanıt yoksa iptal. Erişilebilirlik izni
  her saniye okunur; eksikse ilgili tuşlar devre dışı ve "İzin gerekli" rozetlidir (bölüm 10).
  Otomasyon izni soru sormadan okunamadığı için verilmiş sayılır; macOS ilk kullanımda sorar.
  Yapılandırma menüden yeniden yüklenir; eylemi değişen basılı tuşlar iptal edilir (protocol.md
  6.4). Biçim: [config.md](config.md).
- Aşama 5 (sayfalar, medya tuşları, uzaktan erişim) durumu: sayfa tuşları bağlantı başına
  görünümü değiştirir, Mac'te bir şey çalıştırmaz (bölüm 5, protocol.md 7.3). Medya tuşları
  (`media.key`: oynat/duraklat, sonraki/önceki, ses aç/kıs/kapat) Mac klavyesinin sistem olayını
  gönderir ve Erişilebilirlik izni ister; ağdan yalnızca "basıldı" gelir (K3). Kaynak adres
  süzgeci (bölüm 7) ve VPN erişimi (bölüm 9) uygulandı.
- Aşama 6 (dinamik sayfalar) durumu: uygulama ve ses sayfaları, menüler, ekrana taşıma, normal
  çıkış ve Müzik/Spotify oynat/duraklat bölüm 5.1'e göre uygulandı
  (`DeckCore/DynamicPages.swift`, `Apps/DeckHost/DesktopMonitor.swift`, `WindowMover.swift`).
  `app.open`'ın isteğe bağlı `display` alanı ekran adıyla eşleşir; eşleşen ekran yoksa uygulama
  yalnızca açılır.
- DeckCore'da (Linux CI) en az şu testler olur: `enc` ve `T_pair`/`T_auth` test vektörleri;
  kimlik doğrulamadan önce izinli olmayan mesajın bağlantıyı kapatması; boyut ve hız sınırları
  (`up`/`cancel`/`end`'in hiç atılmaması dahil); basılı tuş varken yerleşim değişince `cancel`
  uygulanması; kaynak adres süzgeci;
  aralık dışı ve sayı olmayan değerlerin reddi; bilinmeyen `controlID`; `stale_layout`;
  kopan bağlantıda `cancel`; içe aktarılan betik eylemlerinin kapalı gelmesi.

## 13. Plan belgesindeki güvenlik notlarının karşılığı

Kaynak: "deckOS: brief incelemesi ve geliştirme planı", Güvenlik ve İzinler bölümleri.

| Plan notu | Karşılığı |
|---|---|
| Shell ve AppleScript ağdan tetiklenebilir; "şifreli trafik" yetmez, somut tasarım gerekir | Bölüm 3 (K3, K4, K8), bölüm 5 |
| Eşleştirmede QR içinde Mac'in sertifika parmak izi | Bölüm 4.2 adım 2 |
| TLS ile sertifika sabitleme | Bölüm 4.1 |
| Cihaz başına iptal edilebilir anahtar | Bölüm 4.2 adım 3 ve 8, bölüm 4.4 |
| iPad yalnızca "tuş X basıldı" gönderir, asla komut metni göndermez; komutlar Mac'te yaşar | K1, K2; protocol.md bölüm 6. Tek istisna: Mac'in açtığı Claude Code izin sorusuna evet/hayır (bölüm 5.5) |
| Kod "Risky areas" kapsamında, proje kuralı 4'e göre ek inceleme | Bölüm 12 |
| AppleScript için hedef uygulama başına Automation izni ve `com.apple.security.automation.apple-events` | Bölüm 10, macOS |
| iOS Yerel Ağ izni (`NSLocalNetworkUsageDescription`, `NSBonjourServices`) | Bölüm 10, iPadOS |
| Kısayol tuşu Accessibility ister | Bölüm 10, macOS |
| Uzaktan erişim sonra, VPN (Tailscale gibi) ile çalışabilir tasarım | Bölüm 9; protocol.md bölüm 10 |
| Mixr sesi sahiplenir, Deck komut yollar | Bölüm 8; protocol.md bölüm 9 |

## 14. Kararlar (2026-12-10, Efe)

- Dağıtım imzası: DeckHost Developer ID ile imzalanır ve notarize edilir; DeckRemote aynı ücretli
  Apple Developer hesabıyla imzalanır (ücretsiz hesapla iPad'e kurulan uygulama 7 günde sona
  erer). Bu yüzden host anahtarı veri koruma Keychain'inde tutulur (bölüm 4.1); ad-hoc yedek yol
  yalnızca yerel geliştirme içindir. macOS izinleri güncellemeler arasında korunur.
- Uygulama (2026-12-11): `scripts/install-host.sh` arşivler, Developer ID ile dışa aktarır,
  .dmg'yi imzalar, `notarytool` ile notarize eder, damgalar (staple) ve Gatekeeper'a sordurur;
  imza Developer ID değilse ya da erişim grubu yoksa kurmaz. Apple Development kopyasından geçiş
  bir kez `--new-identity` ister: macOS izinleri yalnızca DeckHost için sıfırlanır
  (`tccutil reset All com.efegunay.deckos.host`), iPad bir kez yeniden eşleşir (bölüm 4.1 göç).
  Notarization bilgileri Mac'in Keychain'indeki `notarytool` profilinde durur, repoda değil.
  Adımlar: [release.md](release.md). DeckRemote'u `scripts/install-remote.sh` kurar: takımın
  geliştirme profiliyle imzalar, profilin takımı farklıysa ya da 30 günden önce bitiyorsa
  (ücretsiz hesap) kurmaz.
- "Mac'te onay iste" (K8): varsayılan kapalı, yalnızca geri alınamayan sistem eylemlerinde açık.
- Uzaktan erişimde betik eylemleri varsayılan olarak çalışmaz (bölüm 9).
- iPad'den Claude Code izni (bölüm 5.5): tasarım onaylandı; iPad'de komut metni görünür,
  VPN'de kapalı, soru ömrü 60 s, yalnızca bu seferlik izin, merge öncesi Codex incelemesi.
  İnceleme sonrası eklenenler (daha sıkı): araç izin listesi; dosya araçları iPad'den yalnızca
  reddedilir (Efe, 2026-12-10); kesilen ya da ASCII dışı karakter içeren istekte "İzin ver" yok;
  yalnızca `default` ve `acceptEdits` modlarında yönlendirme; cevap verebilecek cihaz Mac'te
  tek tek işaretlenir.
- Aşama C (2026-12-11): Efe HomeKit kullanıyor; Home Assistant, Spotify Web API ve Plex şimdilik
  plan dışı. HomeKit Developer ID ile imzalanamadığından DeckHome geliştirme profiliyle imzalanır
  (bölüm 5.14). İtilen değerler, OBS ve OSC yalnızca bu Mac'e ya da yerel adreslere bağlanır;
  yerel ağa açılan yeni bir dinleyici yoktur.
- iPad'den Claude'a sabit cevap (bölüm 5.16, Efe 2026-12-11): Claude Code channels üzerinden;
  cevaplar Mac'te tanımlı `claude.reply` eylemleri (K1 değişmez), serbest metin sonra ve ayrı
  tasarımla.

### 14.1 Çökünce yeniden başlama (2026-12-11)

- "Girişte aç" açıkken DeckHost kullanıcı başına bir launch agent olarak çalışır
  (`SMAppService.agent`, plist uygulama paketinde `Contents/Library/LaunchAgents`): `RunAtLoad`,
  `KeepAlive` = `SuccessfulExit: false`, `ThrottleInterval` 10 s, yalnızca Aqua oturumu. Çöken
  ya da öldürülen DeckHost'u launchd yeniden açar; normal çıkış (menü, ⌘Q, SIGTERM) 0 ile çıkar
  ve kapalı kalır. Root, yeni yetki ya da yeni izin yoktur; Keychain anahtarı ve eşleşmeler aynı
  imzalı ikili dosyada kaldığı için değişmez. Önceki `SMAppService.mainApp` kaydı bir kez agent'a
  taşınır.
- Tek kopya: kurulu kopya açılırken başka bir DeckHost hâlâ çalışıyorsa en çok 5 s bekler,
  çalışmaya devam ederse 0 ile çıkar (agent kopyası da; launchd döngüye girmez). Agent açıkken
  launchd dışında açılan kopya (anahtar yeni açıldı ya da ⌘Q sonrası Finder'dan açıldı), açıldıktan
  sonra launchd'nin kopyası çalışıyorsa ya da `/bin/launchctl kickstart
  gui/<uid>/com.efegunay.deckos.host.agent` onu başlatırsa çıkar; başlatamazsa kalır (DeckHost
  hiç kaybolmaz, yalnızca o oturum korumasızdır). `launchctl` sabit argümanlarla, kabuksuz
  çalışır (K3). Anahtar kapatılınca agent kopyası önce Launch Services ile yeni bir düz kopya açar,
  sonra kaydı siler. Sistem Ayarları'ndan sonradan onaylanan agent, düz kopya çalışırken açılırsa
  çıkar; koruma bir sonraki açılışta başlar. Xcode'dan çalışan kopya bu kurallara girmez.
- `DECKOS_LAUNCH_AGENT` ortam değişkeni yalnızca hangi kopyanın kalacağını seçer; yetki vermez.
- Donma (ana kuyruk takılır ama süreç yaşar) yeniden başlatılmaz; bunun için ayrı bir izleyici
  gerekir. Bilinen donma kaynağı pencere taşıma bölüm 5.1'de sınırlandı.
