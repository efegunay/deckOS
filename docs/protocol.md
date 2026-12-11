# deckOS protokolü (v1 taslağı)

Durum: Aşama 0 tasarım belgesi. Kod henüz yok; Aşama 1'de DeckCore bu belgeye göre yazılır.
Güvenlik kuralları ve gerekçeleri [security.md](security.md) içindedir; bu belge mesajların
biçimini ve akışını tanımlar. İkisi çelişirse security.md kazanır ve bu belge düzeltilir.

## 1. Kapsam ve roller

| Rol | Uygulama | Görev |
|---|---|---|
| Host | DeckHost (macOS 14.2+, menü çubuğu) | Yapılandırmanın, sayfaların, eylemlerin ve durumun tek sahibi. Eylemleri çalıştırır. |
| Remote | DeckRemote (iPadOS 17+) | "Aptal ekran": host'tan gelen ızgarayı çizer, dokunuşları girdi olayı olarak gönderir. |
| Mixr | Mixr (ayrı repo, efegunay/mixr) | Sesin tek sahibi. DeckHost ona yerel API ile komut gönderir (bölüm 9). |

Temel kurallar:

- Remote hiçbir zaman komut, betik, dosya yolu, URL ya da eylem tanımı göndermez. Yalnızca
  "şu kontrol şu girdiyi aldı" der. Tek istisna, host'un açtığı bir Claude Code izin sorusuna
  evet/hayır cevabıdır (`prompt.answer`, bölüm 7.7). Eylemin ne olduğu yalnızca host'taki yapılandırmada yaşar
  ([security.md, K1](security.md#k1-remote-yalnızca-girdi-gönderir)).
- Durumun doğrusu host'tadır. Remote her bağlantıda tam anlık görüntü alır, sonra yalnızca
  değişiklikler gelir.
- v1 yalnızca iPad'i hedefler; protokol birden çok remote'un aynı anda bağlanmasına engel olmaz
  (bölüm 8).

## 2. Taşıma

- Keşif: Bonjour, servis tipi `_deckos._tcp`. TXT kayıtları: `hid` (host kimliği, bölüm 4),
  `pv` (desteklenen protokol ana sürümleri, ör. `1`). Kullanıcı adı ya da başka kişisel veri
  TXT'ye konmaz.
- Bağlantı: TCP üzerinde TLS 1.3, onun üzerinde WebSocket (`wss`, yol `/v1`). İki taraf da
  Apple Network.framework kullanır (`NWProtocolTLS` + `NWProtocolWebSocket`).
- Sunucu kimliği: host'un kendinden imzalı sertifikası; doğrulama zincir ya da ana bilgisayar
  adıyla değil, eşleştirmede alınan SPKI parmak iziyle yapılır (sertifika sabitleme).
  Ayrıntı: [security.md, bölüm 4](security.md#4-eşleştirme-ve-kimlik-doğrulama).
- Adres: yerel ağda Bonjour ile çözülür. Bonjour'un çalışmadığı yollar (VPN) için remote,
  eşleştirmede öğrendiği ya da kullanıcının girdiği adresi saklar (bölüm 10).
- Port: host sabit TCP 48590'da dinler (Bonjour da bu portu ilan eder), böylece VPN üzerinden
  bilinen bir porta bağlanılır. Port doluysa host rastgele bir portta dinler; o zaman yalnızca
  Bonjour (yerel ağ) çalışır ve Mac menüsü bunu söyler; host sabit portu 60 s'de bir yeniden
  dener.
- Çerçeveler: WebSocket metin çerçevesi, UTF-8 JSON, çerçeve başına tek mesaj.

### Boyut ve hız sınırları

| Sınır | Değer | Aşılırsa |
|---|---|---|
| Kimlik doğrulamadan önce çerçeve boyutu | 8 KiB | bağlantı kapanır |
| Kimlik doğrulamadan sonra çerçeve boyutu | 1 MiB | bağlantı kapanır |
| `input` mesajı boyutu | 4 KiB | mesaj atılır, `error` döner |
| `key` `down` hızı (bağlantı başına) | 60/s | fazla `down` atılır, `rate_limited`; host, `down`'u atılmış bir tuşun `up`/`cancel`'ını yok sayar |
| fader `begin`/`change` ve döner `delta` hızı (kontrol başına) | 30/s | fazlası atılır |
| `up`, `cancel`, fader `end` | sınırsız | hız sınırıyla atılmaz (takılı tuş ve kayıp son değer olmasın); `layoutRevision` kontrolü için bölüm 6 |
| `resync` | bağlantı başına 1/s | fazlası yok sayılır |
| `prompt.answer` | 4 KiB, bağlantı başına 10/s | fazlası atılır (7.7) |
| `page.request` | 4 KiB, bağlantı başına 10/s | fazlası atılır (7.3) |
| Kimlik doğrulama süresi | bağlantıdan sonra 10 s | bağlantı kapanır |
| Eşleştirme bağlantısının süresi | `pair.request` geldikten sonra en fazla 90 s (Mac'te onay dahil) | bağlantı kapanır |
| `icon.request` | mesaj başına 16 hash, aynı anda tek açık istek, bağlantı başına 32 MiB/dk | fazlası `rate_limited` |
| Aynı anda kimliği doğrulanmış bağlantı | 4 | yenisi `busy` ile reddedilir |

Performans hedefi (yerel ağ): tuşa basma ile eylemin başlaması arasında 100 ms'nin altı.
Fader sürüklenirken remote saniyede en fazla 30 `input` gönderir (bölüm 6.2).

## 3. Mesaj zarfı

Her mesaj tek bir JSON nesnesidir:

```json
{ "type": "input", "id": 42, "body": { } }
```

| Alan | Zorunlu | Anlam |
|---|---|---|
| `type` | evet | Mesaj tipi, `alan.eylem` biçiminde (ör. `state.patch`). |
| `id` | hayır | Gönderenin bağlantı içinde artan tamsayısı. Yanıt bekleyen mesajlarda zorunlu. |
| `re` | hayır | Yanıtlanan mesajın `id`'si. |
| `body` | evet | Tipe özgü içerik; boş olabilir (`{}`). |

Kurallar:

- Bilinmeyen alanlar yok sayılır (ileri uyumluluk).
- Kimlik doğrulamadan sonra bilinmeyen bir `type` gelirse alıcı `error` (`unknown_type`) döner
  ve bağlantıyı sürdürür. Kimlik doğrulamadan önce gelirse bağlantıyı kapatır.
- Sayılar JSON sayısıdır; `NaN`/sonsuz gönderilemez. Alıcı aralık dışı değerleri reddeder
  (bölüm 6).

### Hata mesajı

```json
{ "type": "error", "re": 42, "body": { "code": "unknown_control", "message": "..." } }
```

`message` yalnızca hata ayıklama içindir; kullanıcıya gösterilecek metin remote'ta `code`'dan
üretilir. Kodlar: `version_unsupported`, `auth_failed`, `pairing_closed`, `pairing_rejected`,
`busy`, `unknown_type`, `bad_message`, `unknown_control`, `unknown_icon`, `stale_layout`, `rate_limited`,
`action_failed`, `internal`.

## 4. Kimlikler

| Ad | Biçim | Nereden |
|---|---|---|
| `hostID` | 128 bit rastgele, base32 küçük harf | Host ilk açılışta üretir, kimlik sıfırlanana kadar sabit. |
| `fingerprint` | Host sertifikasının SPKI'sinin SHA-256'sı, base64url | Host sertifikası. |
| `deviceID` | Remote cihaz açık anahtarının SHA-256'sı, base64url | Eşleştirmede host hesaplar. |
| `controlID` | UUID metni | Host yapılandırmasında her kontrol için. |
| `pageID` | UUID metni | Host yapılandırmasında her sayfa için. |
| `iconHash` | İkon baytlarının SHA-256'sı, hex | Host ikon üretince. |

## 5. Bağlantı akışı ve sürümleme

```
remote                                     host
  | --- TLS (sabitlenmiş parmak izi) -------> |
  | --- hello ------------------------------> |
  | <-- hello ------------------------------- |   ortak ana sürüm seçildi
  | <-- auth.challenge ---------------------- |   (eşleşmemiş cihaz: pair.* akışı, security.md)
  | --- auth.response ----------------------> |
  | <-- auth.ok ----------------------------- |
  | <-- snapshot ---------------------------- |
  | --- input / icon.request / resync ------> |
  | <-- state.patch / page.show / icon.data - |
  | <-- prompt.show / prompt.clear ---------- |   yalnızca claudePrompt.v1 (7.7)
  | --- prompt.answer ----------------------> |
  | --- page.request -----------------------> |   yalnızca pageRequest.v1 (7.3)
  | <-> ping / pong                           |
```

### 5.1 `hello`

Remote önce gönderir, host yanıtlar.

```json
{ "type": "hello", "id": 1, "body": {
  "protocol": { "min": 1, "max": 1 },
  "app": { "name": "DeckRemote", "version": "0.1.0", "build": "12" },
  "role": "remote",
  "device": { "kind": "ipad", "name": "Efe'nin iPad'i",
              "screen": { "width": 1180, "height": 820, "scale": 2 } },
  "capabilities": ["fader", "rotary", "icons.v1"]
} }
```

Host yanıtı aynı biçimdedir ve `body.selected` alanında seçilen ana sürümü verir:

```json
{ "type": "hello", "re": 1, "body": { "selected": 1, "hostID": "…", "app": { … },
  "role": "host", "capabilities": ["icons.v1", "claudePrompt.v1", "pageRequest.v1", "pagePin.v1"] } }
```

Sürüm kuralları:

- Protokol sürümü tek tamsayıdır (ana sürüm). Host iki aralığın kesişimindeki en büyük değeri
  seçer. Kesişim yoksa `error` (`version_unsupported`, `body.host: {min,max}`) gönderip
  kapatır; remote "Mac uygulamasını / iPad uygulamasını güncelle" mesajını hangisinin eski
  olduğuna göre gösterir.
- Aynı ana sürüm içinde yalnızca ekleme yapılır: yeni isteğe bağlı alan, yeni isteğe bağlı
  mesaj tipi. Yeni mesaj tipi ancak karşı taraf ilgili yeteneği (`capabilities`) bildirmişse
  gönderilir.
- Alan silmek, anlamını değiştirmek ya da zorunlu yeni alan eklemek ana sürümü artırır. Host en
  az bir önceki ana sürümü bir yayın döngüsü boyunca desteklemeye devam eder.
- Her sürüm değişikliği bu belgede bir "Değişiklik kaydı" satırı alır (bölüm 13).

### 5.2 Kimlik doğrulama

`auth.challenge`, `auth.response`, `auth.ok` ile eşleştirme mesajlarının (`pair.*`) alanları ve
imza kuralları [security.md, bölüm 4](security.md#4-eşleştirme-ve-kimlik-doğrulama) içinde
tanımlıdır. `auth.ok` gelmeden önce host yalnızca `hello`, `pair.request`, `auth.response`, `ping` ve
`pong` mesajlarını kabul eder. Remote'un kimlik doğrulamadan sonra gönderebileceği mesajların
tam listesi [security.md, K1](security.md#k1-remote-yalnızca-girdi-gönderir) içindedir.

### 5.3 Canlılık

Host 15 s sessizlikten sonra `ping` gönderir; 45 s içinde hiçbir çerçeve gelmezse bağlantıyı ölü
sayar ve kapatır. Karşı taraf `ping`'e `pong` (`re` ile) döner.

Remote daha sık bakar, çünkü kopmayı kullanıcı onun ekranında görür: 3 s sessizlikten sonra
`ping` gönderir, 10 s içinde hiçbir çerçeve gelmezse bağlantıyı ölü sayar, kapatır ve yeniden
bağlanır (8). `ping`/`pong` kimlik doğrulamadan önce de izinlidir (5.2), bu yüzden Mac'te
eşleştirme onayı beklenirken bağlantı açık kalır. Eski host'lar da `ping`'e `pong` döndüğü için
yeni mesaj ya da yetenek gerekmez. `ping`/`pong` girdi sayılmaz (7.3).

**Basışta yoklama.** Remote'ta bir tuş inince ve son çerçeve 1 s'den eskiyse remote hemen `ping`
gönderir; 4 s içinde hiçbir çerçeve gelmezse bağlantı ölü sayılır. Basma yine bir kez gönderilir,
kuyruğa alınmaz ve yeniden bağlanınca tekrarlanmaz (security.md K7); yoklama yalnızca kopmanın
kullanıcı beklerken görünmesini sağlar.

## 6. Girdi (remote → host)

Tek mesaj tipi: `input`. Remote kontrolün ne yaptığını bilmez; yalnızca ham girdiyi bildirir.

```json
{ "type": "input", "id": 57, "body": {
  "layoutRevision": 7, "controlID": "6F1C…", "kind": "key", "event": "down", "t": 12345.678
} }
```

| Alan | Anlam |
|---|---|
| `layoutRevision` | Remote'un çizdiği yerleşimin revizyonu (bölüm 7.1). Host'un güncel `layoutRevision`'ından farklıysa `down`, `begin`, `change` ve `delta` çalıştırılmaz, `error` (`stale_layout`) döner ve host yeni `snapshot` gönderir. Durum değişiklikleri (`state.patch`) ve sayfa geçişi bu değeri değiştirmez, yani fader sürüklerken gelen durum güncellemeleri girdiyi bayatlatmaz. Bitiren olaylar (`up`, `cancel`, `end`) bu kontrole tabi değildir: host onları kendi "basılı / sürükleniyor" kaydına göre işler (bölüm 6.4). |
| `controlID` | Host'un verdiği kontrol kimliği. Bilinmiyorsa `unknown_control`. |
| `kind` | `key`, `fader`, `rotary`. Kontrolün yerleşimdeki tipiyle aynı olmalıdır, değilse `bad_message`. |
| `t` | Remote'un monoton saatinden saniye (yalnızca uzun basma ve sıralama için; host kendi saatine güvenir, bu değeri yalnızca aynı kontrolün olayları arasındaki farkı ölçmek için kullanır). |

### 6.1 Tuş (`key`)

- `event`: `down` | `up` | `cancel`.
- Kısa basma, uzun basma, basılı tutma gibi anlamları host `down`/`up` arasından çıkarır.
- Bağlantı bir tuş basılıyken koparsa host o tuş için `cancel` varsayar (basılı tutmalı eylemler,
  ör. bas-konuş, takılı kalmaz).
- İsteğe bağlı `part`: yalnızca `media` taşıyan bir kutucuğun (7.6) içindeki düğme için,
  `previous` | `playPause` | `next`. Başka değer ya da `key` dışı bir girdide `part` `bad_message`
  olur. Yalnızca `down` bir şey çalıştırır; `part`'lı `up`/`cancel` yok sayılır (düğme basılı
  kontroller kaydına girmez, bölüm 6.4). `media` kutucuğu olmayan bir kontrolde `part`'lı `down`
  `action_failed` alır. Remote yine yalnızca kontrol kimliği ve bu sabit adı gönderir; hangi
  uygulamaya gideceğini host seçer (K1). Eski host alanı yok sayar ve normal tuş basışı sayar.
- **Dokunuş** (`ControlLayout.tap`, 7.1): host eylemi tek seferlik olan tuşa (eylem `down`'da bir
  kez çalışır, `up`'ta bir şey olmaz; ör. uygulama aç, kısayol, sayfa, dinamik sayfa tuşları)
  yerleşimde `"tap": true` koyar. Remote böyle bir tuşta `down`'u dokunuş anlaşılana kadar bekletir:
  parmak 0,3 sn içinde kımıldamadan kalkarsa `down` ve hemen ardından `up`, 0,3 sn kımıldamadan
  durursa o anda `down` (kalkınca `up`), daha önce 10 pt'den fazla kayarsa hiçbir şey göndermez; bu
  kaydırma sayfa kaydırması (7.3) olabilir. Geç giden `down`'un `t`'si dokunuşun başladığı andır.
  Yarıda kalan basış Mac'e hiç gitmez, bu yüzden `cancel` gerekmez; `down`'u gitmiş tuş ekrandan
  kalkarsa yine `cancel` gider (6.4, K7). Mesajlar ve host'un kuralları değişmez (K1): bu yalnızca
  remote'un ne zaman gönderdiğidir. Basılı tutmalı eylemlerde (bırakınca duran) alan olmaz, remote
  `down`'u hemen gönderir; alanı bilmeyen eski remote da öyle yapar. Akıllı yığındaki kutucuklar
  zaten böyle çalışır (7.6 "Yığın").

### 6.2 Fader

- `value`: 0.0 ile 1.0 arası mutlak değer. Aralık dışı ya da sayı değilse `bad_message`.
- `phase`: `begin` | `change` | `end`. Remote `change` mesajlarını en fazla 30/s gönderir ve
  aradakileri birleştirir; parmak kalkınca son değeri `end` ile her zaman gönderir. Host,
  `begin`'i kaydedilmemiş (ör. hız sınırıyla atılmış) bir fader'ın `change` ve `end`
  mesajlarını yok sayar.
- Host sayı olmayan değeri `bad_message` ile reddeder, geçerli değeri eyleme uygulamadan önce
  0...1'e kırpar. Mixr de kendi tarafında `AppVolume.clampedVolume` ile yeniden kırpar (Mixr
  sonsuz/NaN değeri 1'e çevirir; host böyle bir değeri Mixr'a hiç göndermez).

### 6.3 Döner (`rotary`)

- `delta`: işaretli tamsayı adım, mesaj başına -100...100. Remote 30/s'ye kadar birleştirir.
- Döner kontrolün basılması ayrı bir `key` kontrolü olarak yerleşimde tanımlanır.

### 6.4 Basılı kontroller ve yerleşim değişikliği

Host her bağlantı için basılı tuşların ve sürüklenen fader'ların kaydını tutar. Bitiren olay
(`up`, `cancel`, `end`) bu kayıtta olan bir kontrole aitse `layoutRevision`'dan bağımsız işlenir.
Yerleşim değişikliği bir kontrolü siler ya da eylemini değiştirirse host, o kontrol için kayıtta
bekleyen basmaya `cancel`, sürüklemeye son bilinen değerle `end` uygular ve kaydı temizler;
sonra gelen bitiren olay yok sayılır.

### 6.5 Teslim kuralı

Remote bağlantı yokken girdileri kuyruğa almaz. Yeniden bağlanınca eski basmalar asla tekrar
gönderilmez (geç çalışan bir "kilitle" ya da "betik çalıştır" tehlikelidir). Bağlantı yoksa
kontroller devre dışı görünür.

## 7. Durum ve yerleşim (host → remote)

### 7.1 `snapshot`

Her `auth.ok`'tan hemen sonra ve gerektiğinde (`stale_layout`, `resync`, yapılandırma
değişikliği) gönderilir. Remote'un bütün görünümünü yerine koyar.

```json
{ "type": "snapshot", "body": {
  "epoch": "k3j9…",
  "revision": 1,
  "layoutRevision": 7,
  "layout": {
    "grid": { "columns": 5, "rows": 3 },
    "pages": [ { "pageID": "…", "title": "Ana",
      "controls": [ { "controlID": "…", "kind": "key", "col": 0, "row": 0,
                      "colSpan": 1, "rowSpan": 1 } ] } ],
    "currentPageID": "…"
  },
  "states": { "6F1C…": { "title": "Spotify", "iconHash": "ab12…", "value": 0.4,
                          "badge": null, "enabled": true } }
} }
```

- `epoch`: host her açılışta yeni rastgele değer üretir.
- `layoutRevision`: host genelinde tek sayaçtır; yalnızca yerleşim değişince (yapılandırma
  düzenlendi, kontrol eklendi ya da silindi) artar. Girdiler bu değeri taşır (bölüm 6).
- `revision`: bağlantı başına mesaj akışı sayacıdır. Her `snapshot` onu 1'e sıfırlar, aynı
  bağlantıdaki her `state.patch` ve `page.show` 1 artırır. Bir iPad'deki sayfa geçişi diğer
  bağlantıların sayaçlarını etkilemez.
- `grid`: host, `hello`'daki ekran boyutuna göre seçer. Remote kendi yerleşim hesabı yapmaz,
  yalnızca verilen ızgarayı ekrana sığdırır.
- `states`: kontrolün görünen durumu (başlık, ikon, değer, rozet, etkin mi). Eylem tanımı,
  komut, betik ya da yol asla bu mesajlarda bulunmaz.
- `controls[].tap`: isteğe bağlı; `true` ise tuşun eylemi tek seferliktir ve remote dokunuşu
  sınıflayıp gönderebilir (6.1 "Dokunuş"). Eylemin ne olduğunu söylemez.

### 7.2 `state.patch`

```json
{ "type": "state.patch", "body": { "epoch": "k3j9…", "revision": 2,
  "changes": { "6F1C…": { "value": 0.55 } } } }
```

- `changes` içindeki her kontrolün durumu alan alan birleştirilir; `null` alanı siler.
- Remote `epoch` farklıysa ya da `revision` bir öncekinin tam bir fazlası değilse patch'i
  uygulamaz ve `resync { "lastRevision": n }` gönderir (`n` = son uyguladığı revizyon); host
  o bağlantıya yeni `snapshot` ile yanıtlar.
- Host aynı kontrol için değişiklikleri 30/s'ye kadar birleştirir.

### 7.3 Sayfa değiştirme

Klasör ve sayfa geçişi host'taki eylemlerdir: remote bir tuş girdisi gönderir, host
`page.show { "pageID": "…", "revision": n }` ile yanıtlar. `page.show` yalnızca o bağlantının
`revision` sayacını artırır; `layoutRevision` değişmez.

- Sayfa bağlantı başınadır (bölüm 8). Host her bağlantı için gösterilen sayfayı ve en fazla 32
  sayfalık geçmişi tutar. Hedefler: belirli sayfa (`pageID`), `back` (geçmişteki son sayfa; geçmiş
  boşsa ilk sayfa), `next`/`previous` (yapılandırmadaki sıra, uçlarda sarar). Gösterilen sayfaya
  gitmek hiçbir şey göndermez.
- Sayfa tuşu Mac'te eylem çalıştırmaz ve basılı kontroller kaydına (6.4) girmez: tuş sayfasıyla
  ekrandan kalkar, `up`'ı gelmeyebilir.
- `snapshot` bağlantının güncel sayfasını `currentPageID` olarak taşır. Yapılandırma
  değişikliğinde sayfa korunur; sayfa silindiyse ilk sayfaya dönülür.
- Remote sayfa değişince ekrandan kalkan basılı tuş için `cancel`, sürüklenen fader için son
  değerle `end` gönderir (K7).
- **Kaydırma ve sayfa noktaları** (`pageRequest.v1`): host bu yeteneği `hello`'da ilan ederse
  remote sayfa değiştirmeyi isteyebilir:
  `page.request { "direction": "next" | "previous" }` (yatay kaydırma) ya da
  `page.request { "pageID": "…" }` (sayfa noktasına dokunma). Gövdede ikisinden tam biri olur,
  değilse `bad_message`. Bu bir istektir, eylem değildir: Mac'te hiçbir şey çalışmaz, karar
  host'undur ve sonuç yine `page.show`'dur. Host yalnızca gizli olmayan sayfalara götürür
  (`PageLayout.hidden`; menülere kaydırılamaz), `next`/`previous` uçlarda sarmaz, menü
  sayfasındayken ya da bağlantıda basılı tuş veya sürüklenen fader varken isteği yok sayar.
  Bilinmeyen ya da gizli `pageID` ve uçta kaydırma sessizce yok sayılır (yerleşim az önce
  değişmiş olabilir). İstek otomatik sayfa için dokunuş sayılır. Yetenek ilan etmeyen host'a
  remote bu mesajı göndermez; eski host `unknown_type` döner. Remote bağlantı yokken isteği
  kuyruğa almaz (6.5).
- **Sabitleme** (`pagePin.v1`, "Bu sayfada kal"): host bu yeteneği de ilan ederse remote
  `page.request { "pin": true }` ya da `{ "pin": false }` gönderebilir; gövdede `direction`,
  `pageID` ve `pin`'den tam biri olur. `true` olunca host o bağlantıyı kendiliğinden taşımaz:
  otomatik sayfa kuralları ve `idleHomeMinutes` dönüşü o bağlantı için durur. Sayfa tuşları,
  kaydırma ve sayfa noktaları çalışmaya devam eder. `false` ile ya da bağlantı bitince sabitleme
  kalkar; o an geçerli bir kural varsa bağlantı sessizleşince (15 sn) kuralın sayfasına gider.
  Sabitleme açılıp kapanınca host kuraldan önceki sayfayı unutur: kural bitince geri dönülmez.
  Sabitleme sayfa değiştirmez, `page.show` göndermez, dokunuş sayılır ve Mac'te hiçbir şey
  çalıştırmaz. Remote seçimi kendinde saklar ve her bağlantıdan sonra yeniden gönderir. Yalnızca
  `pageRequest.v1` ilan eden host `pagePin.v1` ilan edebilir; ilan etmeyen eski host'a `pin`
  gönderilmez (gövdesi ona `bad_message` olurdu).
- **Otomatik sayfa** (config.md `autoPages`, `settings.idleHomeMinutes`): host bir bağlantıyı
  kendisi de taşıyabilir; mesaj aynı `page.show`'dur. Bir kural geçerli olunca host bağlantıyı
  kuralın sayfasına götürür; kural bitince bağlantı hâlâ o sayfadaysa önceki sayfasına döner.
  Son 15 sn'de `input`, `page.request` ya da `prompt.answer` gönderen bağlantı taşınmaz, sessizleşince taşınır.
  Hiçbir kural geçerli değilken `idleHomeMinutes` boyunca girdi gelmeyen bağlantı ilk sayfaya
  döner. Ping/pong girdi sayılmaz; basılı tuş ya da tutulan fader varken de taşınmaz. Kural
  bittiğinde boşta kalma süresi zaten dolmuşsa doğrudan ilk sayfaya gidilir. Otomatik geçişler de
  sayfa geçmişine eklenir (`back` onları da geri alır).

### 7.4 İkonlar

- Yerleşim ve durumlar ikonu yalnızca `iconHash` ile anar.
- Remote ikonları hash ile diskte önbelleğe alır (LRU, en fazla 50 MB). Önbellekte olmayanları
  toplu ister: `icon.request { "hashes": ["…"] }` (mesaj başına en fazla 16, aynı anda tek açık
  istek; sınırlar bölüm 2).
- Host her biri için `icon.data { "hash": "…", "mime": "image/png", "data": "<base64>" }`
  gönderir. İkon başına en fazla 256 KiB. Remote gelen baytların SHA-256'sını `hash` ile
  karşılaştırır, uymuyorsa atar. `icon.data` ve `unknown_icon` hataları `re` alanında
  `icon.request`'in `id`'sini taşır; istenen her hash için ikisinden biri geldiğinde istek
  kapanmış sayılır ve remote yenisini gönderebilir.
- Bilinmeyen hash için host `error` (`unknown_icon`) döner. Bağlantının son 1 dakikadaki ikon
  baytları 32 MiB'ı geçecekse o hash için `error` (`rate_limited`, `re` ile) döner; bu da o hash'in
  cevabı sayılır. Remote cevabı `icon.data` olmayan hash'leri o bağlantıda yeniden istemez.
- Hangi kontroller ikon taşır (Aşama 7): `app.open` tuşları, Uygulamalar sayfasındaki uygulama
  tuşları ve uygulama menüsü başlığı, Ses sayfasındaki uygulama fader'ları ve ses menüsü başlığı.
  İkon, uygulamanın Mac'teki ikonudur (en fazla 256×256 PNG); host uygulamanın yolunu ya da
  bundle ID'sini ikon için göndermez, yalnızca baytlarını.
- Uygulama açmayan tuşlar (config tuşları, dinamik sayfaların Geri/Daha/Öne getir/Çık/ekran/ses
  tuşları, Mixr fader'ları) eylem türüne göre sabit bir tablodan (`KeySymbols`) seçilen bir SF
  Symbol ikonu taşır: tablodaki renkle dolu yuvarlak (Denetim Merkezi düğmesi; medya pembe,
  sistem gri, sayfa mavi) içinde beyaz sembol, 128×128 PNG. Renk aynı sabit tablodan gelir ve
  yalnızca eylemin türünü (medya, sistem, sayfa) gösterir; config onu değiştiremez. Config'te ikon alanı yoktur (karar 2026-12-10). Remote yalnızca görüntüyü görür; sembol adı ya da eylem gitmez. Görüntü,
  başlığın zaten söylediğinden fazlasını söylemez (ör. kilit tuşunda kilit simgesi; K1).

### 7.5 Dinamik sayfalar (Aşama 6)

Yapılandırmada `"dynamic": "apps"` ya da `"dynamic": "audio"` olan bir sayfanın kontrollerini
host üretir (config.md). Liste her zaman Mac'tedir; remote yine yalnızca `input` gönderir (K1).

- Yerleşim sabittir: her dinamik sayfa ızgarada sabit "yuvalar" taşır (5 × 3 için aşağıdaki
  tablo). Açık uygulamalar ya da ses çalan uygulamalar değişince yerleşim değişmez,
  `layoutRevision` artmaz; yuvaların başlığı, değeri ve görünürlüğü `state.patch` ile gelir.
- Kontrol kimlikleri yuva numarasıdır (`deckos.apps.3`); süreç numarası (pid), bundle ID ya da
  cihaz UID'si kimlikte yoktur. `deckos.` öneki host'a ayrılmıştır, yapılandırmadaki kimlikler
  onu kullanamaz.
- Yuvalar yapışkandır: bir uygulama listede kaldıkça yuvasını korur; yeni gelen ilk boş yuvaya
  yerleşir. Yuvadan fazla öğe varsa "Daha ›" tuşu o bağlantıda sonraki yuva grubunu gösterir
  (bağlantı başına, sayfa gibi).
- Menüler gizli sayfalardır (`deckos.appMenu`, `deckos.audioMenu`; `PageLayout.hidden: true`).
  Bir uygulama yuvasına basmak, o bağlantı için menünün hedefini o an yuvada olan uygulamaya
  bağlar ve menüyü `page.show` ile açar. Menüdeki eylemler bu hedefe uygulanır; yuvalar sonra
  değişse de hedef değişmez. Hedef kapanırsa menü tuşları devre dışı kalır. Eylemden sonra menü
  açık kalır (Öne getir, ekrana taşı, oynat/duraklat, sessiz, çıkış seçimi), kullanıcı başka bir
  eylem seçebilir ya da "‹ Geri" ile döner. Yalnızca "Kapat"tan sonra host dinamik sayfaya geri
  döner (`page.show`), çünkü hedef artık yoktur.
- Fader sürüklemesi `begin` anında yuvadaki uygulamaya bağlanır; yuva sürükleme sırasında başka
  bir uygulamaya geçerse sonraki `change`/`end` yok sayılır (6.4).

Yeni isteğe bağlı alanlar (eski remote yok sayar, ana sürüm değişmez):

| Alan | Anlam |
|---|---|
| `ControlState.hidden` | `true`: yuva boş; remote kontrolü çizmez ve basılamaz. Host gizli kontrolü `enabled: false` da gönderir. |
| `PageLayout.hidden` | `true`: menü sayfası; sayfa göstergesinde nokta almaz, `next`/`previous` ile gelinmez. |

5 × 3 ızgarada yuvalar:

| Sayfa | Hücreler |
|---|---|
| Uygulamalar (`apps`) | 0-12: açık uygulamalar (`deckos.apps.<n>`), 13: "Daha ›", 14: "‹ Geri" |
| Uygulama menüsü | satır 0: uygulama adı, "Öne getir", "Kapat" (sütun 4); satır 1: ekranlar (`→ LG …`, bağlı olmayan gizli); satır 2 sütun 4: "‹ Geri" |
| Ses (`audio`) | sütun 0-3 her biri bir uygulama: fader (satır 0), sessiz (1), çıkış menüsü (2); sütun 4: sistem çıkışı fader'ı, "Daha ›", "‹ Geri" |
| Ses menüsü | satır 0: uygulama adı, "Oynat/Duraklat" (yalnızca destekleyen uygulamalar), sessiz; satır 1-2: "Sistem çıkışı" ve çıkış cihazları, "‹ Geri" |

Hücre numarası `satır × sütun sayısı + sütun`'dur. Ses sayfasının listesi Mixr'ın `apps.list`'idir
(bölüm 9); duran bir uygulama, Mac'te açık kaldıkça "Çalmıyor" olarak yuvasında kalır. Oynat/duraklat
destekleyen uygulamalar (Müzik, Spotify) açıkken çalmasa da listededir.

### 7.6 Pano kutucukları

Yapılandırmada `"show": "<kaynak>"` taşıyan bir `key` bir pano kutucuğudur (config.md). Durumunu
host Mac'te okuduğu veriden doldurur; remote yine yalnızca gösterir ve tuş girdisi gönderir (K1).
Yerleşim normal sayfalardaki gibidir (`colSpan` ile 2 hücre genişlikte olabilir), veri
`state.patch` ile gelir.

- Yeni isteğe bağlı alan `ControlState.subtitle`: en fazla 2 satır kısa metin (`\n` ile). Remote,
  `subtitle` taşıyan bir `key`'i kutucuk olarak çizer: başlık, ilk satır büyük, ikinci satır
  küçük, `value` (0-1) gösterge (çubuk ya da halka). Eski remote alanı yok sayar ve normal tuş çizer.
- Yeni isteğe bağlı alan `ControlState.series`: en fazla 60 sayı, her biri 0-1, eskiden yeniye.
  Remote onu göstergenin yerine küçük bir çizgi grafik olarak çizer.
- Yeni isteğe bağlı alan `ControlState.mark` (0-1): göstergenin üstünde bir çentik. Limit
  kutucuklarında pencerenin geçen payıdır (tempo). `value > mark` ise kullanım tempodan öndedir,
  remote göstergeyi kırmızı çizer.
- Yeni isteğe bağlı alan `ControlState.note`: göstergenin altında tek kısa satır (ör. tempo
  tahmini). `value > mark` ise kırmızı, değilse ikincil renkte çizilir.
- Eylemi olmayan kutucuk yalnızca gösterir: `enabled: false`'tur, ama remote onu soluk çizmez.
  Eylemi olan kutucuk normal tuş gibi çalışır.
- Yeni isteğe bağlı alan `ControlState.rows`: en fazla 6 satırlık kısa liste, her satır
  `{label, status, detail?}`. `status` `running`, `waiting` ya da `idle`; remote bilinmeyen değeri
  `idle` gibi çizer, `waiting` kırmızıdır. Remote sığdığı kadar satır çizer.
- Yeni isteğe bağlı alan `ControlState.media` (yalnızca `media.nowPlaying`): Apple Music kilit
  ekranı kartı gibi çizilir. Alanlar: `title` (zorunlu), `artist`, `album` (her biri en fazla 80
  karakter), `duration` ve `position` (saniye), `positionAt` (`position`'ın okunduğu an, Mac saatine göre Unix
  saniyesi),
  `playing` (bool), `artworkHash` (kapak, 7.4 ikon akışıyla), `appIconHash` (Müzik ya da Spotify
  ikonu), `controls` (bool; `false` ise düğmeler soluk). Remote, `playing` iken konumu kendi
  saatiyle `positionAt`'tan itibaren ilerletir (iki saat de ağ saatine bağlıdır; iPad saati gerideyse
  konum geri gitmez) ve `duration`'da durdurur. Host konumu
  yalnızca parça ya da çalma durumu değişince veya gerçek konum tahminden 2 sn'den fazla saptığında
  yeniden gönderir. Düğmeler `input`'a `part` ekler (6.1). Eski remote alanı yok sayar ve
  `subtitle`'ı (`Şarkı\nSanatçı`) normal kutucuk olarak çizer; `value` ilerlemedir.
- Yeni isteğe bağlı alan `ControlState.weather` (yalnızca `weather`): iPadOS Hava durumu widget'ı
  gibi çizilir. Alanlar: `city`, `temperature`, `high`, `low` (tam sayı °C), `condition` (kısa
  Türkçe metin), `symbol`, `hours` (en fazla 6: `{label, symbol, temperature}`, ilki `Şimdi`),
  `days` (en fazla 7: `{label, symbol, low, high}`, ilki `Bugün`). `symbol` sabit bir tablodan
  (`WeatherSymbol`) SF Symbol adıdır; remote tabloda olmayan değeri `cloud.fill` olarak çizer
  (adı olduğu gibi kullanmaz). Kutucuğun eylemi yoktur. Eski remote `subtitle`'ı çizer.
- Yeni isteğe bağlı alan `ControlState.tint`: `series` grafiğinin (Aşama C'den sonra `series` yoksa göstergenin) rengi, `green`, `blue`, `orange`,
  `pink` ya da `purple`; yoksa ya da bilinmiyorsa turuncu.
- Yeni isteğe bağlı alan `ControlState.calendar` (yalnızca `calendar.next`): iPadOS Takvim widget'ı
  gibi çizilir. Alanlar: `weekday` (`PERŞEMBE`), `day` (ayın günü), `items` (en fazla 3:
  `{title, day, time, tint}`, `day` `Bugün`/`Yarın`/kısa gün, `time` `09:30 – 10:00` ya da `Tüm gün`),
  `countdown` (ilk etkinlik için `25 dk sonra` ya da `Şimdi`). VPN bağlantısında `title` her zaman
  `Etkinlik`'tir (security.md 5.9). Host bu kutucuğu dakikada bir yeniler.
- Yeni isteğe bağlı alan `ControlState.clock` (yalnızca `clock`): kilit ekranı saati gibi çizilir.
  Saati ve tarihi iPad kendi saatinden ve saat diliminden yazar (Mac saati gönderilmez). Tek alan
  `summary`: tarihin yanında en fazla 3 kısa öğe, her biri `{symbol, text, tone}`. `symbol` sabit
  bir tablodan (`SummarySymbol`: `sparkle`, `exclamationmark.triangle.fill`, `music.note`) SF
  Symbol adıdır, remote tabloda olmayanı çizmez; `text` en fazla 24 karakter; `tone` `normal`,
  `warning` (turuncu) ya da `critical` (kırmızı), bilinmeyen `normal`. Host öğeleri sabit bir
  sırayla kendisi seçer (config bunu değiştiremez): Claude 5 saatlik kullanım (`%34`, tempodan
  öndeyse `warning`), bekleyen izin sorusu (yalnızca soruları alan cihaza, 7.7) ya da bekleyen
  oturum (`1 izin bekliyor`, `critical`; ikisi birden varsa izin sorusu), çalan şarkı varsa adı (`music.note`, 24 karaktere kısaltılır;
  yalnızca yapılandırmada bir `media.nowPlaying` kutucuğu da varsa, yani Mac zaten okuyorsa:
  saat kutucuğu tek başına Müzik/Spotify okumayı başlatmaz, security.md 5.6).
  Veri yoksa öğe gönderilmez; `summary: []` yalnızca saat ve tarihtir. Eski remote `subtitle`'ı
  (`10:11` yerine `Saat` / öğeler) normal kutucuk olarak çizer.
- Yeni isteğe bağlı alan `ControlState.raise` (bool, yalnızca yığındaki kutucuklar, aşağıya bkz.):
  host bunu yalnızca sabit iki durumda `true` yapar: `claude.sessionList`'te bekleyen oturum varken
  ve `media.nowPlaying` çalarken; durum bitince `null` ile siler.
- Yeni isteğe bağlı alan `TileRow.info` (yalnızca `claude.sessionList`): remote satıra
  dokunulunca bu bilgiyi iPad'de bir sayfada (sheet) gösterir; Mac'e hiçbir şey gitmez (K1). Alanlar,
  hepsi isteğe bağlı: `started` ve `active` (DeckHost'un o oturumdan ilk ve son hook'u aldığı an,
  Mac saatine göre Unix saniyesi; DeckHost yeniden başlarsa `started` o andır; remote "3 sa önce"
  gibi yazar), `model` (en fazla 32 karakter), `context` (bağlam doluluğu 0-1), `cost` (tahmini
  USD, 0-10⁶), `tokensIn`, `tokensCached`, `tokensOut` (DeckHost'un o oturumu ilk gördüğünden
  beri; giriş = `input` + `cacheCreation`, önbellek = `cacheRead`; her biri 0-10¹²; security.md
  5.3). Host `info`'yu yalnızca eylemi olmayan `claude.sessionList` kutucuğunda gönderir (eylemli
  kutucukta dokunuş zaten `input`'tur). Satırda `info` yoksa remote satırı dokunulabilir çizmez.
  Kutucuktaki satır listesi kaydırılmaz (sığdığı kadar çizilir). Eski remote alanı yok sayar.
- Yeni isteğe bağlı alan `ControlState.bars` (yalnızca `mac.topApps`): en fazla 5 satırlık çubuk
  listesi (Ekran Süresi gibi), her satır `{label, value, text, iconHash?}`: `label` en fazla 32
  karakter, `value` 0-1 (Mac'in toplam işlemci kapasitesinin payı, bütün çekirdekler = 1; en büyüğe
  göre ölçeklenmez), `text` (`%7,1`, aynı pay), `iconHash` uygulamanın ikonu (7.4 ikon akışı).
  Eski remote `subtitle`'ı çizer.
- Yeni isteğe bağlı alan `ControlState.active` (bool, Aşama C): tuşun bağlı olduğu şey şu an
  açık (OBS'te geçerli sahne, kayıt/yayın sürüyor; HomeKit ışığı açık; MIDI/OSC `toggle` tuşu açık).
  Remote tuşu vurgulu (dolu, renkli) çizer; `false` ya da yoksa normal. Host rozeti ayrıca gönderir
  ("Kayıtta", "Açık"); yeni remote ikisini birlikte çizer, eski remote `active`'i yok sayar ve
  yalnızca rozeti görür.
- `push` kutucuğu (Aşama C, security.md 5.11): Mac'teki bir betiğin `127.0.0.1:4318`'e ittiği değer.
  Yeni alan yoktur: `text` → `subtitle`'ın ilk satırı, `detail` → ikinci satır, `value` → gösterge,
  `tint` → `tint` (yeni remote `series` yokken göstergeyi de bu renkle çizer; eski remote rengi
  yok sayar). Değer yoksa ya da süresi dolduysa `subtitle` `Veri yok`. Kutucuk `"vpn": "hide"`
  taşıyorsa VPN bağlantısına yalnızca başlık ve `subtitle` olarak `Gizli` gider.
- Kutucuk metni yol, proje adı ya da oturum kimliği taşımaz (security.md 5.2). Tek istisna
  `claude.sessionList` satırlarındaki klasör adıdır (security.md 5.4).

**Yığın (akıllı yığın):** yerleşimdeki isteğe bağlı `ControlLayout.stack` (en fazla 32 karakter,
harf, rakam, `-`; sayfa içinde geçerli) aynı yuvayı paylaşan kutucukları birleştirir: aynı
sayfada aynı `stack` değerini taşıyan kontroller aynı `col`, `row`, `colSpan`, `rowSpan`'dadır,
hepsi `key`'dir, bir yığında 2-6 kontrol olur ve yığının alanıyla kısmen de olsa kesişen başka bir
kontrol olmaz (host yapılandırmayı yüklerken bunu denetler, config.md). Remote yığından bir
kutucuğu çizer, sağ kenarda dikey sayfa noktaları gösterir; dikey kaydırma yığında önceki /
sonraki kutucuğa geçer. Geçiş yalnızca iPad'dedir, Mac'e mesaj gitmez ve sayfa kaydırması
sayılmaz. Kaydırma bir basışı tetiklememeli: yığındaki kutucukta remote `down`'ı dokunuşta değil,
dokunuş sınıflanınca gönderir. Parmak 10 pt'den az hareketle kalkarsa `down` ve hemen `up`
(dokunma); 0,3 sn 10 pt'den az hareketle basılı kalırsa `down`, kalkınca `up` (basılı tutma);
0,3 sn dolmadan 10 pt'den fazla hareket ederse kaydırmadır ve hiçbir girdi gitmez (dikeyse yığın
döner, yataysa sayfa kaydırması gibi `page.request` olur). Basılı tutma başladıktan sonraki hareket
normal tuştaki gibi basışı bozmaz. Aynı sınıflama kart düğmelerine (`part`) ve `info` satırlarına
da uygulanır. `down`'ın `t`'si dokunuşun başladığı andır, böylece uzun basış süresi değişmez. Bu
gecikme yalnızca yığındaki kutucuklar içindir. Gösterilmeyen kutucuk ekranda değildir: basılı tutulan tuş yığın dönerken `cancel` alır
(6.4, K7).

Hangi kutucuk önde: `raise: true` olanlardan yapılandırmada ilk sıradaki; hiçbiri yoksa yığının
ilk kutucuğu. Remote bunu açılışta, `snapshot`'ta ve yerleşim değişince uygular; sonra yalnızca
bir kutucuğun `raise`'i yokken `true` olduğunda (yükselen kenar) o kutucuğa döner. Kullanıcının
kaydırdığı kutucuk, `raise` kalkınca da yerinde kalır. Yığına son dokunuştan (kaydırma ya da
basma) 15 sn geçmeden yükselen kenar gelirse remote 15 sn dolunca döner, o sırada `raise` hâlâ
`true` ise. Eski remote `stack`'i ve `raise`'i yok sayar, kutucukları üst üste çizer: en üstteki
(yapılandırmada sonuncu) görünür ve yalnızca o basılabilir.

| Kaynak | Başlık (yoksa) | `subtitle` | `value` |
|---|---|---|---|
| `claude.fiveHour` | Claude 5 saat | `%42` / `Sıfırlanma 21:20` (bir günden uzaksa `Pzt 09:00`) | kullanılan pay; `mark` + `note` aşağıda |
| `claude.sevenDay` | Claude haftalık | aynı biçim | kullanılan pay |
| `claude.offMac` | Claude bulut | `~$4,10 · ~1,2 mn token` / `Bugün %9 · pencere %3`; kalibrasyondan önce ikinci satır `Kalibrasyon bekleniyor`, ilk rapordan önce `Veri bekleniyor` | yok; Mac dışı kullanım tahmini (security.md 5.17) |
| `codex.fiveHour` | Codex 5 saat | `claude.fiveHour` biçimi; Codex'in kısa penceresi (1 günden kısa) | kullanılan pay; `mark` + `note`, pencere uzunluğu Codex'in bildirdiği |
| `codex.sevenDay` | Codex haftalık | aynı biçim; uzun pencere (1 gün ya da daha uzun) | kullanılan pay; `mark` + `note` |
| `claude.sessions` | Claude Code | `2 aktif · Opus 5.5` / `Bağlam %38 · $3,12` | bağlam doluluğu |
| `deckos.connection` | deckOS | `Yerel ağ` ya da `VPN` / `1 eşleşmiş cihaz` | yok |
| `claude.sessionList` | Claude oturumları | `1 bekliyor` / `2 çalışıyor · 1 boşta` (ilk satır ilk dolu durum) | yok; `rows`: bekleyen, çalışan, boşta sırasıyla `deckOS · bekliyor · 3 dk` |
| `media.nowPlaying` | Şimdi Çalıyor | `Şarkı` / `Sanatçı`; çalan yoksa `Çalan yok` / `Müzik ya da Spotify` | ilerleme; `media` yukarıda |
| `weather` | Hava | `9° · Parçalı bulutlu` / `İstanbul · Y:12° D:6°`; ilk veriye kadar `Veri bekleniyor` | yok; `weather` yukarıda |
| `mac.cpu` | CPU | `%14` / `Kullanıcı %9 · Sistem %5` | yok; `series` son 2 dk (2 sn'de bir, 0-1), `tint` `green` |
| `mac.gpu` | GPU | `%6` / `Kullanım`; ilk okumaya kadar `Veri bekleniyor`, sürücü bildirmiyorsa `Veri yok` / `Bu Mac GPU kullanımı bildirmiyor` | yok; `series`, `tint` `green` |
| `mac.memory` | Bellek | `21,2 GB` / `64,0 GB içinden` (ikili GB, Etkinlik Monitörü gibi) | yok; `series` kullanılan / toplam, `tint` `blue` |
| `mac.network` | Ağ | `↓ 7,9 MB/s` / `↑ 245 KB/s` | yok; `series` indirme, pencerenin en yükseğine göre 0-1, `tint` `orange` |
| `calendar.next` | Takvim | `Sprint` / `Yarın 09:30 – 10:00`; yoksa `Yaklaşan etkinlik yok`; izin yoksa `Takvim izni gerekli` | yok; `calendar` yukarıda |
| `clock` | Saat | `Saat` / öğeler `·` ile | yok; `clock` yukarıda. Host özeti değişince ve dakikada bir yeniler |
| `mac.topApps` | En çok CPU | `Xcode %7,1` / `Safari %5,7` | yok; `bars`: son 60 sn ortalamasıyla en çok CPU kullanan en fazla 5 uygulama, 5 sn'de bir |
| `claude.tokenRate` | Claude token/dk | `18,4 bin` / `çıktı 2,1 bin · önbellek 12,9 bin` (son 60 sn) | yok; `series`: son 10 dk, 30 sn'lik 20 dilim, en büyüğe göre 0-1 |

**Tempo (limit kutucukları):** host, pencere uzunluğunu (5 saat, 7 gün) ve `resets_at`'i
kullanarak geçen payı hesaplar: `mark = (pencere − (resets_at − şimdi)) / pencere`, 3 basamak.
Şimdiye kadarki ortalama hızla `%100`'e varış `şimdi + (100 − kullanılan) × geçen / kullanılan`.
Bu sıfırlanmadan önceyse `note` = `Bu hızla 18:40 civarı dolar` (bir günden uzaksa `Çar 14:00`),
değilse `Bu hızla yeter`; `%100`'de `Doldu`. Pencerenin ilk %5'inde ya da `%1`'in altında tahmin
anlamsızdır: `mark` ve tahmin gönderilmez (`%100`'de yine `Doldu` yazar). Host bu kutucukları yeni veri gelmese de dakikada bir
yeniler (değişmeyen alan gönderilmez).

Codex kutucukları ayrıca Codex bulunamazsa `Codex bulunamadı` / `Mac'e Codex CLI kur`, okuma hata
verirse `Limit okunamadı` / `Codex'te ChatGPT ile giriş yap`, app-server cevap vermeden çıkarsa
`Codex başlamadı` / `Codex CLI'ı güncelle`, hesapta o pencere yoksa `Bu hesapta yok` yazar; Codex
sıfırlanma zamanı vermezse yalnızca yüzde yazar, tempo yoktur (security.md 5.15).

Veri yokken limit kutucukları "Veri bekleniyor", sıfırlanmış pencere "%0 · sıfırlandı",
oturum kutucuğu "Aktif oturum yok", oturum listesi ilk hook'a kadar "Veri bekleniyor", sonra
oturum yoksa "Oturum yok", token kutucuğu ilk veriye kadar "Veri bekleniyor" yazar.
Claude Code verisinin kaynağı security.md 5.2 ve 5.3'tedir.

### 7.7 Claude Code izin soruları

Claude Code Mac'te bir araç için izin sorduğunda host soruyu iPad'e gösterebilir; iPad yalnızca
"izin ver" ya da "reddet" cevabını döner. Akış ve sınırlar security.md 5.5'tedir.

**Yetenek.** İki taraf da `claudePrompt.v1`'i her zaman bildirir. Taraflardan biri
bildirmediyse `prompt.*` mesajı gönderilmez; gelirse host `unknown_type` döner. Özelliğin açık
olup olmadığını yetenek değil Mac'teki ayar belirler: `settings.claudeApprovals` kapalıyken
host `prompt.show` göndermez ve gelen `prompt.answer`'ı yok sayar; bağlantı sırasında açılıp
kapanabilir, yeniden bağlanmak gerekmez.

**`prompt.show`** (host → remote):

```json
{ "type": "prompt.show", "body": {
  "promptID": "9f2c0d7e5b1a4c3e8d6f0a2b4c6e8f10",
  "folder": "deckOS", "tool": "Bash",
  "summary": "rm -rf node_modules && npm install",
  "truncated": false, "canAllow": true, "reason": null,
  "expiresIn": 60
} }
```

| Alan | Anlam |
|---|---|
| `promptID` | 128 bit rastgele, 32 küçük onaltılık karakter. Tek kullanımlık. |
| `folder` | Oturumun klasör adı (yol değil), işaretler dahil en fazla 32 karakter (işaret bölünmez); olmayabilir. |
| `tool` | Araç adı: yalnızca `Bash`, `Edit`, `Write`, `MultiEdit`, `NotebookEdit`, `WebFetch` (security.md 5.5 izin listesi). |
| `summary` | Bash: komut. WebFetch: ham `url` dizesi olduğu gibi (işaretlenmiş); onaylanabilmesi için security.md 5.5 "URL kuralı"na uymalıdır. Dosya araçları: yalnızca bilgi için yol (proje içindeyse göreli, ev klasöründeyse `~/…`, değilse mutlak). En fazla 300 karakter ve 6 satır; sınır işaretlemeden önceki ham metne uygulanır. |
| `truncated` | `summary` kesildiyse ya da satır sınırını aştıysa `true`. |
| `canAllow` | `false` ise remote **İzin ver**'i hiç göstermez, yalnızca "Mac'te cevapla" ve **Reddet** gösterir. Dosya araçlarında her zaman `false`; diğer durumlar security.md 5.5 "Görmeden onay yok"tadır. |
| `reason` | `canAllow: false` iken nedeni: `file`, `url`, `long`, `characters`. Birden çoğu geçerliyse bu sıradaki ilki gönderilir. |
| `expiresIn` | Kalan ömür, saniye (1-60). Mutlak zaman yok; saatler farklı olabilir. |

Metinler host'ta işaretlenir, silinmez: Unicode Cc, Cf, Zl ve Zp sınıfındaki her karakter
(sekme, bidi yön işaretleri, sıfır genişlikli karakterler, U+2028/2029) görünür bir işaretle
değiştirilir (`⟨U+0009⟩`); yalnızca `summary`'deki `\n` satır sonu kalır. Bu `folder`, `tool` ve
`summary`'nin hepsine uygulanır. `summary`'de yazdırılabilir ASCII (U+0020-U+007E) ve `\n`
dışında tek bir karakter varsa `canAllow` `false` olur (security.md 5.5): sekme, görünmez
boşluklar, benzer görünen harfler ve sağdan sola harfler gösterilen metni çalışacak metinden
farklı gösterebilir (`rm -rf ./build⟨TAB⟩~`). Remote metni düz metin olarak, zorunlu soldan
sağa yönde çizer: Markdown, bağlantı ya da veri algılama yok; uzun satırlar kaydırılır, asla
kesilmez, gerekirse kart kaydırılır.

**`prompt.clear`** (host → remote): `{ "promptID": "…", "reason": "answered" | "expired" | "cancelled" }`.
`answered`: bir cihaz cevapladı. `expired`: süre doldu. `cancelled`: soru artık cevap
beklemiyor (Claude Code hook'u kapattı, örneğin terminalden cevaplandığı ya da tur kesildiği için;
ya da `claudeApprovals` kapatıldı). Remote kartı kapatır; bilmediği `promptID`'yi yok sayar.

**`prompt.answer`** (remote → host): `{ "promptID": "…", "allow": true }`. Yanıt yoktur.

- Host cevabı yalnızca o `promptID` için `prompt.show` gönderdiği, kimliği doğrulanmış ve VPN
  üzerinden olmayan bağlantıdan kabul eder. Başka her durum (bilinmeyen, süresi geçmiş,
  cevaplanmış, başka bağlantıya gösterilmiş, biçimsiz `promptID`) sessizce yok sayılır; hangi
  kimliklerin açık olduğu bu yolla öğrenilemez. `allow` boolean değilse `bad_message`.
- `canAllow: false` olan bir soruya `allow: true` gelirse yok sayılır.
- İlk geçerli cevap kazanır; host diğer bağlantılara `prompt.clear` (`answered`) gönderir.
  Cevaplayan cihaz kendi kartını cevap verir vermez kapatır.
- Remote yeniden bağlandığında eski cevapları göndermez (K7). Host açık soruları kalan
  `expiresIn` ile yeniden `prompt.show` olarak gönderir (yeni bir `promptID` üretmez).

**Remote kartı.**

- Hangi sayfada olursa olsun ekranın ortasında açılır ve alttaki tuşlara dokunmayı engeller.
  Açıldığı anda basılı kontroller için `cancel`/`end` gönderilir (K7, 6.4).
- Üstte klasör ve araç, sağda geri sayım; ortada `summary` eş aralıklı yazıyla. `truncated`
  ise metnin sonunda "… (kesildi)". `canAllow: false` iken nedeni tek satırla yazılır
  (`reason`: `file` "Dosya değişikliği: Mac'te onayla", `url` "Adres doğrulanamadı: Mac'te onayla",
  `long` "Uzun metin: Mac'te onayla",
  `characters` "Özel karakter: Mac'te onayla").
- **Reddet** her zaman; **İzin ver** yalnızca `canAllow` iken. İzin ver, kartın gösterdiği soru
  her değiştiğinde (sıradaki soru) 0,5 s sonra etkin olur.
- Yeni sorular kuyruğa girer, görünen kartın yerine geçmez; kartta "1/2" yazar.
- Süre dolunca remote kartı kendisi de kapatır ve cevap göndermez.
- Uygulama etkin olmaktan çıkınca (Denetim Merkezi, uygulama değiştirici) kart örtülür, metni
  ekranda kalmaz; arka plana geçince kart silinir (uygulama değiştirici ekran görüntüsü almasın).
  Soru metni diske, önbelleğe ya da günlüğe yazılmaz; bildirim gösterilmez.

**Sınırlar.** `prompt.answer` en fazla 4 KiB ve bağlantı başına 10/s; fazlası atılır.

## 8. Birden çok cihaz ve bağlantı kopması

- v1 tek iPad içindir, ama host her kimliği doğrulanmış bağlantıya aynı yerleşimi ve aynı durumu
  yayınlar; sayfa seçimi bağlantı başınadır. Cihaza özel profiller (`deviceID`'ye göre) sonraki
  sürümde eklenebilir; bu, yeni bir isteğe bağlı alan olduğu için ana sürüm gerektirmez.
- iPadOS uygulama arka plana geçince ya da ekran kilitlenince bağlantı kapanır; bu normaldir.
  Ön plana dönünce remote hemen yeniden bağlanır ve yeni `snapshot` alır. Kısa süre etkin
  olmaktan çıkmak (Denetim Merkezi, bildirim, uygulama değiştirici hareketi) bağlantıyı kapatmaz;
  basılı tuşlar `cancel`, tutulan fader'lar `end` alır (6.4).
- Mac kapalı ya da ulaşılamıyorsa remote son çizdiği yerleşimi gri ve devre dışı gösterir,
  üstte "Mac'e bağlanılamıyor" yazar. Gri desteye dokunmak hiçbir şey göndermez; yazı sallanır ve
  ayrı bir "gönderilmedi" sesi çalar (K7). Yeniden deneme: 0,5 s'den başlayıp iki katına çıkan,
  en fazla 3 s bekleme; Bonjour'da host yeniden görünürse hemen dener.
- Remote, Mac'in son kimliği doğrulanmış bağlantıdaki adresini (IP ve port) yalnızca bellekte
  tutar; kopunca ya da ön plana dönünce önce bu adresi 2 s bağlantı süresiyle dener, olmazsa
  Bonjour'a (ve varsa 10'daki adrese) geçer. Bu adres de aynı sabitleme ve `hostID` denetiminden
  geçer (security.md 4.1, T3); yanlış adres yalnızca bağlantının başarısız olmasıdır.
- Remote son yerleşimi ve ikonları önbellekte tutabilir (yalnızca görünüm verisi; eylem
  tanımı remote'a hiç gelmez).

## 9. Mixr yerel kontrol API'si (DeckHost → Mixr)

Karar: sesi Mixr yönetir; DeckHost ses için process tap kurmaz. API Mixr reposunda
`Mixr/Control/` altındadır (Aşama 4); bu bölüm onun son biçimidir. Mixr'daki her değişiklik
menünün kullandığı denetleyicilerden geçer, yani API ikinci bir ses yolu açmaz.

### 9.1 Taşıma

- Unix domain socket: `~/Library/Application Support/Mixr/control.sock`. Klasör izni `0700`,
  soket `0600`. TCP ya da loopback portu açılmaz.
- Mixr bağlanan sürecin kullanıcı kimliğini `getpeereid` (altında `LOCAL_PEERCRED`) ile okur;
  kendi uid'i değilse bağlantıyı kapatır. DeckHost da yalnızca kendi kullanıcısına ait bir sokete
  bağlanır. Ayrıntı: [security.md, bölüm 8](security.md#8-mixr-yerel-api).
- Çerçeveleme: satır başına bir JSON nesnesi (JSON Lines), satır en fazla 64 KiB; uzun satır
  bağlantıyı kapatır. Mixr en fazla 4 istemci kabul eder; okumayan istemci (1 MiB gönderilmemiş
  veri) kapatılır.
- Mixr çalışmıyorsa soket yoktur; DeckHost Mixr tuşlarını `enabled: false` ve "Mixr kapalı"
  rozetiyle gösterir, 5 s arayla yeniden dener. Mixr'ı başlatmak ayrı ve açık bir eylemdir.
- İkinci bir Mixr canlı soketi silmez (bağlanabiliyorsa API'siz çalışır); çökmeden kalan ölü
  soket silinip yeniden oluşturulur; yolda soket olmayan bir dosya varsa ona dokunulmaz.

### 9.2 Mesajlar

İstek: `{ "type", "id", "body" }`; `id` negatif olmayan tamsayıdır ve zorunludur. Yanıt aynı
`type` ve `re: id` taşır. Hata: `{ "type": "error", "re": id, "body": { "code" } }`. Olaylarda
`re` yoktur. İlk mesaj `hello` olmalıdır; önce başka bir şey gelirse Mixr `bad_message` yanıtlayıp
kapatır. `hello`'dan sonraki hatalı istekler bağlantıyı kapatmaz.

```json
{"type":"hello","id":1,"body":{"api":{"min":1,"max":1},"client":"DeckHost/0.1.0"}}
{"type":"hello","re":1,"body":{"api":1,"server":"Mixr/0.1"}}
```

| İstek | `body` | Yanıt `body` / not |
|---|---|---|
| `apps.list` | `{}` ya da yok | `{ "apps": [ { "appID", "name", "bundleID"?, "volume", "muted", "outputUID"? } ] }` Yalnızca şu an ses çalan uygulamalar (Mixr'ın `AudioAppMonitor` listesi). |
| `app.setVolume` | `{ "appID", "volume" }` | `{ "app" }`. `volume` sayı; Mixr `AppVolume.clampedVolume` ile 0...1'e kırpar. |
| `app.setMuted` | `{ "appID", "muted": bool }` | `{ "app" }`. Toggle yerine mutlak değer: tekrar gönderilse de sonuç aynıdır. |
| `app.setOutput` | `{ "appID", "outputUID": string \| null }` | `{ "app" }`. Anahtar zorunlu; `null` = sistem varsayılanı. |
| `output.get` | `{}` ya da yok | `{ "output": { "name"?, "volume"?, "muted", "canSetVolume", "canMute" } }` |
| `output.setVolume` | `{ "volume" }` | `{ "output" }`. Sistem çıkış cihazı sesi, 0...1'e kırpılır. |
| `output.setMuted` | `{ "muted": bool }` | `{ "output" }` |
| `devices.list` | `{}` ya da yok | `{ "devices": [ { "uid", "name" } ] }` |
| `input.get` | `{}` ya da yok | `{ "input": { "name"?, "muted", "canMute", "held" } }` Sistem giriş cihazı (mikrofon). `held` = bas-konuş tutuşu sürüyor. |
| `input.setMuted` | `{ "muted": bool, "holdSeconds"?, "holdID"? }` | `{ "input" }`. `holdSeconds` yalnızca `muted: false` ile, 0 < h ≤ 10; varsa bas-konuş tutuşudur (aşağıda). `holdID` yalnızca `holdSeconds` ile, negatif olmayan tamsayı: basışın kimliği. |
| `subscribe` | `{ "topics": ["apps", "output", "devices", "input"] }` | `{ "topics" }`. Bilinmeyen konu `bad_message`. Sonrasında olaylar gelir. |

Olaylar (Mixr → DeckHost, yalnızca abone olunan konular): `apps.changed { apps }`,
`output.changed { output }`, `devices.changed { devices }`, `input.changed { input }`. Mixr bir
konuyu yalnızca içeriği değiştiğinde gönderir.

Bas-konuş tutuşu (`input.setMuted` + `holdSeconds`): Mixr mikrofonu açar ve `holdSeconds`
(0,5...10'a kırpılır) içinde aynı istemciden yeni bir tutuş gelmezse yeniden sessize alır.
Tutuş, başladığı cihazı hatırlar: varsayılan giriş değişse de o cihazı sessize alır. Yenilemeler
ne olursa olsun bir tutuş en fazla 60 s sürer; sonra mikrofon sessize alınır. İstemci bağlantısı
kapanınca, Mac uykudan uyanınca, tutuşun cihazı varsayılan giriş olmaktan çıkınca ya da
`holdSeconds`'suz bir `input.setMuted` gelince tutuş biter (kapanma, uyanma ve cihaz değişikliğinde
mikrofon sessize alınır).

Biten bir tutuş aynı basışın gecikmiş yenilemeleriyle yeniden açılmaz ve 60 s sayacı baştan
başlamaz. `holdID` basışı adlandırır: istemci her yeni basışta bağlantı içinde öncekilerden büyük
bir `holdID` seçer, yenilemelerde aynısını gönderir. Mixr her bağlantı için gördüğü en büyük
`holdID`'yi tutar; açık tutuşun `holdID`'siyle gelen istek yenilemedir, daha büyük `holdID` yeni
basıştır, diğerleri (bitmiş bir basış) hiçbir şey açmaz ve hata vermeden güncel `input`'u döner.
Tutuş biterken (uyanma, cihaz değişikliği, bağlantı kapanması ya da herhangi bir mutlak
`input.setMuted`) onu o ana kadar tutmuş her bağlantı, tutuşu kendi mutlak isteğiyle bitiren hariç,
`holdID`'siz tutuş isteklerinde engellenir: kendisi mutlak bir `input.setMuted` (tuş bırakma)
gönderene kadar bunlar hiçbir şey açmaz. Böylece `holdID` göndermeyen eski istemciler de biten bir
tutuşu yenilemeyle yeniden açamaz. Yeni basışın mikrofonu açması başarısız olursa o basışın
yenilemeleri yeniden denemez; tuş yeniden basılmalıdır. Eski istemcinin kendi bağlantısından
gelen mutlak sessize alma tuş bırakmadan ayırt edilemez; bu durum yalnızca `holdID` ile korunur. Eski Mixr bilinmeyen `holdID` alanını yok sayar.

- `appID`, Mixr'ın `AudioApp.id` değeridir (biliniyorsa bundle ID, yoksa `pid:<n>`).
  `appID` ve `outputUID` en fazla 512 bayt.
- Mixr yalnızca ses çalan uygulamaları kontrol edebilir. Listede olmayan `appID` için
  `error` (`app_not_running`) döner; DeckHost tuşu "Çalmıyor" olarak gösterir.
- Hata kodları: `bad_message`, `unknown_type`, `app_not_running`, `device_not_found`,
  `permission_denied` (Mixr'ın ses yakalama izni yoksa), `not_supported` (çıkış cihazında ses ya
  da sessiz ayarı yok), `version_unsupported` (Mixr sonra kapatır).

### 9.3 Durum akışı

DeckHost bağlanınca `hello`, sonra `subscribe` (üç konu), `apps.list`, `output.get` ve
`devices.list` gönderir. Ardından `input.get` ile yoklar; yanıt gelirse `input` konusunu da içeren
ikinci bir `subscribe` gönderir. Eski bir Mixr `unknown_type` verirse giriş eylemleri rozetsiz
`enabled: false` olur, diğer eylemler etkilenmez. Gelen yanıt ve olayları kendi Mixr durumuna işler, kontrol durumlarına
çevirir ve remote'a `state.patch` olarak gönderir (yalnızca değişen alanlar). Böylece ses Mixr
menüsünden de değişse iPad aynı değeri gösterir. Mixr ayarları kendi `UserDefaults`'unda kalır;
DeckHost onları kopyalamaz.

| Eylem | Durum |
|---|---|
| Hepsi, Mixr kapalı | `enabled: false`, rozet "Mixr kapalı" |
| `mixr.app.*`, uygulama çalmıyor | `enabled: false`, rozet "Çalmıyor" |
| `mixr.app.volume` | `value` = uygulama sesi; sessizse rozet "Sessiz" |
| `mixr.app.mute`, `mixr.output.mute` | sessizse rozet "Sessiz"; cihazda sessiz ayarı yoksa `enabled: false` |
| `mixr.app.output` | seçilen cihaz bağlı değilse `enabled: false` |
| `mixr.output.volume` | `value` = çıkış sesi; cihazın ses ayarı yoksa `enabled: false` |
| `mixr.input.mute` | sessizse rozet "Sessiz"; giriş cihazı yoksa ya da sessiz ayarı yoksa `enabled: false` |
| `mixr.input.talk` | Mixr'da bas-konuş tutuşu sürüyor ve mikrofon açıkken rozet "Açık"; yoksa / ayarı yoksa ya da `confirmOnMac` varsa `enabled: false` |

Eksik macOS izni rozeti ("İzin gerekli") Mixr rozetinden önce gelir.

### 9.4 Girdiden isteğe

| Eylem | Tuş `down` | Fader (`begin`/`change`/`end`) | Döner (`delta`) |
|---|---|---|---|
| `mixr.app.volume`, `mixr.output.volume` | `step` varsa mevcut + `step`, yoksa bir şey yapmaz | değerin kendisi | mevcut + `delta` × `step` (yoksa 0,02) |
| `mixr.app.mute`, `mixr.output.mute` | mevcudun tersi (mutlak `setMuted`) | - | - |
| `mixr.app.output` | `setOutput` | - | - |
| `mixr.input.mute` | mevcudun tersi (mutlak `input.setMuted`) | - | - |
| `mixr.input.talk` | basılı tutulur (aşağıda) | - | - |

Sonuç her zaman 0...1'e kırpılır. Tuş `up` bir şey yapmaz. Host ses isteğini gönderir göndermez
kendi kopyasındaki değeri günceller (hızlı döner adımları birikir); Mixr'ın yanıtı ya da olayı
gerçek değeri yazar. Mixr isteği reddederse remote `action_failed` alır.

`mixr.input.talk` (bas-konuş): tuş `tap` taşımaz, `down` hemen gelir. Herhangi bir oturumda
bu eylemin tuşu basılı olduğu sürece DeckHost her 1 s'de `input.setMuted {muted: false,
holdSeconds: 3, holdID}` gönderir. `holdID` hiçbir oturumda tuş basılı değilken gelen ilk
basışta bir artar; başka oturumların basışları aynı tutuşu sürdürür. Mixr bağlantısı tutuş sırasında koparsa
DeckHost yeniden bağlansa da o basışı yenilemez; mikrofon için tuş yeniden basılmalıdır. Tuş `up`/`cancel` olunca, oturum kapanınca ya da yapılandırma tuşu
kaldırınca, kapatınca ya da tuş başka bir nedenle çalışamaz olunca (izin, VPN) `input.setMuted
{muted: true}` gönderir. Mac onayı (`confirmOnMac`) olan bir bas-konuş tuşu hiç çalışmaz (K8). Bağlantı ya da DeckHost giderse Mixr en geç
3 s içinde kendisi sessize alır (K7).

## 10. Uzaktan erişim (Aşama 5)

Varsayılan yalnızca yerel ağdır. Mac'te "VPN üzerinden erişime izin ver" açılınca aynı protokol
Tailscale gibi bir VPN üzerinden çalışır:

- Kimlik doğrulama ağ yoluna bağlı değildir (sabitlenmiş sertifika + cihaz anahtarı), bu yüzden
  VPN üzerinden aynı akış değişmeden çalışır.
- Bonjour VPN'de çalışmadığı için remote, host için elle girilen ya da eşleştirmede öğrenilen bir
  adres (ör. Tailscale IP'si ya da MagicDNS adı) saklar. Remote önce Bonjour'da arar; 2 s içinde
  bulamazsa bu adresin 48590 portuna bağlanır. Her yeniden denemede aynı sıra izlenir.
- Eşleştirme QR'ı, ayar açıksa isteğe bağlı `a=<adres>` taşır (Mac'in Tailscale adresi, IPv4
  önce). `a` yalnızca harf, rakam, `.`, `-`, `:` içerir, en fazla 253 bayttır; geçersizse yok
  sayılır. Adres yalnızca nereye bakılacağını söyler, kimliği `fp` belirler.
- Port yönlendirme, UPnP ya da bulut aktarma sunucusu kullanılmaz. Hangi kaynak adreslerin
  kabul edildiği [security.md, bölüm 9](security.md#9-uzaktan-erişim-vpn) içindedir.

## 11. Yapılandırma dosyası (bu belgenin dışında, not)

Host yapılandırması (sayfalar, kontroller, eylemler) JSON'dur ve ilk günden `schemaVersion`
alanı ile taşıma (migration) adımları taşır. Bu dosya ağ protokolünün parçası değildir ve asla
remote'a gönderilmez; yalnızca ondan türetilen yerleşim ve durumlar gönderilir. Şeması Aşama 1'de
DeckCore ile tanımlanır.

## 12. DeckHome yerel API'si (DeckHost → DeckHome, Aşama C)

DeckHome HomeKit'e erişen Mac Catalyst yardımcısıdır (security.md 5.14). Taşıma ve çerçeveleme
Mixr API'siyle (9.1, 9.2) aynıdır: soket `~/Library/Application Support/deckOS/home/control.sock`,
JSON Lines, `{ "type", "id", "body" }` istek, `re` taşıyan yanıt, ilk mesaj `hello`
(`{"api":{"min":1,"max":1},"client":"DeckHost/…"}` → `{"api":1,"server":"DeckHome/…"}`).

| İstek | `body` | Yanıt `body` / not |
|---|---|---|
| `home.list` | `{}` | `{ "authorized": bool, "services": [ { "id", "accessory", "name", "room"?, "kind", "on"?, "brightness"?, "reachable" } ], "scenes": [ { "id", "name" } ] }`. Liste aksesuar değil hizmet başınadır (tavan fanı + ışığı iki satırdır, çok prizli uzatma her priz için bir satır). `kind` `light`, `outlet`, `switch` ya da `fan` (security.md 5.14 izin listesi); `on` ışık/priz/anahtarda `PowerState`, fanda `Active` (eski fan hizmetinde `PowerState`); `brightness` 0-100 yalnızca ışıkta. Başka tür hiç listelenmez. En fazla 256 hizmet ve 128 sahne; fazlası atlanır. |
| `service.setOn` | `{ "id", "on": bool }` | `{ "service" }`. Mutlak değer (toggle değil). |
| `service.setBrightness` | `{ "id", "brightness" }` | `{ "service" }`. Tamsayı, DeckHome 0-100'e kırpar. |
| `scene.run` | `{ "id" }` | `{}`. Güvenli aksesuara dokunan sahne `not_allowed`. |
| `subscribe` | `{ "topics": ["home"] }` | Sonra `home.changed { services, scenes }` olayları (yalnızca değişince). |

- `id` HomeKit hizmetinin ya da sahnenin UUID'sidir (36 karakter); `accessory`, `name` ve `room` en fazla 64
  karakter, kontrol karakteri yok. DeckHost bunları ve `brightness`'ı (0-100) kendisi de denetler,
  tutmayan satırı atar; DeckHome'a da güvenmez.
- Yalnızca Ev uygulamasındaki birincil ev listelenir.
- Hata kodları: `bad_message`, `unknown_type`, `not_found`, `not_allowed` (izin listesi dışı),
  `unreachable` (aksesuar yanıt vermiyor), `not_authorized` (Ev izni yok), `version_unsupported`.
- Durum ve girdi eşlemesi:

| Eylem | Durum | Tuş `down` | Fader / döner |
|---|---|---|---|
| Hepsi, DeckHome kapalı | `enabled: false`, rozet "Ev kapalı" | - | - |
| Hepsi, Ev izni yok | `enabled: false`, rozet "İzin gerekli" | - | - |
| `home.toggle` | `active` = açık; ulaşılamıyorsa `enabled: false`, rozet "Yanıt yok" | `service.setOn(!on)` | - |
| `home.brightness` | `value` = parlaklık/100, `active` = açık | `step` varsa mevcut + `step`, yoksa bir şey yapmaz (9.4 gibi) | fader değeri; döner mevcut + `delta` × `step` (yoksa 0,05) |
| `home.scene` | sahne yoksa `enabled: false`, rozet "Bulunamadı" | `scene.run` | - |

Ad çözümü (yapılandırmadaki ad → `id`) DeckHost'tadır: `accessory` aksesuar adıyla eşleşir; aksesuarın
birden çok uygun hizmeti varsa `service` (hizmet adı, ör. "Işık") ile seçilir, yoksa ilk uygun hizmet
kullanılır (`home.brightness` için ilk ışık). Ad birden çok aksesuara uyarsa `room` ile daraltılır
(`"room": "Salon"`), yine birden çoksa rozet "Bulunamadı". Parlaklık isteği
gönderilir gönderilmez yerel kopya güncellenir (9.4 gibi); DeckHome'un yanıtı gerçek değeri yazar.

## 13. Değişiklik kaydı

| Tarih | Sürüm | Değişiklik |
|---|---|---|
| 2026-12-10 | 1 (taslak) | İlk sürüm. |
| 2026-12-10 | 1 (taslak) | İmza biçimi (ham `r ‖ s`) ve transkript girdileri netleşti (security.md 4.2). Host `hello`'dan hemen sonra, eşleşmemiş cihaza da `auth.challenge` gönderir; `pair.accept`'ten sonra yeni bir `auth.challenge` gelir. |
| 2026-12-10 | 1 (taslak) | Bölüm 9 Mixr PR'ıyla kesinleşti: `output.get`, `unknown_type`, `not_supported`, `app.changed` yerine tam liste `apps.changed`, durum tablosu ve girdi eşlemesi (9.3, 9.4). Host fader/döner girdisini işler (6.2-6.4) ve Mixr durumunu `state.patch` ile gönderir. |
| 2026-12-10 | 1 | Aşama 5: sayfa geçişi kuralları (7.3), sabit port 48590 (2), uzaktan erişim ve QR `a` (10). Yeni mesaj yok. |
| 2026-12-10 | 1 | Aşama 6: dinamik sayfalar ve menüler (7.5); isteğe bağlı `ControlState.hidden` ve `PageLayout.hidden`. Yeni mesaj yok. |
| 2026-12-10 | 1 | Pano kutucukları (7.6): isteğe bağlı `ControlState.subtitle`. Yeni mesaj yok. |
| 2026-12-10 | 1 | Pano: `claude.tokenRate` kutucuğu ve isteğe bağlı `ControlState.series` (7.6). Yeni mesaj yok. |
| 2026-12-10 | 1 | Pano: limit kutucuklarında tempo; isteğe bağlı `ControlState.mark` ve `note` (7.6). Yeni mesaj yok. |
| 2026-12-10 | 1 | Pano: `claude.sessionList` kutucuğu ve isteğe bağlı `ControlState.rows` (7.6). Yeni mesaj yok. |
| 2026-12-10 | 1 | Claude Code izin soruları (7.7): `prompt.show`, `prompt.clear`, `prompt.answer`; yetenek `claudePrompt.v1`. İsteğe bağlı mesajlar, ana sürüm değişmez. |
| 2026-12-10 | 1 | Pano: `media.nowPlaying` kutucuğu, isteğe bağlı `ControlState.media` (7.6) ve `input.part` (6.1). Yeni mesaj yok. |
| 2026-12-10 | 1 | Pano: `weather` kutucuğu, isteğe bağlı `ControlState.weather` (7.6). Yeni mesaj yok. |
| 2026-12-10 | 1 | Pano: `mac.cpu`, `mac.gpu`, `mac.memory`, `mac.network` kutucukları ve isteğe bağlı `ControlState.tint` (7.6). Yeni mesaj yok. |
| 2026-12-10 | 1 | Pano: `calendar.next` kutucuğu ve isteğe bağlı `ControlState.calendar` (7.6). Yeni mesaj yok. |
| 2026-12-10 | 1 | Otomatik sayfa ve boşta ilk sayfaya dönüş (7.3): host `page.show`'u kendisi gönderebilir. Yeni mesaj yok. |
| 2026-12-10 | 1 | Kaydırma ve sayfa noktaları (7.3): `page.request`; yetenek `pageRequest.v1`. İsteğe bağlı mesaj, ana sürüm değişmez. |
| 2026-12-11 | 1 | Simge ikonlarının yuvarlağı tablodaki renkle dolu (7.4). Mesaj ve alan değişmez. |
| 2026-12-11 | 1 | Pano: `clock` ve `mac.topApps` kutucukları, isteğe bağlı `ControlState.clock`, `raise`, `bars`, `TileRow.info` ve yerleşimde `ControlLayout.stack` (7.6). Yeni mesaj yok. |
| 2026-12-11 | 1 | Tuşun üstünden kaydırma: isteğe bağlı `ControlLayout.tap` (6.1 "Dokunuş", 7.1). Yeni mesaj yok. |
| 2026-12-11 | 1 | Aşama C: isteğe bağlı `ControlState.active`, `push` kutucuğu (7.6); DeckHome yerel API'si (12). OBS, MIDI ve OSC yalnızca Mac'te çalışır, remote mesajı eklenmez. |
| 2026-12-11 | 1 | Pano: `codex.fiveHour` ve `codex.sevenDay` kutucukları (7.6, security.md 5.15). Yeni mesaj ya da alan yok. |
| 2026-12-11 | 1 | Sayfa sabitleme (7.3 "Sabitleme"): `page.request`'e isteğe bağlı `pin`; yetenek `pagePin.v1`. Yeni mesaj yok. |
| 2026-12-11 | 1 | `claude.reply` ve `claude.target` eylemleri (security.md 5.16): Claude'a sabit cevap normal `input` ile; tuşun `subtitle`'ı hedef klasör, `note` sıra uyarısı, hedef yoksa `enabled: false`; durum bütün bağlantılara aynı. Yeni mesaj yok. |
| 2026-12-11 | 1 | Pano: `claude.offMac` kutucuğu; Claude limitleri oturum yokken `claude -p /usage` ile (7.6, security.md 5.17). Yeni mesaj ya da alan yok. |
| 2026-12-11 | 1 | Mixr API: `input.get`, `input.setMuted` (`holdSeconds` tutuşu), `input` konusu (9.2); eylemler `mixr.input.mute`, `mixr.input.talk` (9.3, 9.4). Remote mesajı eklenmez. |
| 2026-12-11 | 1 | Hızlı kopma tespiti ve yeniden bağlanma: remote 3 s'de `ping`, 10 s'de ölü, basışta yoklama (5.3); kısa etkin olmama bağlantıyı kapatmaz, bekleme tavanı 3 s, son adres önce (8). Yeni mesaj yok. |
| 2026-12-11 | 1 | Mixr API: `input.setMuted`'a isteğe bağlı `holdID` (basış kimliği); biten tutuş eski yenilemelerle yeniden açılmaz, 60 s sayacı sıfırlanmaz; giriş cihazı değişikliği tutuşu bitirir (9.2, 9.4). Eski istemci ve eski Mixr ile uyumlu. |
