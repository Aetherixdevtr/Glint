# Glint gizlilik notu

Bu metin yerel macOS sürümünün davranışını açıklar.

## İzin ve kullanım

Glint desteklenen uygulamaların ve komut satırı araçlarının bu Mac’te kurulu olup olmadığını kontrol eder. Servis bağlantıları başlangıçta kapalıdır. Çentiğe tıklayıp Servisler bölümünden her bağlantıya ayrı ayrı izin verebilirsin. Yalnızca uygulama algılamaya izin verdiysen kota okumak için ayrıca “Kota izni” seçeneğini kullanabilirsin.

En az bir servis açıksa Glint, ön plandaki uygulama kimliğini açık servislerle karşılaştırır. Pencere başlıklarını, ekran içeriğini veya yazdıklarını kaydetmez. Panel dışındaki bir tıklama paneli kapatır. Tıklama geçmişi tutulmaz.

## Veri akışı

- Glint hesabı, uzak Glint sunucusu, reklam veya kullanım analitiği yoktur.
- Codex, Antigravity CLI ve Grok CLI için Glint, yayıncısını ve imzasını doğruladığı yerel aracı çalıştırır. Bu araç Mac’teki mevcut hesabınla sağlayıcının sunucusuna bağlanabilir. Sağlayıcının ağ, oturum ve günlük politikaları ayrıca geçerlidir. Masaüstü uygulamasında farklı bir hesap açık olabilir.
- Grok için Servisler → Grok → Kaynak bölümünden Otomatik, Yalnızca CLI veya Yalnızca Desktop seçilir. Eski izin yalnızca CLI’ı kapsar. Otomatik mod önce imzalı agent-host aracına sorar. Kota alınamazsa Grok Bot’un bu Mac’teki haftalık kota kaydını dener. Glint oturum açma işlemi başlatmaz.
- Grok Desktop izniyle Glint yerel kayıt adlarını kontrol eder ve yalnızca haftalık kotaya ait tek bir eşleşme varsa o dosyayı açar. Sohbetlere, çerezlere veya Anahtar Zinciri’ne erişmez. Bu okuma ağ isteği yapmaz. Hesap ve ekip değişikliklerini ayırt etmek için yalnızca o çalıştırmada geçerli bir özet bellekte tutulur. Birden fazla kayıt varsa aralarından seçim yapılmaz. Tek kayıt daha önce açık olan hesaba ait olabilir. Kaynak değiştiğinde bildirim geçmişi temizlenir.
- Antigravity için Servisler → Kaynak bölümünden Otomatik, Yalnızca Desktop veya Yalnızca CLI seçilir. Önceki izin sadece CLI için geçerlidir. Otomatik mod önce Desktop’ı, kota alınamazsa kurulu ve imzalı `agy` aracını dener. İki kaynak farklı Google hesaplarına bağlı olabilir. Kaynak değişince bildirim geçmişi sıfırlanır.
- **Desktop + /usage** ayrıca onay gerektirir. Güncel yerel kayıt veya durum satırı ölçümü yoksa Glint, imzalı Claude Code ile en sık beş dakikada bir `/usage` çalıştırır. Claude Code kendi oturumuyla Anthropic’e bağlanır. Bu hesap Desktop hesabından farklı olabilir. Glint komutu boş bir geçici klasörde, araçları ve kancaları kapatarak çalıştırır. Çıktıdan yalnızca oturum ve haftalık kota oranları ile yenilenme zamanlarını bellekte tutar. Kaynağı değiştirerek çevrimiçi sorguyu kapatabilirsin.
- Desktop izniyle Glint, Antigravity’nin kullanıcıya özel yerel bağlantı kaydını okur. Google imzasını ve bildirilen bağlantının o işleme ait olduğunu doğrular. Geçici bağlantı anahtarını yalnızca aynı Mac’teki kota servisine iletir. Yönlendirme izlemez. Anahtarı, ham yanıtı veya hesap bilgilerini kaydetmez. Google oturum çerezlerini ve sohbetleri okumaz.
- Claude için Servisler → Kaynak bölümünde Otomatik, Yalnızca Desktop, Yalnızca Claude Code veya Desktop + /usage seçilir. Otomatik mod önce güncel masaüstü kaydına bakar, yoksa güncel Claude Code ölçümünü gösterir. Mevcut tek kaynak izinleri korunur. Kaynak değişince önceki kota ve bildirim geçmişi temizlenir.
- Desktop izniyle Glint, Claude uygulamasının yerel önbelleğindeki yakın tarihli kayıtların dosya bilgilerini ve başlıklarını kontrol eder. Önce `Cache.noindex/Cache_Data`, bu klasör yoksa `Cache/Cache_Data` kullanılır. Yalnızca Claude’un kullanım adresiyle eşleşen yanıtı işler. Adresteki sorgu parametrelerini saklamaz. Kayıt zamanı, kalan yüzdeler, yenilenme zamanları ve çalışma alanlarını ayırmak için yalnızca o çalıştırmada geçerli bir sayısal özet bellekte tutulur. Glint hesap kimliğini kaydetmez, oturum çerezi veya Anahtar Zinciri okumaz, bu işlem için ağ isteği yapmaz. Claude’un kendi önbelleğine yazmaz. Birden fazla güncel çalışma alanı varsa kota göstermez. Hesap değişince önceki hesabın tek kaydı en fazla 15 dakika görünebilir.
- Glint kota dosyasını ve yeni kayıtları fark etmek için dizin değişikliklerini izler. Kayıt tarihini doğrulayamadığında ölçümü güncel saymaz. Bu izleme Desktop izniyle sınırlıdır. Aynı çalışma alanının kaydı geçici olarak boşalırsa son ölçümün geçerlilik süresi uzatılmaz.
- Claude Code için isteğe bağlı durum satırı bağlantısı vardır. Claude Code, durum satırına proje ve oturum bilgileri de gönderebilir. Glint’in yardımcısı yalnızca kota yüzdelerini ve yenilenme zamanlarını ayırır. Sohbet dosyasını açmaz. Yalnızca Glint açıkken ve izin varken kullanıcıya özel yerel kanal üzerinden kota iletir. Kanal aynı macOS hesabıyla çalışan uygulamaları birbirinden yalıtmaz.
- ChatGPT ve Codex aynı grupta Codex verisini, Cursor ve Grok aynı grupta Grok verisini gösterir. Grup izni iki uygulamanın algılanmasını ve seçilen kaynaktan kota okunmasını kapsar. Ortak kullanım planına ve hangi hesapla oturum açtığına bağlıdır.
- Kullanım sayfası bağlantıları yalnızca tıkladığında varsayılan tarayıcıda açılır. Glint tarayıcıdaki çerezleri, oturumu veya sayfa içeriğini okumaz. Claude panelindeki masaüstü kısayolu yalnızca Claude uygulamasını açar.
- Görevler ayrı bir izinle bağlanır. Bağlı görev yoksa son odaklanan servis görünür. Ekran görüntüsü alınmaz.

