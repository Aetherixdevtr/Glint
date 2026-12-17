# Glint · macOS sürüm yol haritası

18 Aralık 2026 · Plan · [Özelliklerin tam açıklamaları](../eklenecek-ozellikler.md)

Her satır, önceki sürümün üzerine kurulabilen bağımsız bir kullanıcı sürümüdür. Numaralar önerilen sırayı gösterir. Tarihler ve deneysel işlerin kapsamı doğrulama sonuçlarına göre belirlenir. v0.1.0 mevcut başlangıç noktasıdır. Aşağıdaki maddeler tamamlanmış sayılmaz.

| Sürüm | Kullanıcıya gelen yenilik | Listedeki madde |
|---|---|---:|
| v0.2 | Uygulamadan güncelleme, kota geri sayımı ve uyarılar | 3 |
| v0.3 | Çentikte dosya taşıma, paylaşma ve arşivleme | 4 |
| v0.4 | Aranabilir pano ve ekran görüntülerini taşıma | 4 |
| v0.5 | Klavyeyle ve sürükleyerek pencere yerleştirme | 5 |
| v0.6 | Kayıtlı düzenler, çoklu ekran ve pencere değiştirme | 3 |
| v0.7 | AI merkezi, görev durumu ve masaüstü widget’ları | 5 |
| v0.8 | Kullanım geçmişi, maliyetler ve tahminler | 4 |
| v0.9 | Çentikte notlar, sayaç, medya ve cihaz durumu | 6 |
| v0.10 | Finder işlemleri ve disk haritası | 3 |
| v0.11 | Sistem izleme, güç ve ekran kontrolleri | 4 |
| v0.12 | Görev çubuğu, Dock ve masaüstü davranışları | 4 |

Toplam 45 madde. Buna mevcut işlevlerin genişletilmesi ve doğrulanması da dahil. Güncelleyici ve ortak altyapı ayrıca planlandı. Atlanan kategoriler, sanal ofis ve tasarım görsellerindeki örnek içerikler kapsama eklenmedi.

## v0.2.0 · İlk teslim sırası

**Kullanıcı deneyimi.** Çentikte kalan yüzdeye ek olarak yenilenmeye kalan süre görünür. Düşük kota uyarısı isteğe bağlıdır. Ayarlar → Güncellemeler bölümünde mevcut sürüm, “Güncellemeleri denetle”, sürüm notları, “Şimdi güncelle” ve “Daha sonra” bulunur. Otomatik denetim ayrı tercihtir. İnternet yokken uygulama çalışır.

1. **Önce geçişi güvenceye al.** v0.1.0 kaynak durumunu, dağıtılan DMG özetini ve sürüm numarasını eşleştir. Aynı Mac’te Release testlerini ve kaynak ölçümlerini kaydet. Eski kurulumun kopyasıyla dene. Kullanıcının canlı kurulumuna ve ajan ayarlarına dokunma.
2. **İlk teknik iş güncelleyici.** Ayrı bir güncelleme bileşeni kur. Developer ID ve noter onayı imkanını ilk aşamada doğrula. SwiftPM ile sürümü sabitlenmiş Sparkle 2 kullan. Araştırma tarihinde 2.11.0 kararlı sürümdü. Entegrasyonda güvenlik duyurularını yeniden kontrol et. Güncelleme bileşeni kota, çentik ve ajan verilerine erişmesin.
3. **Paketlemeyi uyumlu hale getir.** Mevcut dağıtım kimliği `com.cetinhasan.Glint.macOS`, minimum macOS 14 ve artan `CFBundleVersion` korunsun. Mevcut yapı numarası 2. `script/package_dmg.sh` sabit dosya listesi bekliyor ve sembolik bağları reddediyor. Framework, yardımcılar ve beklenen paket içi bağlantılar için doğrulamayı dar kapsamda genişlet. Paket dışına çıkan bağlantıları reddet. İç bileşenlerin imzasını doğrula, uygulamayı ve DMG’yi imzala, noter onayını ve Gatekeeper sonucunu kontrol et.
4. **Güvenli yayın zinciri.** Test ve kararlı sürümler ayrı HTTPS akışları kullansın. Son DMG’yi EdDSA ile imzala, GitHub Releases’a yükle, geri indirip doğrula, ardından imzalı Sparkle sürüm listesini (appcast) sabit adreste en son yayımla. Özel anahtarlar depoya veya loglara girmesin. `SUVerifyUpdateBeforeExtraction`, `SURequireSignedFeed` ve `SURequireFeedBundleIdentifier` açık, `SUAllowsPackageUpdates` kapalı olsun. İlk aşamada tam DMG kullan.
5. **Sadece gerekli kodu ayır.** Mevcut GlintCore testlerini koru. Services içindeki kota olaylarını bildirim tesliminden ayır. Çentik ve ayarlar aynı ölçümü kullansın. Geri sayım için sağlayıcıya tekrar istek atma. Ayarlarda küçük bir güncelleme ekranı ekle. Büyük arayüz değişimini bu sürüme bağlama.
6. **Yayımdan önce yükseltme provası.** v0.1.0 Community sürümünde güncelleyici yok. v0.2.0 için kullanıcı bir kez elle geçecek. Aynı konuma kurulum ile uygulama yolunun değiştiği durumu ayrı dene. Tercihleri, görev komutlarını, Claude durum satırını ve macOS izinlerini kontrol et. Yeniden izin veya bağlantı gerekiyorsa sürüm notlarında açıkla. Eski ayarları sessizce değiştirme. Ardından ayrı test akışında v0.2.0 → daha yüksek yapı numaralı v0.2.1 test paketi geçişini düğmeyle tamamla. Ara sürümü herkese yayımlamak gerekmez.
7. **Hata provası.** Yanlış uygulama kimliği, eski sürüm, bozuk imza, değiştirilmiş paket, yarıda kesilen indirme, yetersiz disk, erteleme ve çevrimdışı açılışı dene. Hatalı paket kurulmasın. Geçerli kurulum tekrar açılsın. İmza veya noter onayı eksikse dış dağıtımı durdur, yerel testlere devam et.

