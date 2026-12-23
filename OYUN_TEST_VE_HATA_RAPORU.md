# ROVLab — Canlı Oyun Testi ve Hata (Bug) Raporu

**Test Tarihi:** 22 Aralık 2026  
**Test Yöntemi:** Oyun gerçek 3B grafik motoruyla (1600×920 çözünürlükte) açıldı; Atölye (Hangar), 5 farklı araç, tüm donanım kitleri ve ön görev aletleri, 4 dalış haritası (Başlangıç, Havuz, Baraj Dalışı, Abisal Çukur), tüm kamera ve görüntü modları, uçuş modları, görevler, kablo, batarya/basınç arızaları, menüler ve atölyeye dönüş akışı canlı olarak oynanıp ekran görüntüleriyle tek tek incelendi.

---

## 1. Yüksek Öncelikli Hatalar (Oynanışı Doğrudan Etkileyenler)

### 1.1. Abisal Çukur (-345 m) Tabanına Hiçbir Hazır Araçla İnilemiyor
- **Nerede:** Abisal Çukur haritası (tüm hazır araçlar)
- **Sorun:** Haritanın en dip noktası `-345 m` derinlikte ve burada toplanacak Kara Kutu, Çekirdek Numunesi ve inceleme hedefleri bulunuyor. Ancak oyundaki 5 hazır aracın hiçbirinin dayanıklılığı bu derinliğe yetmiyor (KOBRA-6, ANAKONDA-8, MANTİS-4 en fazla `100 m`; ENGİN-X ve GOLYAT-8 en fazla `300 m`). En dayanıklı araçla bile dibe ulaşamadan su sızıntısı başlıyor ve basınçlı hazne patlıyor.
- **Ek Not:** Oyunun ilk açıldığı Atölye ekranında basınçlı hazneyi daha dayanıklı bir modelle değiştirme seçeneği de bulunmuyor.

### 1.2. Otomatik Dengeleme Sonrasında Havada Duran Dev Kırmızı Köpük Blokları ve 5-Eksen Ağır Kol Denge Sorunu
- **Nerede:** Atölye ve Dalış (Oto Dengele özelliği)
- **Sorun:** `Oto Dengele` butonuna basıldığında sistemin eklediği ekstra kırmızı köpük blokları aracın gövdesine bitişik görünmüyor; aracın arka üst kısmında havada süzülen iki büyük kutu gibi duruyor.
- **Ek Sorun:** `5-Eksen Ağır Kol` takılıyken `Oto Dengele` kullanılmasına rağmen araç dengelenemiyor (`Net: -1.06 kgf | Pitch: +21.4°` kalıyor) ve Atölye test havuzuna alındığında doğrudan dibe çöküyor.

### 1.3. Atölye Test Havuzundan Tezgaha Dönünce Su Yoğunluğu Tatlı Suda Takılı Kalıyor
- **Nerede:** Atölye → `Havuz Denge Testine Al` / `Tezgaha Geri Al`
- **Sorun:** Açık Deniz (`1025 kg/m³` tuzlu su) için dengelenen bir araç, Atölye test havuzuna alındığında tatlı suya (`1000 kg/m³`) geçiyor ve kaldırma kuvveti düştüğü için batıyor. `Tezgaha Geri Al` butonuna basıldığında ise araç ayarları seçili haritanın tuzlu su yoğunluğuna geri dönmüyor, tatlı suda kalıyor.

### 1.4. Atölyede `Alt Şasi & Balast` Kamera Açısı Fazla Yakına Çekiliyor
- **Nerede:** Atölye → Alt kamera çubuğundaki `Alt Şasi & Balast` butonu
- **Sorun:** Bu açı seçildiğinde kamera alt şasiyi ve balastları rahatça göstermek yerine yan motorun hemen dibine yaklaşıp tüm ekranı dolduruyor. (Tezgah kenarına yaklaşma koruması kamerayı gereğinden fazla öne itiyor.)

### 1.5. Görev 07 (Ağır Kurtarma) Başlangıç Noktası Engelle Çakışıyor
- **Nerede:** Başlangıç haritası → `07 // AĞIR KURTARMA` görevi
- **Sorun:** Görev başlatıldığında araç bir yapıyla temas/çakışma halinde doğuyor.

