# ROVLab — Çıplak Modüler Donanım, Fotogerçekçi Sualtı Optiği, Ortamlar/Akıntı Motoru ve Su Üstü Araç (USV) Tasarım Planı

> [!IMPORTANT]
> Bu belge yalnızca **mimari tasarım ve uygulama planı** niteliğindedir; mevcut simülatör kaynak kodunda değişiklik yapılmamıştır. Antigravity IDE’de uygulamaya geçildiğinde önceki iki ana tasarım belgesiyle birlikte tek tutarlı yol haritası olarak uygulanacaktır:
> * [ROVLAB_ARAC_EKLEME_VE_ARDUSUB_PLANI.md](ROVLAB_ARAC_EKLEME_VE_ARDUSUB_PLANI.md) (`.STEP` İçe Aktarma + Özel ArduSub Doğrulama)
> * [ROVLAB_DENGELEME_VE_HIDROSTATIK_FIZIK_RAPORU.md](ROVLAB_DENGELEME_VE_HIDROSTATIK_FIZIK_RAPORU.md) (Köpük/Balast Hidrostatik Dengeleme + ESC/Batarya/BlueSim)

---

## 1. Varsayılan Çıplak Araç & 3B Görünür Tak-Çıkar Donanım Sistemi

Gerçek sualtı mühendisliğinde her ROV’da `DVL-A50`, `Ping360 Tarama Sonarı`, `Ping1D Altimetre`, `10 cm Lazer`, `4× Lumen LED` veya `Manipülatör Kol` standart olarak gelmez; bu donanımlar görev ihtiyacına göre şasiye sonradan takılır, kablolanır ve ağırlık/dengeleme hesabına dahil edilir.

### 1.1. "Varsayılan 2× Aydınlatmalı Çıplak Araç" Kuralı
* **Başlangıç Durumu (`default_bare = true`):** Oyuna ilk girildiğinde tüm hazır araçlar (BlueROV2 Standard 6M, BlueROV2 Heavy 8M, Özel `.STEP` Araçlar) **temel şasi + ön 2 adet `Lumen LED` fener takılı** olarak başlar; diğer tüm opsiyonel sensör ve aksesuarlar **SÖKÜLÜ (`mounted = false`)** gelir.
  * **Temel Araçta Sabit Bulunanlar:** Şasi + basınçlı elektronik/batarya haznesi + itici motorlar + temel IMU/pusula + derinlik (barometre/MS5837) sensörü + ön hareketli (tilt) ana FPV kamera.
  * **Varsayılan Takılı ama Sökülüp Konumlanabilir:** **`2× Lumen LED` Fener** (istenirse `0`’a sökülebilir, `3–6` adete kadar artırılabilir ve araç üzerindeki 3B konumu/açısı serbestçe değiştirilebilir!).
  * **Varsayılan Olarak Sökülü (`mounted = false`) Olanlar:** **`İkinci Sabit Kamera (Aux Cam)`**, `DVL-A50`, `Ping360 Sonar`, `Ping1D Altimetre`, `10 cm Ölçekleme Lazeri`, `Newton Kıskaç`, `Ağır 5-Eksen Kol`, `Ek Batarya Tüpü`.
* **Atölye Hızlı Donanım Kitleri (İsteğe Bağlı Tek Tık):** Kullanıcı tek tek takıp çıkarabildiği gibi Atölyede hazır preset de seçebilir:
  1. **`Standart Çıplak + 2× LED (Varsayılan)`** — Sürüş + Ana Tilt FPV + Derinlik + `2× Ön LED`.
  2. **`Zemin Tarama & Denetim Kiti`** — `4× LED` + `Alt Zemin Tarama Sabit 2. Kamera` + `Ping1D Altimetre` + `10 cm Lazer`.
  3. **`Tam Otonom / Off-Shore Kiti`** — `4× LED` + `Arka Kablo Takip 2. Kamera` + `DVL-A50` + `Ping360 Sonar` + `Ping1D` + `Newton Kıskaç`.

### 1.2. Konumlanabilir Çoklu Aydınlatma (`Lumen LED` 0–6 Adet)
* Her fener bağımsız bir nesne olarak (`{id, enabled, pos_local, rot_deg, lumen_max, beam_deg}`) saklanır.
* **Sayı Artırma / Azaltma:** Atölyede `[+ LED Ekle]` / `[× Kaldır]` butonlarıyla `0` ile `6` adet arasında fener takılabilir (varsayılan `2` adet ön-üst omuzda).
* **Serbest 3B Konum & Işık Açısı Değiştirme:** Kullanıcı Atölyede herhangi bir LED’e tıklayıp 3B taşıma/döndürme gizmosuyla (veya hızlı ray noktalarıyla: *Ön Üst*, *Ön Alt*, *Alt Zemin Aydınlatma*, *Arka Kablo Işığı*, *Yan Geniş Açı*) konumunu ve bakış açısını değiştirebilir!
* **Gerçekçi Yan Etkiler:** Her LED’in yeni `(x, y, z)` konumu doğrudan `SpotLight3D` kaynağını, hacimsel ışık konisini, `CoG/CoB` ağırlık merkezini ve toplam batarya akım tüketimini günceller (örneğin alt tarafa bakan 2 LED ekleyip zemin kamerasını aydınlatabilirsiniz!).

### 1.3. Opsiyonel İkinci Sabit Kamera (`Aux Fixed Camera`)
Ana hareketli (tilt mekanizmalı) ön FPV kameraya ek olarak araca isteğe bağlı **ikinci bir sabit kamera** takılabilir (`enabled: false` varsayılan):
* **Sabit Montaj Kuralı:** Bu kamera dalış esnasında hareket etmez (tilt/pan yoktur); Atölyede seçilen konum ve açıda sabit kalır.
* **Hazır Hızlı Montaj Konumları (Tek Tık):**
  1. **`Alt Zemin Tarama (Downward -90°)`:** Aracın alt gövdesinden tam dikey aşağı bakar — boru hattı takibi, deniz tabanı taraması ve iniş/örnek alma için ideal!
  2. **`Arka Kablo & Pervane İzleme (Rear 180°)`:** Kıçtan geriye bakar — kablonun (tether) enkaz veya platform bacaklarına takılıp takılmadığını canlı izlemek için!
  3. **`Ön-Alt Kıskaç Yakın Çekim (Gripper Cam -25°)`:** Ön kıskaç çenelerine odaklanır.
