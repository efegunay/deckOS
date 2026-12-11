# deckOS: imzalı kurulum

DeckHost Developer ID ile imzalanır ve notarize edilir; DeckRemote aynı ücretli hesapla
imzalanır (security.md 14). Bu belge bir kerelik hazırlığı ve geçişi anlatır. Günlük güncelleme
tek komuttur: `~/deckOS/scripts/install-host.sh --update`.

## 1. Bir kerelik hazırlık (Mac)

1. Developer ID sertifikası Keychain'de olmalı:
   `security find-identity -v -p codesigning` çıktısında
   `Developer ID Application: … (6XMZB5TC3G)` görünür. Yoksa Xcode > Settings > Accounts >
   takım > Manage Certificates > + > Developer ID Application.
2. Uygulamaya özel parola: [account.apple.com](https://account.apple.com) > Giriş ve Güvenlik >
   Uygulamaya Özel Parolalar > yeni parola (ad: `deckos-notary`). Parolayı kopyala.
3. notarytool profilini kaydet (parolayı soracak, Keychain'e yazar; repoya hiçbir şey girmez):

   ```sh
   xcrun notarytool store-credentials deckos-notary --apple-id <Apple ID e-postan> --team-id 6XMZB5TC3G
   ```

## 2. Apple Development kopyasından geçiş (bir kez)

Eski kurulum Apple Development imzalı ve host anahtarı giriş Keychain'inde. Developer ID kopyası
anahtarı veri koruma Keychain'inde tutar, bu yüzden bir kez yeni anahtar üretir (security.md 4.1
"Göç"). Bunun bedeli: iPad bir kez yeniden eşleşir, macOS izinleri bir kez yeniden sorulur.

```sh
cd ~/deckOS && git switch main && git pull --ff-only
./scripts/install-host.sh --new-identity
```

(Önce elle çekmek gerekiyor: eski betik `--new-identity`'yi tanımıyor. Bundan sonra `--update`
çektiği yeni betiği çalıştırır.)

Betik derler, Developer ID ile imzalar, `build/deckOS-<sürüm>-<commit>.dmg` yapar, notarize eder
(birkaç dakika), damgalar, kurar ve açar. Sonra:

1. iPad'de deckOS birkaç denemeden sonra "Bulunan Mac'in kimliği eşleşmiyor" der.
   Ayarlar > **Bu Mac'i unut**.
2. Mac'te deckOS menüsü > **Cihaz eşleştir…**, iPad'de QR'ı okut, kodu onayla.
3. Mac menüsündeki Cihazlar'dan eski iPad kaydını kaldır.
4. İstenince Erişilebilirlik, Takvim ve Otomasyon izinlerini yeniden ver. "Girişte aç" kapalı
   görünüyorsa yeniden aç.

## 3. Doğrulama

- `spctl --assess -vv /Applications/DeckHost.app` → `source=Notarized Developer ID`.
- Bir güncelleme daha: `./scripts/install-host.sh --update`. iPad eşleşmesi ve izinler kalır;
  betik `--new-identity` istemez.

## 4. iPad (DeckRemote)

DeckRemote ücretli takımın geliştirme profiliyle imzalanır: 7 gün değil, profil süresince (bir yıl)
çalışır. iPad'i kabloyla ya da aynı Wi-Fi'da bağla, kilidini aç (Geliştirici Modu açık olmalı):

```sh
cd ~/deckOS && ./scripts/install-remote.sh
```

Betik iPad'i bulur, takımın hesabıyla derler, profilin takımını ve bitiş tarihini denetler (30
günden kısaysa ücretsiz hesap profili sayar ve durur), kurar ve açar. Sonraki güncellemeler:
`./scripts/install-remote.sh --update`. Aynı takımla yapılan güncellemelerde eşleşme kalır.

iPad'deki deckOS daha önce başka bir takımla (ücretsiz hesap) kurulduysa kurulum reddedilir:
iPad'de deckOS'u sil, betiği yeniden çalıştır ve bir kez yeniden eşleştir (2. bölümdeki 2. ve 3. adımlar).
Birden fazla iPad erişilebilirse kabloyla bağlı olanı seçer; yoksa adlarını ve kimliklerini listeler:
`DECKOS_DEVICE=<kimlik> ./scripts/install-remote.sh` (ad da olur ama iPad adındaki kesme işareti
çoğu zaman ’ karakteridir).

## Notlar

- Xcode Run (Debug) aynı takımla imzalandığı için aynı anahtarı bulur (erişim grubu,
  security.md 4.1). İlk Run'da Xcode bu Mac'i takıma kaydedip geliştirme profili yapar.
- `--skip-notarize`: ağ yokken ya da hızlı denemede imzalar ve kurar, .dmg yapmaz. Bu Mac'te
  çalışır; başkasına verilecek kopya için kullanma.
- Giriş Keychain'indeki eski "deckOS host identity" anahtarı silinmez. İstersen Anahtar Zinciri
  Erişimi'nden elle silebilirsin; uygulama silmez (security.md 4.1).

## CI runner (Mac)

`Apps (macOS)` (deckOS) ve mixr'ın `CI` işi GitHub'ın ücretli macOS makinelerinde değil, bu
Mac'te çalışır. Kurulum bir kerelik:

```sh
cd ~/deckOS && git switch main && git pull --ff-only
gh auth login            # yoksa: brew install gh; token yapıştırmamak için
./scripts/ci-runner.sh install
```

- İşler `deckci` adlı gizli, yönetici olmayan bir kullanıcıyla çalışır (LaunchDaemon). Giriş
  Keychain'ine ve imza kimliklerine erişemez; CI imzasız derler. macOS'ta her kullanıcı diğer
  ev klasörlerindeki açık dosyaları okuyabildiği için betik ev klasörünü kapatmayı önerir
  (`chmod go-rwx ~`); "Y" de.
- Her runner yalnızca kendi repo'suna bağlıdır; iş akışları fork PR'larını çalıştırmaz.
- Mac kapalıyken ya da uyurken iş kuyrukta bekler. Acil durumda Actions > iş akışı >
  Run workflow > runner `github` (ücretli dakika).
- Durum: `./scripts/ci-runner.sh status`. Kaldırma: `./scripts/ci-runner.sh uninstall`.