### 1.6. Önceki Haritadaki Teslim/Vana Mesajları Yeni Haritaya Taşınıyor
- **Nerede:** Haritalar arası geçiş (Başlangıç → Havuz → Baraj Dalışı → Abisal Çukur)
- **Sorun:** Bir haritada numune teslim edildiğinde veya vana kapatıldığında ekranda çıkan bildirim yazısı (`Teslim Edildi: Eğitim Numunesi!`, `Teslim Edildi: Kırmızı Numune #1!`, `Vana Kapatıldı! (#1)`) başka bir haritaya geçildiğinde temizlenmiyor; yeni haritada hem alt uyarı şeridinde hem de kıskaç butonunda görünmeye devam ediyor.

---

## 2. Orta Öncelikli Hatalar (Arayüz, Görsellik ve Kullanım)

### 2.1. Dalışta Sağ Çekmece (`Tab`) Açılınca `PING360 SONAR` Paneliyle Üst Üste Biniyor
- **Nerede:** Dalış ekranı sağ alt köşe
- **Sorun:** `Mühendislik (Tab)` çekmecesi açıldığında sağ alttaki sonar penceresi gizlenmiyor veya kenara çekilmiyor; çekmecenin altındaki `Su Bulanıklığı` gibi ayarların üstünü kapatıyor.

### 2.2. Dalış Alt Kontrol Çubuğu Ekranın Sağından Taşıp `Sıfırla (R)` Butonunu Kesiyor
- **Nerede:** Dalış ekranı en alt buton çubuğu
- **Sorun:** Kıskaç durum mesajı uzadığında veya `NVG YEŞİL` / `Osiloskop: AÇIK` gibi uzun etiketli modlar açıldığında alt çubuk 1600 piksel genişliğe sığmıyor. En sağdaki kırmızı `Sıfırla (R)` butonu yarım kesiliyor veya ekran dışına çıkıp tamamen kayboluyor.

### 2.3. Sağdaki `DERİNLİK` Göstergesinin Altındaki Dikey Hız Yazısı Soldan Kesiliyor
- **Nerede:** Dalış ekranı sağ kenar (`DERİNLİK` çubuğunun altı)
- **Sorun:** Dikey hız göstergesinin baş tarafı kırpıldığı için ekranda yalnızca `i: -0.29 m/s` veya `i: +0.47 m/s` şeklinde eksik bir yazı görünüyor.

### 2.4. Havuz Zeminindeki `-3.8M` Yazısı Ters (Aynalanmış) Görünüyor ve Işık Aşırı Parlıyor
- **Nerede:** Havuz haritası ve Atölye test havuzu
- **Sorunlar:**
  - Havuz tabanına boyalı `-3.8M` derinlik yazısı ayna görüntüsü gibi ters okunuyor.
  - Havuz haritasında genel aydınlatma ve fayans yansıması aşırı parlak (neredeyse bembeyaz patlıyor), çizgileri ve objeleri seçmeyi zorlaştırıyor.
  - Atölyedeki test havuzunun arka fayans duvarında da sağ tarafta çok parlak, bembeyaz patlamış bir ışık lekesi oluşuyor.

### 2.5. Atölye (İlk Açılış) Ekranında `Donanım Kiti` Seçim Kutusu Güncellenmiyor
- **Nerede:** Atölye sol paneli (`Kit: ...` açılır menüsü)
- **Sorun:** `Tam Offshore` kiti seçilip tüm sensörler takıldığında veya dalıştan dönüldüğünde kutucuklar doğru işaretli görünmesine rağmen üstteki kit menüsü hâlâ `Kit: Boş Şasi (2×LED)` yazmaya devam ediyor.

### 2.6. Atölye (İlk Açılış) Ekranında Çıkış, Kontrol Ayarları ve Detaylı Atölye Erişimi Yok
- **Nerede:** Atölye (başlangıç) ekranı
- **Sorun:** Oyuna ilk girildiğinde bu ekranda oyundan çıkmak için bir `Çıkış` butonu (veya `Esc` menüsü), `Kontrol Ayarları`, `Test Havuzu / Dyno Lab` ve detaylı `Köpük / Balast / Basınçlı Hazne` tasarım ekranına (`F10`) geçiş butonu bulunmuyor. Oyuncu bunlara ulaşmak için önce dalışa girip sonra dalışı bitirmek zorunda kalıyor.