## Görevler ve isteğe bağlı ayar değişiklikleri

Görevler → Bağla, seçilen uygulamanın kullanıcı ayarına Glint’in yerel komutlarını ekler. Codex, Claude Code, Cursor ve Antigravity ayrı ayrı seçilir. Komutlar yalnızca kullanıcı onayıyla eklenir. Claude Code durum satırı için Servisler bölümünde ayrı bir bağlantı vardır. Bu işlem mevcut bir durum satırının üzerine yazmaz.

Bağlama ve kaldırma sırasında Glint seçili JSON ayar dosyasını bellekte işler, ilgili komutları düzenler ve dosyayı yeniden yazar. JSON biçimi değişebilir. Dosya içeriği günlüğe veya bir sunucuya gönderilmez. Yollar ve olay listesi [bağlantı rehberinde](docs/integrations.md#background-tasks) yer alır.

Görevler açıldığında, Glint’e döndüğünde veya Kontrol et seçildiğinde Glint izinli bağlantıların ayar dosyalarındaki kendi komutlarını kontrol eder. Bu kontrol dosyaları değiştirmez. Codex için Glint imzalı yerel araçtan komut listesini ve onay durumunu ister. Liste bellekte incelenir ve saklanmaz. Yalnızca “Bağla ve izin ver” seçildiğinde Glint, ekranda gösterilen sekiz olay için kendi yeni komutlarını Codex’in yerel aracıyla topluca onaylar. Codex onayları ayar dosyasında saklar. Değiştirilmiş veya kapatılmış komutlar için otomatik onay verilmez. Bağlantı kaldırıldığında Glint komutları silinir. Codex’in daha önce kaydettiği onay bilgileri kalabilir. Antigravity, glint-activity grubunu varsayılan olarak etkin yükler. Kontrol için yapay zekâya mesaj gönderilmez. Bağlandı yazısı, bu çalıştırmada görev sinyali alındığını gösterir.

Uygulama olay komutuna istem, araç girdisi, çıktı, çalışma dizini ve oturum kimliği de gönderebilir. Kısa süre çalışan yardımcı bu girdiyi bellekte işler. Glint istemleri, yanıtları ve araç çıktılarını kaydetmez veya paylaşmaz. Ana uygulamaya yalnızca olay türü, sağlayıcı ve geçici anahtarla özetlenen kimlikler ulaşır. Aynı macOS kullanıcısına ait süreçler birbirinden tam yalıtılmış değildir. Olaylar kota veya izin kararı vermez. Bir saat yeni olay gelmezse görev silinir. Bitiş ve hata durumu üç saniye sürer.

Servisi kapatınca görev izni ve ilgili bellekteki durum kalkar. Komutların sağlayıcı tarafından çalıştırılmasını durdurmak için Glint’i taşımadan veya silmeden önce Görevler → … → Bağlantıyı kaldır seçilmelidir. İzin kapalıysa yardımcı görev verilerini işlemez.

## Saklama ve kapatma

Glint tercihlerini ve servis izinlerini macOS ayarlarında tutar. Kota ve geçiş geçmişi bellektedir. Servisi kapatmak o servisin sorgusunu durdurur ve Glint’teki kota geçmişini temizler. Canlı ölçümler en geç 15 dakika sonra geçerliliğini yitirir. Antigravity ve Grok panelleri, yenilenme saati bilinen son ölçümü o saate kadar zamanıyla gösterebilir. Eski ölçümler çentik yüzdesi veya yeni bildirim üretmez. Önceki sürümlerden kalmış olabilecek `~/Library/Application Support/Glint/claude.json` dosyası okunmaz, üzerine yazılmaz ve otomatik silinmez.

Test bildirimi yalnızca örnek bir yüzde içerir ve kotanı değiştirmez. Bildirim izni kapalıysa test isteği sekme açık kaldığı sürece bellekte bekler. İsteğe bağlı bildirimler servis adını, dönemi ve kalan kotayı gösterebilir. macOS teslim edilen bildirimleri kendi ayarlarına göre saklayabilir. Bildirimleri Glint’te kapatabilir, önizlemeleri macOS Bildirimler ayarlarından gizleyebilirsin.

Durum satırı bağlantısını Servisler → Claude Code bağlantısı → Bağlantıyı kaldır ile silebilirsin. Kendi betiğine elle eklediysen yalnızca eklediğin Glint çağrısını kaldır. Glint’teki izni kapatmak Claude Code’un kendi ayarını değiştirmez.

## v0.2 güncelleme denetimi

Ayarlar → Güncellemeler bölümünden elle veya isteğe bağlı günlük denetim başlatılabilir. Glint, GitHub’ın herkese açık sürüm API’sine bağlanır. GitHub bağlantının IP adresini ve standart istek bilgilerini görebilir. Glint kota verisi, ajan olayları veya kullanıcı dosyaları göndermez. Son denetim zamanı ve otomatik denetim tercihi bu Mac’te saklanır.

Güncelleme kurulumu kullanıcı onayı gerektirir. ZIP veya Homebrew Cask kurulumunda Glint, GitHub’dan yeni ZIP arşivini ve `.zip.sig` imzasını geçici dizine indirir. Arşivi açmadan önce imzayı kurulu uygulamadaki açık anahtarla doğrular. Kaynak kurulumunda Glint, geçici bir Git kopyasında imzalı sürüm etiketini doğrulayıp yerel derleme yapar. SwiftPM derleme bağımlılıklarını kendi kaynaklarından indirebilir. Glint’in güncelleme işlevi ajan ayar dosyalarını düzenlemez. Homebrew Formula güncellemesi onaylandığında Glint, GitHub’daki ilgili paket deposunu ve imzalı kaynak sürümünü kontrol eder. Homebrew yalnızca Glint için yükseltme komutu alır ve derleme için gereken dosyaları indirebilir. İlk Cask kurulumu sırasında Homebrew kendi indirme isteklerini yapabilir. [Paketleme ve imza ayrıntıları](docs/packaging.md).
