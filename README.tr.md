![Glint çentiğinde örnek ChatGPT kotaları ve yenilenme saatleri](docs/images/glint.png)

[English](README.md) · [Kurulum](#kurulum) · [Gizlilik](PRIVACY.md) · [Ayrıntılı bağlantı rehberi (İngilizce)](docs/integrations.md)

# Glint

Glint, Mac ekranının üst kenarında yapay zekâ servislerinin **kalan kullanım hakkını, yenilenme saatlerini ve arka plandaki görevleri** gösterir. Fiziksel çentiği olmayan Mac’lerde ve harici ekranlarda da çalışır.

**v0.2.1** · Command Line Tools ile kaynak kurulumu ve Glint içinden Homebrew Formula güncellemesi. [Sürüm notları](docs/v0.2.1-surum-notlari.md)

macOS 14 ve üzeri · Apple Silicon ve Intel · Türkçe arayüz

## Kurulum

### Homebrew

ZIP ve Homebrew için Xcode gerekmez.

```sh
brew install --cask aetherixdevtr/tap/glint
open -a Glint
```

### ZIP

[Glint 0.2.1 indir](https://github.com/Aetherixdevtr/Glint/releases/download/v0.2.1/Glint-0.2.1.zip) · [SHA-256](https://github.com/Aetherixdevtr/Glint/releases/download/v0.2.1/Glint-0.2.1.zip.sha256) · [İmza](https://github.com/Aetherixdevtr/Glint/releases/download/v0.2.1/Glint-0.2.1.zip.sig)

Arşivi açıp Glint.app dosyasını `/Applications` veya `~/Applications` klasörüne taşı. Glint’i açtığında simgesi ekranın üst ortasında görünür.

**v0.1’den geçiş** için Glint’i kapatıp eski uygulamayı ZIP’teki kopyayla aynı yerde değiştir. Homebrew’a geçiyorsan önce eski uygulamayı kaldır. Konumu değiştiyse **AI Hub → Görevler** bağlantılarını kontrol et.

> Apple Developer ID imzası ve noter onayı yok. macOS geliştiriciyi doğrulayamazsa yalnızca kaynağa güveniyorsan **Sistem Ayarları → Gizlilik ve Güvenlik → Yine de Aç** seçeneğini kullan. Zararlı yazılım veya hasar uyarısı görürsen uygulamayı açma.

ZIP ve SHA-256 dosyasını İndirilenler’e kaydettikten sonra bütünlüğünü kontrol edebilirsin.

```sh
cd ~/Downloads
shasum -a 256 -c Glint-0.2.1.zip.sha256
```

### Homebrew ile kaynak koddan kurulum

`./install.sh --homebrew` araçları Homebrew başlamadan kontrol eder. Komutu Glint kaynak klasöründe çalıştır. Araçların güncelse doğrudan `brew install --formula aetherixdevtr/tap/glint-source` ile kurup `glint` ile açabilirsin. Cask ayrı bir kurulumdur. İki kopyayı birlikte kurma.

Resmî Formula kurulumunda **Ayarlar → Güncellemeler → Güncelle** ile Glint’i yeniden derleyip açabilirsin. Yerel deneme depoları bu kanala otomatik geçirilmez.

### Kaynak koddan kurulum

Uygulama macOS 14 ve üzerini hedefler. Kaynak koddan kurulum için Swift 6 içeren güncel Apple Command Line Tools yeterli. Araçlar eksikse kurulum betiği Apple’ın onay penceresini açar. Kurulum bitince aynı komutu tekrar çalıştır. SwiftPM ilk derlemede [Zstandard 1.5.7](https://github.com/facebook/zstd/tree/v1.5.7) paketini internetten indirir.

Terminal’de şu komutları çalıştır.

```sh
git clone https://github.com/Aetherixdevtr/Glint.git
cd Glint
./install.sh
```

İstersen [kaynak kodu ZIP olarak indir](https://github.com/Aetherixdevtr/Glint/archive/refs/heads/main.zip). Arşivi aç, çıkardığın klasörde Terminal’i başlat ve `bash install.sh` komutunu çalıştır.

Kurulum betiği `script/build_and_run.sh --stage` ile uygulamayı derler ve yerel olarak imzalar. Aynı konumda Glint varsa kurulum durur. Kurulumdan sonra `~/Applications/Glint.app` dosyasını aç. Ücretli Apple geliştirici hesabı gerekmez. Glint’in simgesi **ekranın üst ortasında** görünür. Dock’ta simge bulunmaz.

## İlk kullanım

Yeni bir Mac’te tüm servis izinleri ve görev bağlantıları kapalı başlar. Ayarlar mevcut macOS hesabına aittir. Aynı hesaba yeniden kurulumda eski ayarlar korunabilir.

1. Çentiğe sağ tıkla ve **Glint Ayarları**’nı aç. Birden çok monitör kullanıyorsan aynı menüden ekran seçebilirsin.
2. **Servisler** sekmesinde yalnızca takip etmek istediğin servisleri aç. İzin açıklamalarını incele. Yeni kurduğun bir uygulama görünmüyorsa **Yeniden tara**’yı kullan.
3. Çentiğe tıkla ve servis logosunu seç. Çubuklar kalan hakkı, yanlarındaki tarihler varsa yenilenme zamanını gösterir. Escape ile paneli kapat.
4. **Görünüm** sekmesinden on efekti önizleyebilir, logo yanına kalan yüzdeyi ekleyebilir ve açılan panel için Liquid Glass’ı seçebilirsin.

Beş saatlik kotanın %72’si, haftalık kotanın %46’sı kaldıysa çentikte **%46** görünür. Çizgi işareti güncel veri alınamadığı anlamına gelir.

| Görünüm | Servisler |
| --- | --- |
| ![Çentik efekti ve logo önizlemesi](docs/images/appearance.png) | ![Kota izinleri ve kaynak seçimi](docs/images/services.png) |

## Hangi servis nasıl çalışıyor?

| Servis | Masaüstü kaynağı | Diğer kaynak | Görev takibi |
| --- | --- | --- | --- |
| ChatGPT | Mac uygulamasıyla gelen uyumlu Codex yardımcısı | İmzalı Codex app-server | Codex |
| Claude | Claude Desktop’ın güncel yerel kota kaydı | Claude Code durum satırı veya isteğe bağlı `Desktop + /usage` (çevrimiçi) | Claude Code |
| Antigravity | Açık masaüstü uygulamasının yerel kota servisi | İmzalı `agy` aracı | Antigravity |
| Grok | Grok Bot’un kaydettiği haftalık kota | İmzalı `agent-host` aracı | Cursor / Grok Build |

Uyumlu bir masaüstü kaynağı varsa ayrıca CLI kurman gerekmez. Hesabına ilgili sağlayıcının uygulamasında giriş yaparsın. Kota bilgisi plana, hesaba ve uygulama sürümüne göre değişebilir. Glint farklı kaynaklardaki yüzdeleri toplamaz.

**Yalnızca Cursor yüklüyse** görevleri izleyebilirsin. Grok kotası için ayrıca okunabilir bir Grok kaynağı gerekir. Claude Desktop ve Grok Bot güncel bir kayıt sağlamıyorsa Glint bunları yenilemeye zorlayamaz.

## Görevler ve bildirimler

| Bildirimler | Görevler |
| --- | --- |
| ![Kota yenilenmesi için örnek bildirim](docs/images/notifications.png) | ![Arka plan görev bağlantıları](docs/images/tasks.png) |

**Görevler → Bağla** ile istediğin ajanı seç. Glint’in ajanın ayarlarına ekleyeceği komutları inceleyip onayla ve yeni bir görev başlat. Bağlantı olmadan çentikteki logo son kullandığın açık servisi izler. Bu tek başına bir görevin çalıştığı anlamına gelmez.

- Ajan çalışırken efekt kendi renginde hızlanır. Başka bir uygulamaya geçsen de görev görünür.
- Onay bekleyen işlem turuncu görünür ve diğer görevlerin önüne geçer.
- Son görev bittiğinde efekt üç saniye boyunca başarıda yeşil, hatada kırmızı olur.

v0.2’de çentik yenilenmeye kalan süreyi de gösterir. Claude Desktop ve Grok Desktop için aynı hesap ve dönem doğrulandığında kalan hak %20’nin altına düşerse isteğe bağlı uyarı alabilirsin.

**Bildirimler** sekmesinde **Kota bildirimleri** anahtarını aç ve macOS bildirim iznini ver. **Test gönder** ile deneyebilirsin. Glint açıkken uygun servisler yaklaşık beş dakikada bir ve bilinen yenilenme zamanlarına yakın kontrol edilir. **Yenilenme bildirimi için sağlayıcıdan yeni veri gelmesi gerekir.** Glint kapalıyken kontrol yapılmaz.

## Gizlilik

Glint’in sunucusu, hesabı veya telemetrisi yoktur. Kota erişimi ve görev komutları için ayrı izin ister. Sağlayıcı araçları kendi sunucularına bağlanabilir. Glint, App Sandbox dışında çalışır. Ekran kaydı ve Erişilebilirlik izni istemez.

Yerel görev yardımcısına özel metin içeren veriler gelebilir. Glint’e yalnızca olay türü ve geçici kimlik özetleri iletilir. İstemler, yanıtlar ve oturum anahtarları kaydedilmez. Tercihler ve onayladığın bağlantı ayarları Mac’inde kalır. [Gizlilik notunu oku](PRIVACY.md).

## Güncelleme ve kaldırma

v0.1.0’dan geçiş elle yapılır. v0.2’de **Ayarlar → Güncellemeler** GitHub’da yeni sürüm arar. Uygulama içinden kurulum için desteklenen konum ve mevcut uygulamaya gömülü bir sürüm açık anahtarı gerekir. ZIP veya Cask kurulumu imzalı ZIP’i doğrulayıp uygulamayı aynı konumda günceller. Kaynak kurulumu imzalı Git etiketini doğruladıktan sonra Mac’inde derler. [Güncelleme doğrulaması ve paketleme](docs/packaging.md).

Glint’i taşımadan veya kaldırmadan önce **Görevler → … → Bağlantıyı kaldır** ile görev komutlarını kaldır. Claude Code durum satırını bağladıysan **Servisler → Claude Code bağlantısı** üzerinden onu da kaldır. Glint’ten çıkıp `/Applications` veya `~/Applications` içindeki uygulamayı yeni konumuna ya da Çöp Sepeti’ne taşı. Cask ile kurduysan uygulamayı ve Homebrew kurulum kaydını `brew uninstall --cask aetherixdevtr/tap/glint` ile kaldır. Uygulamayı taşıdıysan ajanları yeniden bağla.

[MIT lisansı](LICENSE) · [Bağlantı sorunlarını giderme](docs/integrations.md#diagnostics)