### 2.7. Abisal Çukur, Havuz ve Baraj Haritalarında Üst Görev Yazısı Hatalı veya Kesik
- **Nerede:** Dalış ekranı üst bilgi çubuğu
- **Sorunlar:**
  - Abisal Çukur haritasında üst bar hâlâ Başlangıç haritasının bilgilerini (`Numune: 0/3 | Vana: 0/4`) gösteriyor; bu haritada vana bulunmuyor.
  - Havuz ve Baraj Dalışı haritalarında görev açıklama metni üst çubuğa sığmayıp `[F...` / `[L] Fen...` şeklinde yarıda kesiliyor.

### 2.8. `SIGNAL LOST` (Arıza / Patlama) Ekranında Rehber Kartı Üstte Kalıyor ve Çift Arıza Gizleniyor
- **Nerede:** Hazne patlaması veya pil bitmesi sonrası açılan tam ekran uyarı
- **Sorunlar:**
  - Sol üstteki `REHBER: Newton Kıskaç Kullanımı` kutusu karartma ekranının üstünde parlak şekilde kalmaya devam ediyor.
  - Hem hazne patladığında hem pil %0'a düştüğünde ekran yalnızca patlama uyarısını gösteriyor; ayrıca doğrudan `Atölyeye Dön (Tamir Et)` kısayolu bulunmuyor.

### 2.9. Baraj Tüneli İçinde Aynı Uyarı Ekranda İki Kez Görünüyor ve Çatlak Etiketi Zor Okunuyor
- **Nerede:** Baraj Dalışı → Penstock tüneli içi
- **Sorun:** `6-Motor Pitch Kontrolü Yok (-16.0°) — Arka Balast ile Dengeleyin` uyarısı hem en üst barda hem de pusulanın hemen altında iki kez üst üste gösteriliyor. Tünel duvarındaki inceleme hedefi yazısı açık renkli duvarın önünde zor seçiliyor.

---

## 3. Düşük Öncelikli Hatalar ve Görsel/Teknik İyileştirme Notları

### 3.1. Oyun Kapanırken Nesne Sızıntısı Uyarısı
- **Sorun:** Oyun normal şekilde kapatıldığında arka planda serbest bırakılmamış nesneler olduğuna dair uyarı üretiliyor (uzun süreli kullanımlarda bellek temizliği açısından giderilmesi faydalı).

### 3.2. Atölye Genel Bakışta Duvar Tabelası Sol Panelin Altında Kesiliyor
- **Sorun:** İlk açılışta arka duvardaki `ROVLAB - TEST BAY 01` tabelasının ilk iki harfi sol menü panelinin arkasında kalıyor (`VLAB - TEST BAY 01`).

### 3.3. Dalışta Sağdaki Derinlik Kutusu ile 3B Hedef Etiketi Üst Üste Biniyor
- **Sorun:** Kamera o yöne döndüğünde uzaktaki numune/hedef isimleri sağdaki kırmızı derinlik göstergesinin arkasına denk gelip yazılar birbirine karışıyor.

### 3.4. Dalıştan Hasarlı Dönünce Atölyedeki 3B Araçta Görsel Hasar/Çatlak Görünmüyor
- **Sorun:** Üst bilgi şeridi `BASINÇLI HAZNE PATLADI | Kubbe Çizik %100` uyarısı verirken tezgahtaki 3B araç tamamen hasarsız görünüyor (görsel geri bildirim eksikliği).

### 3.5. Manuel Modda Varsayılan %50 Güçle Yüzeye Çıkış Hızı Ağır Kalıyor
- **Sorun:** Manuel sürüşte varsayılan `%50` motor kazancıyla tam yukarı çıkarken araç oldukça yavaş tırmanıyor; yeni başlayan oyuncular yüzeye çıkarken aracın tepkisini ağır hissedebilir.

---

## 4. Sorunsuz Çalıştığı Doğrulanan Özellikler (Özet)

