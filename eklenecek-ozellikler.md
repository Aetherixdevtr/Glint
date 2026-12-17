# Glint’e eklenecek özellikler

[Sürüm yol haritası](docs/surum-plani.md)

## 1. Pencere ve masaüstü yönetimi

### Pencere yerleşimi

- [ ] **Rectangle benzeri pencere yerleştirme** — Klavye kısayollarıyla pencereyi ekranın yarısına veya çeyreğine yerleştir.
- [ ] **Sürükleyerek ekranı bölme** — Pencereyi ekranın kenarına veya köşesine sürükle, yerleşimi önizle ve bıraktığında uygula.
- [ ] **Özel ekran bölme şablonları** — Ekranı istediğin oranlarda böl ve şablonu tekrar kullanmak üzere kaydet. Örneğin solda üçte iki, sağda üçte bir alan ayır.
- [ ] **Pencere düzenini kaydetme ve geri yükleme** — Hangi pencerenin hangi ekranda, hangi konumda ve boyutta olduğunu kaydet. Daha sonra aynı düzeni geri getir.

### Pencereler arasında geçiş

- [ ] **Windows tarzı Alt+Tab** — Aynı uygulamanın farklı pencerelerini ayrı önizlemeler halinde gör ve istediğin pencereye geç.
- [ ] **Windows tarzı görev çubuğu** — Açık pencereleri görev çubuğunda gör, aralarında geçiş yap ve pencereleri küçültüp geri getir.
- [ ] **Dock üzerinde pencere önizlemeleri** — İmleci Dock’taki uygulama simgesinin üzerine getirerek açık pencerelerini gör ve birini seç.

### Birden fazla monitör

- [ ] **Monitörler arasında pencere taşıma** — Bir kısayolla etkin pencereyi diğer ekrana gönder. Örneğin MacBook’ta açık olan Safari penceresini harici monitöre taşı. Diğer pencereler yerinde kalsın.
- [ ] **Monitör bağlandığında otomatik yerleşim** — Glint, tanıdığı monitör bağlandığında o ekran için seçtiğin kayıtlı düzeni otomatik uygulasın. Örneğin masandaki monitörü bağladığında Xcode ve Safari harici ekranda yan yana, Terminal ise MacBook ekranında açılsın.

### Masaüstü ve uygulama davranışları

- [ ] **Sağ alt köşeden masaüstünü gösterme** — Ekranın sağ alt köşesine tıklayarak masaüstünü göster, tekrar tıklayarak pencereleri geri getir.
- [ ] **Masaüstü simgelerini tek tıkla gizleme** — Dosyaları taşımadan veya silmeden masaüstündeki simgeleri gizle ve tekrar göster.
- [ ] **Kırmızı kapatma düğmesiyle uygulamadan çıkma** — Kırmızı düğmeye tıklandığında uygulamayı tamamen kapat. Kaydedilmemiş değişiklikler için uygulamanın kendi uyarılarını koru.

## 2. Pano ve kopyalama araçları

- [ ] **Pano geçmişi** — Daha önce kopyaladığın öğeleri gör ve istediğin öğeyi yeniden kullan.
- [ ] **Pano geçmişinde arama** — Bir kelime veya metin parçası yazarak geçmişteki öğeleri bul.
- [ ] **Çentikten sürükleyip bırakma** — Çentiği aç, pano geçmişinden bir öğe seç ve destekleyen uygulamaya sürükleyip bırak.

## 3. Akıllı çentik

### Dosyalar ve paylaşım

- [ ] **Dosya rafı** — Dosyaları geçici olarak çentiğe bırak, başka bir uygulamaya geç ve dosyaları raftan sürükleyerek al.
- [ ] **AirDrop** — Dosyayı çentiğe sürükle, AirDrop’u seç ve paylaşacağın cihazı belirle.
- [ ] **Hızlı sıkıştırma** — Birden fazla dosyayı çentiğe bırak ve tek bir ZIP arşivi olarak al.
- [ ] **Ekran görüntüsü** — Yeni ekran görüntüsünü çentikte önizle ve doğrudan istediğin uygulamaya sürükle.
- [ ] **İndirme takibi** — İndirmelerin ilerlemesini izle ve tamamlanan dosyalara çentikten eriş.

### Medya ve cihazlar

- [ ] **Müzik kontrolü** — Albüm kapağını gör, ses düzeyini ayarla, oynatmayı duraklat veya sürdür ve parçalar arasında geçiş yap.
- [ ] **Şarj animasyonu** — Güç adaptörü bağlandığında pil seviyesini ve şarj durumunu kısa bir animasyonla göster.
- [ ] **Bluetooth bağlantıları** — AirPods gibi cihazların bağlantı durumunu ve sundukları pil seviyelerini göster.

