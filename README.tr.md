![Glint çentiğinde örnek ChatGPT kotaları ve yenilenme saatleri](docs/images/glint.png)

[English](README.md) · [Kurulum](#kurulum) · [Gizlilik](PRIVACY.md) · [Ayrıntılı bağlantı rehberi (İngilizce)](docs/integrations.md)

# Glint

Glint, Mac ekranının üst kenarında yapay zekâ servislerinin **kalan kullanım hakkını, yenilenme saatlerini ve arka plandaki görevleri** gösterir. Fiziksel çentiği olmayan Mac’lerde ve harici ekranlarda da çalışır.

> v0.2 geliştirme aşamasında. Aşağıdaki DMG v0.1.0 içindir. Yeni sürüm için [yerel derleme ve Homebrew planına](docs/packaging.md) bak.

**[Mac için Glint 0.1.0 indir](https://github.com/Aetherixdevtr/Glint/releases/download/v0.1.0/Glint-0.1.0-community.dmg)** · [SHA-256](https://github.com/Aetherixdevtr/Glint/releases/download/v0.1.0/Glint-0.1.0-community.dmg.sha256) · [Sürüm notları](https://github.com/Aetherixdevtr/Glint/releases/tag/v0.1.0)

macOS 14 ve üzeri · Apple Silicon ve Intel · Türkçe arayüz · Görsellerde örnek veriler kullanıldı.

## Kurulum

1. Yukarıdaki DMG dosyasını indir. Xcode, Apple Developer üyeliği veya Homebrew gerekmez.
2. DMG’yi aç, **Glint** simgesini **Uygulamalar** klasörüne sürükle ve disk imajını çıkar.
3. Glint’i **Uygulamalar** klasöründen aç. Çentik ekranın üst ortasında görünür. Dock’ta simge bulunmaz.

> **İlk açılış** · Bu sürüm yerel olarak imzalandı. Developer ID imzası ve Apple noter onayı yok. macOS yalnızca geliştiriciyi doğrulayamadığı için açılışı engellerse ve kaynağa güveniyorsan Apple’ın [Sistem Ayarları → Gizlilik ve Güvenlik → Yine de Aç](https://support.apple.com/tr-tr/102445) adımlarını izleyebilirsin. Zararlı yazılım veya hasarlı dosya uyarısı alırsan uygulamayı açma.

<details>
<summary>İndirdiğin dosyayı doğrulama</summary>

DMG ve SHA-256 dosyalarını İndirilenler klasörüne kaydet. Terminal’de aşağıdaki komutları çalıştır. Dosya yayımlanan sağlama toplamıyla eşleştiğinde <code>OK</code> görürsün.

```sh
cd ~/Downloads
shasum -a 256 -c Glint-0.1.0-community.dmg.sha256
```

</details>

### Kaynak koddan kurulum

Uygulama macOS 14 ve üzerini hedefler. Derleme için **Xcode 26 veya daha yeni bir sürümü çalıştırabilen bir Mac** gerekir. Tam Xcode kurulumunu etkin geliştirici dizini olarak seç ve ilk açılıştaki kurulumu tamamla. SwiftPM ilk derlemede [Zstandard 1.5.7](https://github.com/facebook/zstd/tree/v1.5.7) paketini internetten indirir.

Terminal’de şu komutları çalıştır.

```sh
git clone https://github.com/Aetherixdevtr/Glint.git
cd Glint
./install.sh
```

İstersen [kaynak kodu ZIP olarak indir](https://github.com/Aetherixdevtr/Glint/archive/refs/heads/main.zip). Arşivi aç, çıkardığın klasörde Terminal’i başlat ve `bash install.sh` komutunu çalıştır.

Betik uygulamayı derler ve yerel olarak imzalar. Kurulumdan sonra `~/Applications/Glint.app` dosyasını aç. Ücretli Apple geliştirici hesabı gerekmez. Glint’in simgesi **ekranın üst ortasında** görünür. Dock’ta simge bulunmaz. Aynı konumda Glint varsa kurulum durur.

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
| Claude | Claude Desktop’ın güncel yerel kota kaydı | Claude Code durum satırı | Claude Code |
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

**Bildirimler** sekmesinde **Kota bildirimleri** anahtarını aç ve macOS bildirim iznini ver. **Test gönder** ile deneyebilirsin. Glint açıkken uygun servisler yaklaşık beş dakikada bir ve bilinen yenilenme zamanlarına yakın kontrol edilir. **Yenilenme bildirimi için sağlayıcıdan yeni veri gelmesi gerekir.** Glint kapalıyken kontrol yapılmaz.

## Gizlilik

Glint’in sunucusu, hesabı veya telemetrisi yoktur. Kota erişimi ve görev komutları için ayrı izin ister. Sağlayıcı araçları kendi sunucularına bağlanabilir. Glint, App Sandbox dışında çalışır. Ekran kaydı ve Erişilebilirlik izni istemez.

Yerel görev yardımcısına özel metin içeren veriler gelebilir. Glint’e yalnızca olay türü ve geçici kimlik özetleri iletilir. İstemler, yanıtlar ve oturum anahtarları kaydedilmez. Tercihler ve onayladığın bağlantı ayarları Mac’inde kalır. [Gizlilik notunu oku](PRIVACY.md).

## Güncelleme ve kaldırma

1. Uygulamayı taşımadan önce **Görevler → … → Bağlantıyı kaldır** ile görev komutlarını kaldır. Claude Code durum satırını bağladıysan **Servisler → Claude Code bağlantısı** üzerinden onu da kaldır.
2. Ayarların sağ üstündeki güç düğmesiyle Glint’ten çık. Glint’i Çöp Sepeti’ne taşı. DMG kurulumunda `/Applications`, kaynak koddan kurulumda `~/Applications` klasörüne bak. Eski komutu kullanmaya devam eden ajan oturumlarını yeniden başlat.
3. DMG ile kurduysan yeni sürümü indirip kurulum adımlarını tekrarla. Kaynak koddan kurduysan proje klasöründe `git pull --ff-only` çalıştır veya güncel ZIP’i indirip aç. Kurulum komutunu tekrarla ve görev bağlantılarını yeniden kur.

[MIT lisansı](LICENSE) · [Bağlantı sorunlarını giderme](docs/integrations.md#diagnostics)