- **4 Haritanın Tamamında Zemin Görünürlüğü ve Çarpışması:** Başlangıç, Havuz, Baraj Dalışı ve Abisal Çukur haritalarında zeminler düzgün görünüyor ve araç zeminin altına inmiyor.
- **Kamera Çarpışma Koruması:** Atölye kamerası 12 farklı zorlu döndürme açısında hiçbir duvar/tezgah/araç içine girmedi; Havuz duvarında ve Baraj tüneli içinde takip kamerası duvarların arkasında kalmadı.
- **Atölye ↔ Dalış Geçişleri ve Tamir/Şarj:** Atölyeden dalışa geçiş, hasar/pil durumunun atölyeye geri taşınması ve tek tıkla `Tamir & Şarj Et (%100)` sorunsuz çalıştı.
- **Kıskaç, Numune Teslimi ve Vana Kapatma:** Başlangıç ve Havuz haritalarında numune yakalama/teslim etme, Baraj Dalışında vana kapatma ve ön alet dolu uyarı penceresi çalıştı.
- **Paneller:** Ortamlar Pusula Paneli (`F8`), Kontrol Ayarları (`F9`), Ana Menü (`Esc`), Dyno Lab ve Detaylı Denge Atölyesi (`F10`) hatasız açılıp kapandı.


---

## 5. Düzeltme ve Tekrar Test Sonucu (23 Aralık 2026)

- **İstek doğrultusunda dokunulmayan madde:** `1.1` (Abisal Çukur -345 m basınç / araç ezilme derinliği sınırı) araçların gerçekçi derinlik sınırını korumak için bilerek değiştirilmedi.
- **Düzeltilen ve doğrulanan maddeler:**
  - `1.2` Oto-dengeleme köpükleri artık aracın üst gövdesine tam oturuyor (havada durmuyor) ve `5-Eksen Ağır Kol` dahil tüm ağır kurulumları `Net +0.16 kgf | Pitch ±0.3°` hassasiyetle dengeliyor.
  - `1.3` Atölye test havuzundan tezgaha dönülünce seçili haritanın su yoğunluğu otomatik geri yükleniyor ve sol panelde aktif su yoğunluğu açıkça yazıyor.
  - `1.4` Atölyedeki `Alt Şasi & Balast` kamera açısı tüm alt şasi ve iticileri net gösterecek şekilde düzeltildi.
  - `1.5` Görev 07 (Ağır Kurtarma) başlangıç noktası engelden tamamen arındırıldı.
  - `1.6` Harita değişiminde veya dalış bitirildiğinde önceki haritanın teslim/vana mesajları temizleniyor.
  - `2.1` Dalışta `Mühendislik (Tab)` çekmecesi açılınca `PING360 SONAR` paneli otomatik sola kayarak çakışmayı önlüyor.
  - `2.2` Alt kontrol çubuğundaki uzun metinler kısaltıldı; `Sıfırla (R)` dahil tüm butonlar 1600px genişliğe rahatça sığıyor.
  - `2.3` Sağdaki derinlik göstergesinin altındaki dikey hız yazısı artık `V/S ±0.00 m/s` olarak eksiksiz okunuyor.
  - `2.4` Havuz haritası ve Atölye test havuzundaki aşırı beyaz ışık patlamaları dengelendi (`-3.8M` zemin yazısının yönü kontrol edildi; kuzeye bakıldığında düz okunduğu doğrulandı).
  - `2.5` ve `2.6` Atölye ekranında `Donanım Kiti` kutusu artık doğru güncelleniyor; üst bara `Dyno Lab`, `Kontroller (F9)` ve `Çıkış` butonları eklendi.
  - `2.7` Abisal Çukur için doğru görev özeti eklendi; Havuz ve Baraj görev metinlerinin kesilmesi giderildi.
  - `2.8` `SIGNAL LOST` ekranında rehber kartı gizleniyor, hazne patlaması + pil bitişi birlikte gösteriliyor ve doğrudan `Atölyeye Dön (Tamir)` butonu eklendi.
  - `2.9` ve `3.3` Çift tekrarlanan uyarı giderildi; 3B hedef etiketlerine koyu arka plan kutusu ve sağ kenar sınırı eklendi.
  - `3.1` ve `3.4` Kapanıştaki ses oynatıcı sızıntısı temizlendi; hasarlı dönen aracın ön kamera kubbesi atölyede görsel olarak çatlak/kırmızımsı gösterilip tamirle sıfırlanıyor.
- **Doğrulama:** Canlı 3B oyun testi ekran görüntüleriyle tekrarlandı ve tüm otomatik test paketi **0 hata** ile geçti.