Kaynaklar — [Mevcut paketleme](packaging.md) · [Sparkle kurulumu](https://sparkle-project.org/documentation/) · [Güvenlik ayarları](https://sparkle-project.org/documentation/customization/) · [Duyurular](https://github.com/sparkle-project/Sparkle/security/advisories) · [Apple dağıtım rehberi](https://developer.apple.com/macos/distribution/)

## Sürüm kapsamı ve kabul senaryoları

Madde adları özellik listesindeki adlarla eşleşir. Her sürüm aşağıdaki özel senaryoya ek olarak ortak yayın kontrollerinden geçer.

### v0.2 · Kota bildirimleri

- [ ] Kota yenilenme geri sayımı
- [ ] Kota azaldığında bildirim
- [ ] Kota yenilendiğinde bildirim

**Kabul senaryosu** — Örnek eşik %20. Aynı hesap ve dönemde eşik altına ilk geçişte tek bildirim gönder. Eski ölçüm, hesap değişimi ve yinelenen olay yanlış uyarı üretmesin. Uyku sonrası geri sayımı düzelt. Yenilenme bildirimini gerçek Bildirim Merkezi’nde doğrula.

### v0.3 · Dosya rafı ve bağlama duyarlı çentik

- [ ] Dosya rafı
- [ ] AirDrop
- [ ] Hızlı sıkıştırma
- [ ] Bağlama duyarlı çentik

**Kabul senaryosu** — Dosyayı bırakıp başka uygulamaya taşı, birden çok dosyayı ZIP yap, AirDrop paylaşımını iptal et. Orijinaller değişmesin. Görsel, metin, bağlantı ve dosyaya göre seçenekleri ayrı doğrula. Özellik listesindeki alt işlemleri tek tek izle. Bir alt işlem eksikse bağlama duyarlı çentiği kısmi bırak.

### v0.4 · Pano ve ekran görüntüleri

- [ ] Pano geçmişi
- [ ] Pano geçmişinde arama
- [ ] Çentikten sürükleyip bırakma
- [ ] Ekran görüntüsü

**Kabul senaryosu** — Açık izinle kaydet, Türkçe arama yap ve çentikten bırak. Gizli işaretli içerikleri dışla. İlk sürümde sınırlı bellek geçmişi önerilir. Kaydı kapatınca izleme ve geçici içerik temizlensin. Ekran görüntüsünün izinli kaynağını belgeleyip test et.

### v0.5 · Pencere yerleşimi

- [ ] Rectangle benzeri pencere yerleştirme
- [ ] Sürükleyerek ekranı bölme
- [ ] Özel ekran bölme şablonları
- [ ] Monitörler arasında pencere taşıma
- [ ] Sağ alt köşeden masaüstünü gösterme

**Kabul senaryosu** — Erişilebilirlik iznini yalnızca bu işlev açılınca iste. Kısayol, sürükleme ve özel bölme oranlarını farklı ölçeklerde dene. Ekran değiştirip masaüstünü göster ve geri dön. İzin reddi diğer modülleri etkilemesin.

### v0.6 · Düzenleri geri çağırma ve Alt+Tab

- [ ] Pencere düzenini kaydetme ve geri yükleme
- [ ] Monitör bağlandığında otomatik yerleşim
- [ ] Windows tarzı Alt+Tab

**Kabul senaryosu** — Aynı uygulamanın iki penceresini ayır. Harici ekranı çıkarıp tak. Kaybolan pencereyi yanlış eşleştirme. Önizleme izni yoksa simgeyle geçiş sun. Pencere görüntülerini diske yazma.

### v0.7 · AI merkezi ve widget’lar

- [ ] AI görevleri
- [ ] Tüm AI servislerinin kullanım limitleri
- [ ] Günlük, haftalık ve oturum bazlı kotalar
- [ ] AI kullanım limitleri ve yenilenme süreleri
- [ ] Aktif AI görevleri

**Kabul senaryosu** — Mevcut görev olaylarını ve sağlayıcı bağlantılarını yeniden kullan. Servis ve dönem destek tablosu yayımla. Eşzamanlı görevleri ve hesap ayrımını doğrula. Widget’lar yalnızca izinli özet ve zaman damgası alsın. Sistem yenileme gecikmesini göster. İzin geri alınca paylaşılan özeti temizle.

### v0.8 · AI kullanım analizi

- [ ] Kullanım geçmişi ve istatistikleri
- [ ] AI abonelik ve maliyet takibi
- [ ] Servis kesintilerini izleme
- [ ] Tahmini kota tükenme zamanı

**Kabul senaryosu** — Geçmişi kullanıcı tercihine bağla, saklama ve silme işlemlerini test et. Aboneliği kullanım maliyetinden ayır. Eksik veriden ücret veya tahmin üretme. Yerel bağlantı hatasını sağlayıcı kesintisi olarak gösterme.

### v0.9 · Çentikte günlük araçlar

- [ ] Hızlı not
- [ ] Canlı sayaç
- [ ] Şarj animasyonu
- [ ] Bluetooth bağlantıları
- [ ] Müzik kontrolü
- [ ] İndirme takibi

**Kabul senaryosu** — Not ve sayacı temel teslim olarak doğrula. Uyku sonrası süre doğru olsun. Medya, Bluetooth, şarj ve indirme olaylarını yalnızca doğrulanmış uygulama ve cihazlarda göster. Birden çok olay geldiğinde izin bekleyen ajanı görünür tut.

### v0.10 · Finder ve disk haritası

- [ ] Sağ tıkla yeni dosya oluşturma
- [ ] Sağ tıkla Terminal’de açma
- [ ] Disk kullanımını görselleştirme

**Kabul senaryosu** — İzinli klasörde yeni dosya oluştur, var olan dosyanın üzerine yazma. Seçilen konumda Terminal aç. Büyük disk taramasını arayüzü kilitlemeden iptal et. Finder menüsünün hangi konumlarda çalıştığını belirt.

### v0.11 · Sistem ve donanım

- [ ] CPU, GPU ve RAM takibi
- [ ] İşlemci sıcaklığı ve fan hızı
- [ ] Uyku modunu engelleme
- [ ] Harici monitör parlaklık ve ses kontrolü

**Kabul senaryosu** — CPU ve bellek ölçümlerini karşılaştır. GPU, sıcaklık, fan ve monitör özelliklerini donanıma göre doğrula. Alınamayan değeri sıfır gösterme. Uyku engelini süre sonunda, modül kapanınca ve çıkışta kaldır.

### v0.12 · Masaüstü davranışları

- [ ] Windows tarzı görev çubuğu
- [ ] Dock üzerinde pencere önizlemeleri
- [ ] Masaüstü simgelerini tek tıkla gizleme
- [ ] Kırmızı kapatma düğmesiyle uygulamadan çıkma

**Kabul senaryosu** — Görev çubuğunu çoklu ekran ve tam ekranda dene. Dock önizlemesini, simge gizlemeyi ve kırmızı düğme davranışını bağımsız ve varsayılan kapalı tut. Kaydedilmemiş belgelerde iptali koru. Zorla kapatma kullanma. Tüm değişikliklerin geri alınabildiğini doğrula.

## Her sürümde uygulanacak kurallar

**Mimari.** Mevcut Swift, AppKit ve GlintCore üzerinde ilerle. Her özellik grubunun başlatma, durdurma, izin iptali ve veri temizleme davranışını test et. Kapatılan modül gözlemci, görev, zamanlayıcı ve yardımcı süreç bırakmasın. Yeni modülleri ilk kullanımda oluştur. Ayrı bir sürekli süreç gerektiren kararı ölçümle gerekçelendir.

**Arayüz.** v0.2’de güncelleme ve kota görünümlerinden başlayarak ortak renk, yazı ve denetimleri çıkar. v0.3’te modül ayarlarını, v0.5’te pencere düzeni ekranını, v0.7’de AI merkezini bu bileşenlerle kur. 11 numaralı konseptin lacivert ve turkuaz temasını koru. Yalnızca çalışan özellikleri göster.

**Belirsiz kapsam.** v0.5’ten önce pencere izinlerini, v0.7’den önce imzalı widget ve veri paylaşımını, v0.9’dan önce medya ve indirme kaynaklarını, v0.10’dan önce Finder menülerini, v0.11’den önce donanımı, v0.12’den önce Dock ve kapatma davranışını küçük örneklerle dene. Desteklenmeyen bir işlevi tamamlandı sayma. Güvenli çözüm bulunamazsa o maddeyi açıkça ertele ve kalan paketin bağımsız değerini yeniden değerlendir.

### Yayın kontrol listesi

Her sürüm için bu listeyi ayrı kopyala. Sonuçları sürüm, yapı numarası, Mac modeli ve macOS sürümüyle kaydet.

- [ ] Temiz kaynak kopyasında CI ile `swift test` ve `swift test -c release` çalıştır. Yeni davranış, izin reddi ve iptali için test ekle. İmzalama anahtarlarını normal test işlerine açma.
- [ ] Temiz kurulumda yeni bağlantılar kapalı başlasın. Önceki kararlı sürümden ve desteklenen en eski güncelleyicili sürümden geçişi dene. Ara sürümler atlandığında veri kaybı olmasın.
- [ ] Çentik konumu, klavye odağı, birden fazla ajan, kota doğruluğu, bildirimler ve bağlantı kaldırmayı yeniden dene. Gizlilik metnini yeni veri erişimleriyle karşılaştır.
- [ ] Aynı cihaz ve Release ayarlarında önceki sürüm ve adayı üçer kez karşılaştır. İki dakika ısınma sonrası on dakika boşta, beş dakika aktif kullanım ve yirmi aç/kapat döngüsünden sonra ölç. Ana süreç ve yardımcıların fiziksel bellek ayak izini, CPU ortalamasını, uyanmaları ve enerji etkisini kaydet. RSS’yi ayrı tut.
- [ ] Önerilen ilk inceleme eşiği, kapalı yeni modüllerle boşta medyan bellek artışının %10’u veya CPU artışının 0,5 yüzde puanını aşmasıdır. Önceki ölçümleri farklı bellek metrikleriyle kıyaslama. Sürekli büyüme, kapanmayan süreç veya açıklanmayan gerileme varsa yayını beklet.
- [ ] Destek ilan edilen mimarileri ve en eski desteklenen macOS sürümünü sınayıp sonuçları yaz. Son uygulama paketinde `bash script/check_release.sh "<paket-yolu>/Glint.app"` çalıştır. İmzalı DMG, SHA-256, sürüm notları ve imzalı güncelleme listesini doğrula.
- [ ] Önce sınırlı test grubunda yükselt. Sorun çıkarsa dağıtımı durdur ve hatalı sürümü imzalı akıştan kaldır. Mevcut kurulumlar için daha yüksek yapı numaralı düzeltme yayımla. Eski sürümü zorla kurma. Veri şeması değişiyorsa önce yedek ve geri yükleme provası yap.
- [ ] Yalnızca doğrulanan maddeleri işaretle. Kalan hataları, desteklenmeyen durumları ve ertelenen işleri sürüm notlarına ekle.

**Sürüm politikası.** v0.x.0 kullanıcıya dönük paket, v0.x.y hata ve güvenlik düzeltmesidir. Kritik düzeltme sonraki özellik paketini beklemez. v1.0 için yeni kapsam eklemeden yükseltme, veri koruma, uzun süreli kaynak tüketimi ve destek tablosu birlikte gözden geçirilir.