### Görevler ve zaman yönetimi

- [ ] **AI görevleri** — Çalışan ajanları, izin taleplerini ve tamamlanan görevleri çentikten takip et.
- [ ] **Hızlı not** — Çentiği açıp doğrudan not yaz.
- [ ] **Canlı sayaç** — Çentikten kronometre, geri sayım veya Pomodoro başlat ve süreyi takip et.

### İçeriğe göre işlemler

- [ ] **Bağlama duyarlı çentik** — Çentiğe sürüklenen içeriğin türünü algıla ve ilgili işlemleri göster. İşlemi kullanıcı seçtiğinde başlat.

| İçerik | Çentikte sunulan işlemler |
| --- | --- |
| Görsel | Biçimi dönüştür, sıkıştır, metni çıkar |
| Dosya | Rafa bırak, paylaş, ZIP oluştur |
| Metin | Kopyala, çevir, not oluştur |
| Bağlantı | Aç, QR kodu oluştur, kaydet |

## 4. Yapay zekâ yönetimi

### Mevcut özellikler ve genişletilecek kapsam

- [ ] **Tüm AI servislerinin kullanım limitleri** — Codex, Antigravity ve Grok için gerçek kota verisi doğrulandı. Claude bağlantılarının doğrulamasını tamamla ve kota verisi sunan diğer servislere kapsamı genişlet. Alınamayan veriyi sıfır gösterme.
- [ ] **Günlük, haftalık ve oturum bazlı kotalar** — Günlük, haftalık ve beş saatlik dönemler kodda tanımlı. Servisin sunduğu oturum kotasını ayrıca göster. Sabit süreli bir dönemi otomatik olarak oturum sayma.
- [x] **Kota yenilenme geri sayımı** — Panelde mevcut yenilenme tarihinin ve saatinin yanında kalan süreyi göster.
- [x] **Kota azaldığında bildirim** — Claude Desktop ve Grok Desktop’ta doğrulanan hesap için %20 altına ilk geçişte haber ver.
- [ ] **Kota yenilendiğinde bildirim** — Bildirim kodu ve ayarı mevcut. Gerçek yenilenme olayının macOS Bildirim Merkezi’ne teslimini uçtan uca doğrula.

### Yeni özellikler

- [ ] **Kullanım geçmişi ve istatistikleri** — Servis, hesap ve dönem bazında kota değişimini göster. İstem ve yanıt içeriklerini kaydetme.
- [ ] **AI abonelik ve maliyet takibi** — Abonelik ücretlerini ve kullanıma bağlı harcamaları ayrı göster.
- [ ] **Servis kesintilerini izleme** — Sağlayıcının duyurduğu kesintileri yerel bağlantı sorunlarından ayır.
- [ ] **Tahmini kota tükenme zamanı** — Yeterli ölçüm varsa kullanım hızına göre kalan sürenin tahminini göster. Tahmini, servisin bildirdiği yenilenme zamanından ayrı tut.

## 5. Dosya ve Finder araçları

- [ ] **Sağ tıkla yeni dosya oluşturma** — Finder’da sağ tık menüsünden TXT, JSON veya MD gibi bir dosya türü seç ve bulunduğun klasörde yeni bir dosya oluştur.
- [ ] **Sağ tıkla Terminal’de açma** — Finder’da bir klasöre sağ tıkla ve Terminal’i doğrudan o klasörde aç.

## 6. Sistem ve donanım araçları

- [ ] **CPU, GPU ve RAM takibi** — İşlemci, grafik işlemci ve bellek kullanımını birlikte izle.
- [ ] **İşlemci sıcaklığı ve fan hızı** — Desteklenen Mac’lerde işlemci sıcaklığını ve varsa fanların dakika başına devir sayısını gör.
- [ ] **Uyku modunu engelleme** — Uzun süren işlemler sırasında Mac’in otomatik olarak uykuya geçmesini önle.
- [ ] **Harici monitör parlaklık ve ses kontrolü** — Uyumlu harici monitörlerin parlaklığını ve ses düzeyini Glint üzerinden ayarla.
- [ ] **Disk kullanımını görselleştirme** — Dosya ve klasörlerin kapladığı alanı grafik üzerinde karşılaştır.

## 7. Masaüstü widget’ları

- [ ] **AI kullanım limitleri ve yenilenme süreleri** — Bağlı servislerin kalan kotalarını ve yenilenmeye ne kadar süre kaldığını masaüstünde gör.
- [ ] **Aktif AI görevleri** — Hangi ajanların çalıştığını ve hangilerinin izin beklediğini masaüstünden takip et.