* **Serbest Özel Yerleştirme (`Custom Placement`):** Kullanıcı hazır konumlardan bağımsız olarak kamerayı **Surface Raycast Snap + 3B Konum/Rotasyon Gizmosu** ile şasinin (veya kendi `.STEP` tasarımının) istediği noktasına koyup sabit açısını (`Pitch / Yaw`) ayarlayabilir; 3B kompakt sualtı kamera podu tam o noktada görünür ve ağırlığı `CoG/CoB` hesabına girer.
* **Dalış İçi Kullanım:**
  * Sağ-alt veya sol-alt köşede açılıp kapatılabilen **PiP (Picture-in-Picture) Küçük Ekran** (`[P]` tuşu),
  * Ana ekranla tek tuşla geçiş (`[V]` kamera döngüsü: *Ana Tilt FPV → 2. Sabit Kamera → Takip Kamerası*),
  * BlueOS Cockpit / QGC ikinci video akışı seçicisiyle uyumlu!

### 1.4. 3B Araç Üzerinde Görsel Montaj Farkı (Takılı vs Sökülü)
Kullanıcı aracına dışarıdan baktığında hangi sensörün takılı olup olmadığını **anında gözle ayırt edebilmelidir**:

* **Sökülü Durum (`mounted = false`):**
  * Araç gövdesindeki montaj noktasında yalnızca **boş eloksallı alüminyum kelepçe / açık T-slot ray / kör tapa (blank penetrator)** görünür (Atölye düzenleme modunda bu boş soketler soluk kesikli hayalet silüetle tıklanabilir slot olarak parlar).
* **Takılı Durum (`mounted = true`):**
  * İlgili donanımın gerçekçi **3B donanım podu** şasiye cıvatalı şekilde belirir + ana elektronik tüpe uzanan **ince örgülü siyah penetrator kablosu** eklenir + sensör çalışırken küçük yeşil/mavi durum LED’i yanar.
  * **Özel `.STEP` Araçlarda:** Kullanıcı Atölyede *"Aksesuar Ekle"* dediğinde parça şasinin dış yüzeyine mıknatıs gibi yapışır (**Surface Raycast Snap**), 3B eksen oklarıyla konumu ayarlanır ve bu yeni koordinat (`pos_local`) anında `HydrostaticAssemblySolver`’a iletilerek `CoG / CoB` trimini günceller!

### 1.5. Donanım Kataloğu, 3B Görünüm ve Katı Yetenek Kilidi Matrisi

| Donanım ID | Varsayılan | 3B Araç Üzerindeki Görünür Parça | Fizik Etkisi (`CoG/CoB/Drag`) | Sökülüyken Devre Dışı Kalan Sistem / HUD / MAVLink |
| :--- | :---: | :--- | :--- | :--- |
| **`lumen_led` (0–6 adet)** | **2× Takılı** | Soğutma kanatlı LED fener gövdesi (konumu & açısı serbestçe taşınır!) | Adet başı `+0.14 kg`, `+0.065 L` | `0` adet bırakılırsa ışıklar `%0` kilitli; asimetrik yerleşim gerçek `Roll/Pitch` torku üretir |
| **`aux_fixed_camera`** | Sökülü | Kompakt siyah/mavi anodize sabit kamera podu (Alt / Arka / Serbest) | `+0.21 kg`, `+0.11 L` | PiP küçük ekran ve 2. kamera geçiş modu gizlenir/devre dışı kalır |
| **`dvl_a50`** | Sökülü | Alt kızağın arkasına cıvatalı 4-transdüserli sarı/siyah DVL kafası | `+0.42 kg`, `+0.19 L` (Altta `BG` iyileşir) | `POS HOLD` ve `AUTO/GUIDED` yatay hız kilidi kapanır; QGC `SYS_STATUS` DVL biti `0`; HUD’da `"DVL: YOK"` |
| **`ping360_sonar`** | Sökülü | Üst köpük kulesinde siyah silindirik dönen akustik kafa | `+0.38 kg`, `+0.20 L` (Üstte `BG` kısalır!) | Sonar radar widget’ı pasif gri ekranda `"PING360 TAKILI DEĞİL"` yazar; akustik tarama kapalı |
| **`ping1d_altimeter`** | Sökülü | Alt şaside tabana bakan mavi anodize tek-ışın sonar silindiri | `+0.19 kg`, `+0.085 L` | HUD `ALT` göstergesi `"---"`, `ALT HOLD` modu kilitli; MAVLink `DISTANCE_SENSOR` gönderilmez |
| **`scaling_lasers`** | Sökülü | Ön kamera yanlarında 10 cm aralıklı iki ince siyah lazer tüpü | `+0.16 kg`, `+0.07 L` | `[L]` lazer noktaları ve lazerli ticari muayene ölçümü çalışmaz |
| **`newton_gripper`** | Sökülü | Ön alt kızakta açılır-kapanır 2 çeneli kıskaç + aktüatör gövdesi | `+0.36 kg`, `+0.18 L`, öne yatma torku | `[F]` yakalama/vana çevirme ve MAVLink `DO_GRIPPER` `"KISKAÇ TAKILI DEĞİL"` uyarısı verir |
| **`heavy_arm_5dof`** | Sökülü | Ön burunda mafsallı ağır 5-eksen robotik kol | `+1.45 kg`, `+0.48 L`, güçlü `-2.6 N·m` burun torku | Ağır kurtarma görevleri için gerekli; sökülünce araç dramatik biçimde hafifler |
| **`aux_battery_tube`** | Sökülü | Alt şaside ikinci alüminyum 3" batarya tüpü | `+1.95 kg`, `+1.25 L` | Batarya kapasitesi 1x standart kalır |

> [!TIP]
> **Görev Uygunluk Kontrolü:** Örneğin kullanıcı **Gece Dalışı** ortamını seçip üzerinde hiç `Lumen LED` yokken veya **Kara Kutu Kurtarma** görevinde `Kıskaç` takılı değilken *"Dalışa Başla"* derse, simülatör engellemez ama şık bir ön-kontrol uyarısı gösterir: *"⚠ Üzerinizde Kıskaç / LED takılı değil — yine de çıplak araçla dalmak ister misiniz, yoksa Atölyeye geçilsin mi?"*

---

## 2. Fotogerçekçi Sualtı Renk Paleti ve Fiziksel Optik Yenilemesi

Mevcut kodda ortamların göze **yapay / oyuncak gibi** gelmesinin teknik kök nedenleri doğrudan [underwater_world.gd](scripts/world/underwater_world.gd#L194-L240), [cockpit_screen_fx.gdshader](shaders/cockpit_screen_fx.gdshader#L72-L92) ve [seabed_caustics.gdshader](shaders/seabed_caustics.gdshader#L4-L87) incelenerek tespit edilmiştir:

### 2.1. Mevcut "Yapay Görünüm" Kök Neden Teşhisi

| Sorun Kaynağı | Mevcut Kodda Ne Oluyor? | Neden Yapay Görünüyor? |
| :--- | :--- | :--- |
| **1. Tek Renk Düz Arka Plan** | [underwater_world.gd:194–196](scripts/world/underwater_world.gd#L194-L196) `BG_COLOR = (0.16, 0.44, 0.62)` | Yukarı (güneşli yüzey), yatay (ufuk) ve aşağı (karanlık derinlik) aynı tek düz camgöbeği renkte! Gerçek denizde güçlü dikey ışık gradyanı vardır. |
| **2. Aşırı Parlak Ortam Işığı** | [underwater_world.gd:198–199](scripts/world/underwater_world.gd#L198-L199) `ambient_light_energy = 1.38` + `bounce = 0.50` | Gölgelerin içi tamamen parlak mavi boyanıyor; derinlik kontrastı kaybolup her şey plastik havuz oyuncağı gibi görünüyor. |
| **3. Mesafeden Bağımsız 2B Ekran Sisi** | [cockpit_screen_fx.gdshader:92](shaders/cockpit_screen_fx.gdshader#L72-L92) `mix(col, water_tint, haze)` | Derinlik tamponu (`DEPTH_TEXTURE`) okumadığı için kameranın 50 cm önündeki cisme bile düz mavi/sarı filtre basıyor; yakındaki canlı renkleri öldürüyor. |
| **4. Sarı-Hardal Bulanık Göl Tonu** | [underwater_world.gd:1560](scripts/world/underwater_world.gd#L1558-L1568) `Color(0.27, 0.26, 0.13)` | Gerçek göl/liman suyu hardal sarısı değil, **koyu yosun-arduvaz yeşili (`desaturated slate-olive`)** ve yoğun yakın mesafe partikül saçılmasıdır. |
| **5. Kendi Kendine Parlayan Taban Kostiği** | [seabed_caustics.gdshader:84–87](shaders/seabed_caustics.gdshader#L75-L88) `EMISSION = caustic_tint * caustic * 0.20` | Kostikler `EMISSION` ile basıldığı için gemi enkazının veya platformun gölgesinde bile parlıyor; kum/beton albedo değerleri (`0.74`) 8 m derinlikte gerçekdışı derecede parlak kalıyor. |

### 2.2. 5 Adımlı Fiziksel Sualtı Optik Yenilemesi

```mermaid
flowchart LR
    A["1. Prosedurel Dikey Sualti Gokyuzu (SkyShader)"] --> B["2. Derinlik Tamponlu Beer-Lambert RGB Sogurumu"]
    B --> C["3. Jerlov Optik Su Tipleri (5 Dogal Palet)"]
    C --> D["4. Golgeye Duyarli Taban + AgX Filmic Grading"]
    D --> E["5. Fener Geri-Sacilimi (Backscatter) & Dusuk Isik Sensor Kumu"]
```

1. **Prosedürel Dikey Sualtı Gökyüzü (`shaders/underwater_sky.gdshader`):**
   * `BG_COLOR` yerine `Environment.BG_SKY` + özel `ShaderMaterial` gökyüzü kullanılır.
   * Bakış vektörünün dikey bileşeni `EYEDIR.y` ve ROV derinliği `depth_m` kullanılarak:
     * **Yukarı (`EYEDIR.y > +0.35`, Snell Penceresi `48.6°`):** Yumuşak güneş kırılmalı aydınlık gümüş-turkuaz yüzey parıltısı.
     * **Yatay Ufuk (`EYEDIR.y ≈ 0`):** Düşük doygunluklu doğal derin deniz mavisi / kıyı yeşili.
     * **Aşağı (`EYEDIR.y < -0.25`):** Neredeyse siyaha yakın abisal lacivert/koyu arduvaz — anında gerçek derinlik ve ölçek hissi verir!
2. **Gerçek 3B Mesafeye Bağlı Beer-Lambert Spektral Soğurumu (Depth-Buffer Post-FX):**
   * Ekran geneli düz `mix(col, water_tint, haze)` kaldırılır. Bunun yerine kamera önünde `hint_depth_texture` ve `hint_screen_texture` okuyan tam-ekran `spatial` post-process katmanı eklenir. Her pikselin gerçek 3B kamera mesafesi $z$ (metre) hesaplanarak kanal bazlı fiziksel soğurum uygulanır:

$$\mathbf{C}_{\text{out}}(z) = \mathbf{C}_{\text{scene}} \odot e^{-\boldsymbol{\beta}_{\text{ext}} \cdot z} + \mathbf{C}_{\text{inscatter}}(\text{depth}, \text{view}_y) \odot \left(\mathbf{1} - e^{-\boldsymbol{\beta}_{\text{scat}} \cdot z}\right)$$

   * **Fiziksel Sonuç:** Açık denizde $\boldsymbol{\beta}_{\text{ext}} \approx (0.38,\; 0.085,\; 0.048)\;\text{m}^{-1}$ olduğu için **kırmızı `3–5 m` içinde, turuncu `8 m` içinde doğal olarak kaybolur**; ancak ROV’un `Lumen LED` fenerini 1.5 metre yakındaki paslı boruya veya kırmızı vanaya tuttuğunuzda gerçek sıcak kırmızı-turuncu renkler **kristal netliğinde geri gelir!**
3. **Jerlov Optik Su Sınıflandırmasına Dayalı 5 Doğal Renk Paleti (Düşük Doygunluk, Gerçek Kontrast):**

| Ortam Paleti | Jerlov Tipi | Ortam Işığı (`ambient`) | Güneş Enerjisi | RGB Soğurum ($\beta_R, \beta_G, \beta_B$) | Görsel Karakter |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Açık Deniz (Akdeniz / Offshore)** | `Jerlov IB` | `0.26` (Koyu Lacivert) | `1.55` | `(0.36, 0.08, 0.045)` | Doğal, doygunluğu kısılmış derin arduvaz-kobalt; belirgin ışık-gölge kontrastı |
| **Kıyı / Resif (Ege / Marmara)** | `Jerlov II` | `0.30` (Koyu Petrol) | `1.30` | `(0.44, 0.14, 0.16)` | Hafif planktonik yeşil-teal doğal kıyı suyu (`12–18 m` görüş) |
| **Bulanık Göl / Liman (Siltli)** | `Jerlov 3C` | `0.22` (Koyu Yosun-Gri) | `0.45` | `(0.75, 0.42, 0.62)` | Hardal sarısı yerine gerçekçi **koyu çamur-yeşil arduvaz** (`3.5–5 m` görüş) + yoğun partikül |
| **Abisal Gece Dalışı** | `Abisal` | `0.015` (Siyaha Yakın) | `0.00` | `(0.40, 0.10, 0.07)` | Zifiri karanlık; yalnızca ROV fener konileri, fener geri-saçılımı ve hafif CMOS düşük-ışık kumu |
| **Kapalı Test Havuzu** | `Tatlı Su` | `0.52` (Temiz Havuz) | `1.40` | `(0.18, 0.03, 0.025)` | Klorlu berrak su, akıntısız kalibrasyon ve hidrostatik dengeleme sahası |

4. **AgX Filmic Tonemapping + Doğal Taban & Malzeme Ayarları:**
   * Godot 4.3 **`TONE_MAPPER_AGX`** (veya kalibre edilmiş `ACES` + `adjustment_saturation = 0.85`, `adjustment_contrast = 1.07`) aktif edilerek aşırı canlı "neon" mavi/sarı patlamaları ortadan kaldırılır.
   * [seabed_caustics.gdshader](shaders/seabed_caustics.gdshader#L4-L87) yenilenir: `EMISSION` kostik hilesi kaldırılıp `LIGHT` / güneş yönüne bağlı doğal aydınlatmaya bağlanır, 3-oktavlı FBM kum/çakıl/çamur kırılımı eklenir, ıslak kaya ve beton albedo değerleri gerçekçi koyu doğal tonlara (`0.42–0.52`) çekilir.
5. **Fener Geri-Saçılımı (`Headlight Backscatter`) Mekaniği:**
   * Gerçek ROV pilotlarının en iyi bildiği fiziksel kural: **Bulanık gölde LED’leri `%100` açarsanız suyun içindeki toz parlar ve önünüzü bembeyaz sis kapatır!**
   * `turbidity > 0.45` iken fener konisinin kamera lensine yakın ilk `0.5–2.5 m` hacminde parlak geri-saçılım artar; pilot feneri `%30–50`’ye kıstığında veya geniş açı fener kullandığında cisimleri çok daha net seçer.

---

## 3. Yeni `"🌊 ORTAMLAR & DENİZ DURUMU"` Sekmesi ve Dinamik / Rastgele Akıntı Motoru

Gerçek dünyada kapalı havuz dışında **tamamen dalgasız (`0.0 m`) ve sıfır akıntılı (`0.0 m/s`) deniz yoktur**. Mevcut sistemde [underwater_world.gd](scripts/world/underwater_world.gd#L87-L156) zaten dalga yörüngesi, derinlik kesmesi ve enkaz/platform arkası Karman girdap sığınağı hesaplayabiliyor olsa da varsayılan değer `0.0 m/s` olduğu için bu motor neredeyse hiç hissedilmiyordu.

### 3.1. Gerçekçi Varsayılanlar ve Beaufort Deniz Durumu Hazır Profilleri
Simülatör açıldığında varsayılan ortam artık **ölü durgun su değil**, gerçekçi **`Açık Deniz — Beaufort 3 (Hafif Çırpıntı & Doğal Akıntı)`** olacaktır (`0.28 m/s` temel akıntı + `0.38 m` dalga + hafif değişken yön). Sıfır akıntıda araç dengelemek isteyenler için tek tıkla **`Test Havuzu (B0)`** profili sunulur.

| Beaufort / Profil | Dalga Yüksekliği ($H_s$) | Dalga Periyodu ($T$) | Temel Akıntı Hızı | Değişkenlik / Sağanak | Kullanım Amacı |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **`Test Havuzu (B0)`** | `0.00 m` | `—` | `0.00 m/s` | Kapalı | Köpük/balast ince trimi, PID ayarı, sıfır etki testi |
| **`Sakin Koy (B1–B2)`** | `0.18 m` | `4.8 s` | `0.14 m/s` | Düşük (`±15%`) | Yeni başlayan sürüşü, hafif gerçekçi sürüklenme |
| **`Açık Deniz (B3 — Varsayılan)`** | `0.38 m` | `6.2 s` | `0.28 m/s` | Orta (`±30%`) | Doğal günlük ROV operasyonu |
| **`Boğaz / Kanal Akıntısı (B4)`** | `0.75 m` | `7.0 s` | `0.65 m/s` | Yüksek + Çapraz Katman | Güçlü akıntıda enkaz/platform arkasına sığınarak ilerleme |
| **`Fırtınalı Offshore (B5–B6)`** | `1.45 m` | `8.5 s` | `1.05 m/s` | Şiddetli Sağanak & Türbülans | Sınırda itki, kablo sürüklenmesi ve acil TMS dönüşü |

### 3.2. `"🌊 ORTAMLAR"` Sekmesi Kullanıcı Arayüzü (Ana Menü + Oyun İçi Çekmece)
Ana menüye (**Görevler | Atölye | 🌊 Ortamlar | Kontroller | Ayarlar**) yeni bir sekme eklenir ve aynı kontroller dalış esnasında sağ çekmeceden canlı güncellenebilir:

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│  🌊 ORTAMLAR & DENİZ DURUMU          [🎲 Rastgele Deniz Üret]  Seed: #48291  │
├──────────────────────────────────────┬───────────────────────────────────────┤
│  1. SU TİPİ & OPTİK PALET            │  3. AKINTI YÖNÜ & KATMAN HARİTASI     │
│  (●) Açık Deniz (Jerlov IB)          │              N (000°)                 │
│  ( ) Kıyı / Resif (Jerlov II)        │                ↑  Yüzey: 0.42 m/s     │
│  ( ) Bulanık Göl / Liman (Jerlov 3C) │        W ← [ 🧭 055° ] → E            │
│  ( ) Abisal Gece Dalışı              │              ↘  Taban: 0.19 m/s       │
│  ( ) Kapalı Test Havuzu              │              S (180°)                 │
│                                      │  [Sürükle-Döndür Pusula Kadranı]      │
│  2. DENİZ DURUMU (BEAUFORT)          ├───────────────────────────────────────┤
│  [Havuz B0][Koy B1][Açık B3*][Boğaz B4][Fırtına B5]                          │
│                                      │  4. DİNAMİK / RASTGELE AKINTI MOTORU  │
│  Akıntı Hızı : [===●------] 0.28 m/s │  [✓] Rastgele Dalgalanan Akıntı       │
│  Dalga Boyu  : [==●-------] 0.38 m   │  Sağanak Şiddeti : [====●----] ±35%   │
│  Bulanıklık  : [=●--------] %18      │  Yön Salınımı    : [===●-----] ±30°   │
│  Tuzluluk    : [Tatlı 1000][Deniz 1025*][Tuzlu 1030 kg/m³]                   │
│  Termoklin   : [=====●----] -18 m    │  [✓] Çok Katmanlı Çapraz Akıntı       │
└──────────────────────────────────────┴───────────────────────────────────────┘
```

### 3.3. Rastgele & Çok Katmanlı Dinamik Akıntı Motoru (`OceanCurrentField`)
* **Zamanla Değişen Akıntı Sağanakları (Simplex/Perlin Gürültüsü):**
  * Akıntı hızı sabit kalmaz; `20–90 saniye` periyotlu 2-oktavlı pürüzsüz gürültüyle gerçekçi gelgit/girdap artışları üretir:
    $$v_{\text{curr}}(t) = v_{\text{base}} \cdot \Big(1 + A_{\text{gust}} \cdot \text{noise}_1(t / 38\text{ s})\Big)$$
* **Sürüklenen Akıntı Yönü:**
  * Akıntı pusula açısı zamanla `±25°–45°` arasında yumuşakça gezinir; pilot yalnızca tek yöne trim verip ellerini bırakamaz (`DVL` yoksa sürüklenmeyi gözle telafi etmesi gerekir).
* **3 Katmanlı Derinlik Kesmesi (Boğaz / Termoklin Fiziği):**
  * **Yüzey Katmanı (`0..-6 m`):** Rüzgâr + dalga sürüklenmesi (ör. `045°` yönünde, `1.15×` hız).
  * **Orta Su (`-6..-18 m`):** Ana deniz akıntısı (ör. `090°`).
  * **Termoklin Altı & Taban (`< -18 m`):** Farklı yöne dönen alt akıntı (ör. İstanbul Boğazı tarzı ters/çapraz alt akıntı!) + tabana `1.5 m` yaklaştıkça sınır tabakası yavaşlaması + mevcut platform/enkaz arkası sığınma bölgesi.
* **Tuzluluk (`1000 / 1025 / 1030 kg/m³`) Doğrudan Hidrostatik Bağlantısı:**
  * Tatlı su havuzunda (`1000 kg/m³`) nötr dengelenen `12 kg`’lık bir ROV’u deniz suyuna (`1025 kg/m³`) attığınızda otomatik olarak **`+300 gram` pozitif yüzdürme** kazanır! Kullanıcı gerçekte olduğu gibi tatlı su -> deniz suyu geçişinde fazladan `300 g` kurşun balast eklemesi gerektiğini doğrudan deneyimler!
* **Tekrarlanabilir Rastgele Tohum (`Seed`):** `🎲 Rastgele Deniz Üret` butonu su tipi, dalga, akıntı, yön ve katman kesmesini gerçekçi sınırlarda üretip bir `Seed` kodu verir; kullanıcı beğendiği zorlu deniz koşulunu tekrar açabilir.

---

## 4. Gelecek Modül (Konsept & Teknik Fizibilite): Su Üstü Araçları (USV / İDA)

> [!NOTE]
> Bu bölüm şu aşamada **yüksek olasılıklı Faz 4 genişleme modülü** için teknik fizibilite ve mimari yol haritasıdır. Öncelikle ROV çekirdeği tamamlanacak, ancak ROVLab’ın mevcut mimarisi **~%70 oranında USV (İnsansız Deniz Aracı — ör. BlueBoat, Katamaran, Tek Gövdeli Bot) için doğrudan yeniden kullanılabilir** durumdadır.

### 4.1. Mevcut Altyapıdan Neler Doğrudan Paylaşılabilir?
* **Dalga Alanı:** [underwater_world.gd](scripts/world/underwater_world.gd#L71-L86) halihazırda 3B çok-bileşenli dalga yükseklik fonksiyonuna (`get_wave_height(x, z, t)`) ve su yüzeyi shader’ına (`water_surface.gdshader`) sahiptir.
* **QGC / BlueOS Cockpit Bağlantısı:** Mevcut [mavlink_bridge.gd](scripts/network/mavlink_bridge.gd) yalnızca `MAV_TYPE_SUBMARINE (12)` yerine **`MAV_TYPE_SURFACE_BOAT (11)`** ve `ArduRover` mod kimliklerini (`MANUAL=0`, `ACRO=1`, `STEERING=3`, `HOLD=4`, `LOITER=5`, `AUTO=10`, `RTL=11`, `GUIDED=15`) yayınlayarak aynı UDP `14550` portundan QGroundControl ve BlueOS Cockpit ile **anında konuşabilir!**
* **Özel `.STEP` Gövde İçe Aktarımı & Atölye:** Aynı `.STEP` içe aktarma, köpük/batarya/balast yerleştirme ve motor yönü seçme Atölyesi küçük bir `"Araç Tipi: ROV (Sualtı) / USV (Su Üstü)"` anahtarıyla katamaran veya monohull tekneleri doğrudan destekler.

### 4.2. Sualtı ROV Fiziği ile Su Üstü USV Fiziği Arasındaki 4 Temel Fark

```mermaid
flowchart TD
    W["3B Gerstner Dalga Alani h(x,z,t)"] --> S["8-16 Govde Istasyonu Ornekleme (Pruva / Orta / Kic + Iskele / Sancak)"]
    S --> B["Su Hatti Kesit Hacmi & Metasantrik Dogrultma (GM_T = BM_T - BG)"]
    S --> D["Deplasman / Yari-Planing Direnci + Yanal Omurga Direnci"]
    C["ArduRover Kontrolcu & MAVLink (UDP 14550)"] --> P["Itki Tipi: Cift Diferansiyel Motor (BlueBoat) veya Tek Pervane + Dumen"]
    B --> RB["RigidBody3D 6-DOF Su Ustu Govde"]
    D --> RB
    P --> RB
```

1. **Çok Noktalı Su Hattı Kaldırma İntegrali (`Multi-Point Waterplane Buoyancy`):**
   * Tamamen batık ROV’da hacim sabittir ve tek bir `CoB` yeterlidir. Su üstü teknede ise dalga gövdenin altından geçerken pruva havaya kalkar, kıç suya batar.
   * Çözüm: Gövde (veya katamaranın iki ayrı pontonu) boyunca **8–16 adet hidrostatik istasyon (box/ellipsoid slice)** tanımlanır. Her fizik adımında (`60 Hz`) her istasyon kendi lokal dalga yüksekliğini $h_{\text{wave}}(x_i, z_i, t)$ örnekleyip yalnızca suya batan yüksekliği $d_i = \text{clamp}(h_{\text{wave}} - y_i, 0, H_i)$ kadar kaldırma kuvveti $F_{b,i} = \rho g A_{\text{wp},i} d_i$ ve su yüzeyi sönümlemesi uygular.
   * **Doğal Sonuç:** Katamaranlarda (ör. **BlueBoat**) iki ponton yanlara açık olduğu için su hattı atalet momenti $I_{\text{wp}}$ çok büyüktür; enine metasantrik yükseklik

$$GM_T = \frac{I_{\text{wp}}}{V_{\text{sub}}} - BG$$

   otomatik olarak ortaya çıkar — ayrı hile koduna gerek kalmadan tekne dalgaların üstünde gerçekçi şekilde yalpalar, baş-kıç vurur (*pitching*) ve yüksek dalgada alabora sınırına yaklaşır!
2. **Yönlü Gövde Hidrodinamiği (Omurga Direnci & Planing):**
   * Teknenin ileri eksenindeki sürtünme katsayısı çok düşük (`C_d,x ≈ 0.08–0.15`), yan eksendeki omurga/ponton direnci çok yüksektir (`C_d,lat ≈ 1.2–1.8`). Bu sayede tekne viraj alırken buzda kayar gibi yana savrulmaz, suyun içinde "oturarak" döner.
   * Yüksek hızlarda (*Froude sayısı* $Fr = v / \sqrt{g L} > 0.45$) pruva kaldırma kuvveti (*dynamic lift*) ve dalga yapma direnci artışı eklenebilir; görsel olarak pruva köpüğü (`bow spray`) ve V-şeklinde dümen suyu izi (*Kelvin wake*) üretilir.
3. **İki Ana İtki ve Dümen Konfigürasyonu:**
   * **Tip A — Diferansiyel Çift İtici (BlueBoat / Katamaran):** İskele ve sancak kıç motorları (`T200 / M200`), dümen yok; ileri-geri + yerinde tank dönüşü (`throttle ± steering`).
   * **Tip B — Tek/Çift Pervane + Aktif Dümen (Monohull / Keşif Botu):** Dümen kaldırma kuvveti teknenin ileri akış hızına ve pervane yıkama akımına bağlıdır (`F_rudder = 0.5 * rho * v_eff^2 * A_r * C_L(delta)`).
4. **USV Özel Sensörleri, Görevleri ve Gelecek "USV + ROV Tandem" Vizyonu:**
   * **Sensörler:** Gerçek `GPS` (`GLOBAL_POSITION_INT` yüksek doğrulukta — su üstünde sinyal kesilmez!), `Singlebeam / Multibeam Batimetri Sonarı` (deniz tabanının 3B derinlik haritasını gerçek zamanlı boyama!), `Su Üstü FPV + Sabitlenen PTZ Kamera`, `Rüzgâr Sensörü`, `Su Üstü LiDAR / Marine Radar` (sis, fırtına ve bataklıkta engelleri taramak için).
   * **Görevler:** QGroundControl’dan `Survey Grid` (çim biçme makinesi deseni) çizip otonom batimetrik haritalama, su üstü şamandıra/enkaz tarama, akıntılı kanalda GPS rota takibi (`AUTO / RTL`), bataklık kanalında otonom/manuel engel kaçınma (*obstacle avoidance*).
   * **İleri Vizyon (USV + ROV Ortak Operasyon):** USV’nin ana destek gemisi gibi yüzeyde `LOITER` yaparak ROV’un kablosunu üstten taşıması ve ROV’a sualtı USBL konum referansı sağlaması!

### 4.3. USV / Gemi Harita Çeşitliliği — Engelli, Dinamik ve Geniş Ölçekli 5 Biyom Haritası

Sadece düz ve boş bir deniz yüzeyinde tekne sürmek ne gerçekçi bir test ortamı ne de keyifli bir operasyon deneyimi sunar. Su üstü araçları (`USV`) için su yüzeyinde **bolca sabit, yüzen ve sürükleyen engelin** bulunduğu, dar geçitlerden kıvrak manevralarla sıyrılmayı gerektiren **5 farklı yüzey harita biyomu** planlanmıştır:

| # | USV Harita Biyomu | Deniz / Dalga & Hava Koşulu | Su Yüzeyi Engelleri & Tehlikeler | Öne Çıkan Manevra & Görev Türü |
| :---: | :--- | :--- | :--- | :--- |
| **1** | **Fırtınalı Açık Deniz & Offshore Koridoru** | Beaufort 5–7 (`2.0 – 3.5 m` solugan dalgalar, beyaz köpük *whitecaps*, sağanak yan rüzgârı & yağmur) | Dev petrol platformu ayakları, dalgada yalpalayan çelik şamandıralar, yarı batık yüzen konteyner/enkaz parçaları, dar güvenlik koridorları | Dalga tepesinde baş-kıç vurma (*pitch/slamming*) kontrolü, devrilmeden çapraz dalga geçişi, fırtınada enkazdan sıyrılma |
| **2** | **Bataklık, Sazlık & Mangrov Deltası (*Swamp / Bayou*)** | Sığ (`0.6 – 3.5 m`), durgun-ağır akışlı zeytin-çamur su, su üstü sis tabakası | Sudan çıkan ağaç kütükleri ve mangrov kökleri, yüzen devrik tomruklar, yoğun sazlık adacıkları, dar kıvrımlı kanallar (`3–8 m`) ve **sığ kum bankları (*shoals*)** | Dar kıvrımlı kanallarda yüksek hassasiyetli slalom, sazlıklara takılmadan (pervane yosun dolanması!) ve karaya oturmadan yol bulma |
| **3** | **Kayalık Takımada & Fiyort Boğazı** | Beaufort 3–4, kuvvetli gelgit/boğaz çapraz akıntısı (`1.5 – 2.5 m/s`), kıyı dalga kırılması | Sivri kayalık adacıklar, yüzeyin hemen altındaki görünmez resif sırtları (batimetri sonarıyla tespit!), deniz feneri dar boğazları | Akıntıya karşı açı vererek (*crabbing*) dar kayalık boğazlardan geçme, su altı resif haritalama |
| **4** | **Endüstriyel Liman & Rıhtım Labirenti** | Korunaklı çırpıntı (`0.2 – 0.5 m`), büyük gemi geçiş izi (*wake*) dalgaları | Beton iskele kazıkları, demirli kargo gemileri, yüzer pontonlar, halatlı şamandıra dizileri ve dar yanaşma cepleri | Diferansiyel tank dönüşü ile dar liman içi devriye, hassas iskele yanaşma (*docking*) ve liman güvenlik taraması |
| **5** | **Nehir Ağzı & Baraj Gölü (*Estuary*)** | Tatlı su (`1000 kg/m³`) → Deniz (`1025 kg/m³`) geçişi, güçlü tek yönlü nehir akıntısı | Köprü ayakları, suyla sürüklenen ağaç dalları/yüzen atıklar, girdaplı dar bent geçitleri | Güçlü akıntıya karşı tırmanma, köprü ayakları arasında dinamik engel kaçınma ve tatlı→tuzlu su çekimi testi |

#### Su Yüzeyi Engel Fiziği (4 Katmanlı Etkileşim)
* **Katı Sabit Engeller (`StaticBody3D`):** Kayalar, bataklık ağaç kökleri, beton iskele ayakları, platform bacakları — yüksek hızda çarpışmada gerçekçi gövde darbe hasarı ve sekme.
* **Yüzen Dinamik Engeller (`RigidBody3D`):** Dalga yüksekliğiyle gerçek zamanlı sallanan tomruklar, şamandıralar ve yarı batık konteynerler — tekne çarptığında kütlesine göre itilip savrulur.
* **Yumuşak / Sürükleyen Bitki Alanları (`Area3D` — Bataklık Sazlıkları & Su Yosunları):** Duvar gibi sert durdurmak yerine yoğun su üstü sürükleme direnci ekler ve içinde uzun süre kalınırsa **pervane saz/yosun dolanması** (itki kaybı; kısa süre ters gaz verilerek temizlenebilir!) oluşturur.
* **Sığlık & Karaya Oturma (`Grounding / Shoal`):** Deniz tabanı derinliği teknenin su çekiminden (*draft*) küçük hale geldiğinde omurga çamur/kum tabana sürtünür, tekne yavaşlayıp oturur; tam geri gazla sığlıktan çıkılabilir.

### 4.4. ROV’a Kıyasla Geniş Harita Ölçeği & Prosedürel "Sonsuz Dünya" Mimarisi

Mevcut sualtı ROV arenası (`~130 m × 110 m`) düşük süratli (`1–2 m/s`) hassas dalış operasyonları için uygundur; ancak su üstü tekneleri (`5 – 15+ knot`, yani `2.5 – 8.0+ m/s`) bu boyuttaki bir alanı yalnızca **15–20 saniyede** geçer. Bu nedenle USV modülü **iki dünya ölçeğini** destekleyecek şekilde tasarlanır:

1. **Geniş Senaryo Haritaları (`1.5 km × 1.5 km` – `4 km × 4 km`):** Liman labirenti, fırtınalı offshore koridoru ve bataklık slalom parkurları için yüksek detaylı büyük haritalar.
2. **Sonsuz Prosedürel Deniz / Bataklık / Takımada Dünyası (`Infinite Chunk-Streamed World`):**
   * **Seed Tabanlı Blok Akışı (`256 m × 256 m` Chunk Izgarası):** Teknenin çevresinde `5×5` veya `7×7` aktif blok (`~1.3 – 1.8 km` ufuk menzili) sürekli canlı tutulur; uzaklaşan bloklar bellek havuzuna (*object pool*) iade edilip ileride yeni koordinatla yeniden üretilir. Böylece kullanıcı istediği yönde kilometrelerce kesintisiz seyredebilir!
   * **Garantili Geçilebilir Kanal Topolojisi (Bataklık & Takımada):** Prosedürel üretimde gürültü haritasına (*OpenSimplex2*) eklenen kıvrımlı ana kanal maskesi (*domain-warped river/channel spline*) sayesinde bataklık veya kayalık takımada hiçbir zaman çıkmaz sokağa kapanmaz; her zaman dar ama kıvrak manevrayla geçilebilecek doğal rotalar oluşur.
   * **Yüzen Orijin (`Floating Origin Shifting`):** Tekne Godot dünya merkezinden `> 1000 m` uzaklaştığında tüm aktif sahne, chunk’lar ve su yüzeyi koordinatları tek karede kesintisiz `(0, 0, 0)` yakınına kaydırılırken, teknenin gerçek `double` hassasiyetli küresel GPS koordinatları (`Lat / Lon` → MAVLink `GLOBAL_POSITION_INT`) kesintisiz akmaya devam eder. Böylece `50 km` gidilse bile `float32` grafik/fizik titremesi (*jitter*) **sıfır** olur.
   * **Yüksek FPS için `MultiMeshInstance3D` + Mesafe LOD:** Bataklıktaki binlerce sazlık, kütük, mangrov kökü ve denizdeki kayalar/şamandıralar chunk başına tek draw-call `MultiMesh` ve mesafeye bağlı çarpıştırıcı aktivasyonuyla **RTX sınıfı ve orta seviye GPU’larda 60+ FPS** hedeflenir.

```mermaid
flowchart LR
    P["USV Tekne Konumu (Double GPS)"] --> FO{"Orijinden > 1000m mi?"}
    FO -- Evet --> SH["Floating Origin Kaydir (Sifir float32 Jitter)"]
    FO -- Hayir --> CS["256m x 256m Chunk Streamer (5x5 Aktif Izgara)"]
    SH --> CS
    CS --> BG["Biyom Uretici (Firtina / Bataklik / Takimada / Liman / Halic)"]
    BG --> CH["Domain-Warped Gecilebilir Kanal + Batimetri"]
    BG --> OB["Sabit Kaya/Kok + Yuzen Tomruk/Samandira + Sazlik Area3D"]
    CH --> MM["MultiMeshInstance3D + Yakin Fizik Carpistiricilar (60+ FPS)"]
    OB --> MM
```

### 4.5. Dallandırılmış Alt-Ağaçlı Ana Menü Entegrasyonu (`MainMenuOverlay`)
Ana menü karmaşasını önlemek için kurulan **Dallandırılmış Ağaç Menü** mimarisi (`Operasyon & Görevler`, `Araç & Atölye`, `Ortamlar & Deniz Durumu`, `Sistem & Kontroller`) Faz 4 USV modülüne doğrudan hazırdır:
* **Araç & Atölye** dalında tek anahtarla `Sualtı (ROV)` / `Su Üstü (USV / BlueBoat)` araç filtresi seçilir.
* **Ortamlar & Deniz Durumu** dalının altında USV seçiliyken doğrudan `Harita Biyomu (Fırtına / Bataklık / Takımada / Liman / Haliç)` ve `Ölçek Modu (Geniş 2–4 km Senaryo / ♾ Sonsuz Dünya + Seed)` alt yaprakları açılır; böylece ROV ve USV ayarları hiçbir zaman tek ekranda birbirine karışmaz.

---

## 5. Uygulama Öncelik Sırası ve Çakışmasız İş Bölümü (Bu Oturum ↔ Antigravity IDE)

Uygulama sırası kullanıcının tercihine göre **önce Ortam & Görsellik (Faz 1)**, ardından **Ek Özellikler (Faz 2)** olacak şekilde düzenlenmiş; iki çalışma ortamının aynı dosyalarda çakışmaması için kesin dosya sahipliği ayrılmıştır:

| Faz | Sorumlu | Kapsam | Sahip Olunan Dosyalar |
| :---: | :---: | :--- | :--- |
| **Faz 1** | **Bu Oturum (Önce Başlar)** | **Fotogerçekçi Sualtı Optiği & `🌊 ORTAMLAR` Sekmesi + Rastgele Akıntı Motoru:**<br>• Prosedürel dikey `underwater_sky.gdshader`<br>• Derinlik tamponlu Beer-Lambert RGB soğurum post-FX<br>• 5 Jerlov su paleti + AgX + gölgeye duyarlı `seabed_caustics.gdshader`<br>• `OceanCurrentField` (Beaufort 3 varsayılan, rastgele sağanak, yön salınımı, 3 katman kesme, tuzluluk `1000/1025/1030`)<br>• Modüler **`🌊 ORTAMLAR`** sekmesi UI bileşeni (`EnvironmentsPanel`) | • `shaders/underwater_sky.gdshader` *(yeni)*<br>• `shaders/beer_lambert_post.gdshader` *(yeni)*<br>• `shaders/cockpit_screen_fx.gdshader`<br>• `shaders/seabed_caustics.gdshader`<br>• `scripts/world/ocean_current_field.gd` *(yeni)*<br>• `scripts/world/underwater_world.gd`<br>• `scripts/ui/environments_panel.gd` *(yeni)*<br>• `scripts/ui/dive_hud.gd` *(sadece Ortamlar sekmesi bağlantısı)* |
| **Faz 2** | **Antigravity IDE** | **Ek Özellikler — Modüler Donanım, LED Konumlama, 2. Sabit Kamera & Hidrostatik Dengeleme:**<br>• Varsayılan `2× LED` + sayı artırma/konum/açı değiştirme<br>• Opsiyonel **İkinci Sabit Kamera** (Alt/Arka/Ön-Alt preset + serbest 3B yerleştirme + PiP/geçiş)<br>• Tüm sensörlerde 3B görünür soketler + HUD/Mod/MAVLink yetenek kilitleri<br>• Köpük kesme/taşıma, alt kurşun balast, hazne iç hacmi, motor Steiner ağırlığı, `STABILIZE` 8M vs 6M, ESC termal/voltaj | • `scripts/physics/hydrostatic_solver.gd` *(yeni)*<br>• `scripts/physics/rov_config.gd`<br>• `scripts/physics/rov_vehicle.gd`<br>• `scripts/physics/flight_controller.gd`<br>• `scripts/physics/thruster_mixer.gd`<br>• `scripts/network/mavlink_bridge.gd` *(sensör kilitleri & 2. kamera)*<br>• `scripts/ui/workshop_screen.gd` |
| **Faz 3** | **Ortak / Sıralı** | **Özel `.STEP` CAD İçe Aktarma & Pixhawk `.param/.hex/.bin` Doğrulama** ([ROVLAB_ARAC_EKLEME_VE_ARDUSUB_PLANI.md](ROVLAB_ARAC_EKLEME_VE_ARDUSUB_PLANI.md)) | • `tools/step_import_pipeline.py` *(yeni)*<br>• `tools/ardusub_firmware_parser.py` *(yeni)*<br>• `scripts/ui/custom_vehicle_wizard.gd` *(yeni)* |
| **Faz 4** | **Opsiyonel Genişleme** | **Su Üstü Araç Modülü (USV / BlueBoat) & Sonsuz Çok-Biyomlu Haritalar:**<br>• Çok noktalı su hattı fiziği + ArduRover QGC/Cockpit + Batimetri<br>• 5 geniş USV harita biyomu (**Fırtına, Bataklık/Sazlık, Kayalık Takımada, Liman, Haliç**)<br>• Sabit/yüzen/sazlık yüzey engelleri & sığlıkta karaya oturma fiziği<br>• `256m` Chunk Streamer + **Sonsuz Dünya** + `Floating Origin` (sıfır float32 titremesi) | • `scripts/physics/usv_vehicle.gd` *(yeni)*<br>• `scripts/physics/waterplane_buoyancy.gd` *(yeni)*<br>• `scripts/world/usv_world_streamer.gd` *(yeni)*<br>• `scripts/world/usv_biome_generator.gd` *(yeni)*<br>• `scripts/world/usv_surface_obstacles.gd` *(yeni)*<br>• `scripts/world/floating_origin.gd` *(yeni)* |

### 5.1. Faz 1 ↔ Faz 2 Arayüz Sözleşmesi (Sıfır Çakışma Garantisi)
Faz 1 tamamlandığında (veya paralel yürürken) Faz 2’nin doğrudan çağırabileceği 3 sabit API metodu `UnderwaterWorld` üzerinde hazır olacaktır:
1. `world.get_water_density_kg_m3() -> float` *(Tatlı `1000.0`, Deniz `1025.0`, Tuzlu `1030.0` — `HydrostaticAssemblySolver` doğrudan buradan okur)*
2. `world.get_current_at(world_pos: Vector3, time_s: float) -> Vector3` *(Dinamik rastgele sağanak + 3 katman + enkaz/platform sığınağı dahil)*
3. `world.get_effective_turbidity() -> float` *(Fener geri-saçılımı ve 2. sabit kamera optik filtresi tarafından paylaşılır)*
