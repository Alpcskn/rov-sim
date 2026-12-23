# ROVLab — Modüler Araç Dengeleme (Köpük Kesme, Balast Montajı, Sökülebilir Ekipman) ve Gerçekçi Hidrostatik Fizik Raporu

> [!IMPORTANT]
> Bu mühendislik raporu, **ROVLab** içindeki hem **hazır parametrik araçlarda** (Kobra-6 / Anakonda-8 / Torpido / Katamaran / Mikro) hem de **kullanıcının dışarıdan eklediği özel `.STEP / .STL / .OBJ / .GLB` araçlarda** gerçek bir test havuzundaki gibi **köpük kesme/taşıma, alt şasiye serbest ağırlık (balast) montajı, tutucu kol / fener / sensör sök-tak mekaniği** ve bunların yarattığı tüm gerçekçi sualtı fizik tepkilerinin (yalpalama, yüzeye çıkıp dalamama, sürekli batma, kol takınca öne yatma, 8-motor vs 6-motor `STABILIZE` farkı) mevcut Godot 4.3 mimarimize nasıl entegre edileceğini detaylandırır.

---

## İçindekiler
1. [Mevcut Kod Tabanı Analizi: Şu An Neler Eksik?](#1-mevcut-kod-tabanı-analizi-şu-an-neler-eksik)
2. [Birleşik Parça-Tabanlı Hidrostatik ve Atalet Motoru (HydrostaticAssemblySolver)](#2-birleşik-parça-tabanlı-hidrostatik-ve-atalet-motoru-hydrostaticassemblysolver)
3. [İstenen 4 Ana Fizik Senaryosunun Matematiksel ve Kodlama Çözümü](#3-i̇stenen-4-ana-fizik-senaryosunun-matematiksel-ve-kodlama-çözümü)
4. [Hazne İç Hacmi, Motor Ağırlıkları, Köpüksüz Kontrolsüzlük ve STABILIZE Hantallığı](#4-hazne-iç-hacmi-motor-ağırlıkları-köpüksüz-kontrolsüzlük-ve-stabilize-hantallığı)
5. [ESC Termal Koruması, LiPo S-Deşarj Voltaj Düşümü ve BlueSim SITL JSON Köprüsü](#5-esc-termal-koruması-lipo-s-deşarj-voltaj-düşümü-ve-bluesim-sitl-json-köprüsü)
6. [Simülasyonu Bir Üst Seviyeye Taşıyacak 6 Ek Gerçekçi Sualtı Denge Fiziği](#6-simülasyonu-bir-üst-seviyeye-taşıyacak-6-ek-gerçekçi-sualtı-denge-fiziği)
7. [Atölye "Dengeleme, Köpük Kesme & Balast Stüdyosu" Arayüz Tasarımı](#7-atölye-dengeleme-köpük-kesme--balast-stüdyosu-arayüz-tasarımı)
8. [.rov.json Veri Şeması, Dosya Haritası ve 10'lu Otomatik Fizik Doğrulama Matrisi](#8-rovjson-veri-şeması-dosya-haritası-ve-10lu-otomatik-fizik-doğrulama-matrisi)

---

## 1. Mevcut Kod Tabanı Analizi: Şu An Neler Eksik?

Mevcut kod dosyaları ([rov_config.gd](scripts/core/rov_config.gd), [bluerov2_model.gd](scripts/models/bluerov2_model.gd), [rov_vehicle.gd](scripts/physics/rov_vehicle.gd), [flight_controller.gd](scripts/physics/flight_controller.gd), [thruster_mixer.gd](scripts/physics/thruster_mixer.gd)) incelendiğinde gerçekçi dengeleme fiziğini kısıtlayan **5 somut mimari eksiklik** tespit edilmiştir:

1. **Kozmetik Balast ve Tek Parça Köpük Gövdesi:** [bluerov2_model.gd](scripts/models/bluerov2_model.gd#L73-L116) içinde alt kızaklardaki 6 adet kurşun ağırlık bloğu ve üst sentetik köpük bloğu yalnızca sabit görsel küplerdir; kesilemez, taşınamaz veya sökülemez.
2. **Ekipman Sök-Tak’ın Fiziğe Etki Etmemesi:** [workshop_controller.gd](scripts/workshop/workshop_controller.gd#L443-L450) üzerinde `Kıskaç` onay kutusunu kapatmak veya bir `Lumen Fener` silmek yalnızca 3B modeli gizler; `dry_mass_kg`, `displaced_volume_liters`, `cog_offset`, `cob_offset`, `inertia` ve hidrodinamik sürükleme alanlarını **değiştirmez**.
3. **Tek Noktalı Kaldırma ve Tekil Batma Oranı:** [rov_vehicle.gd](scripts/physics/rov_vehicle.gd#L885-L895) tüm aracı tek bir `submergence` skalerine göre batırıp tek bir `CoB` noktasından kuvvet uygular ve tüm motorların sualtı itki çarpanını (`thrust_sub_factor`) motorun kendi sualtı derinliği yerine gövde ortalamasından alır. Bu nedenle aşırı hafif bir araçta üst dikey motorların su yüzeyinde **hava emmesi (yüzey kavitasyonu / ventilasyon)** henüz oluşmamaktadır.
4. **Tekdüze Kutu Atalet Tensörü (`Inertia`) ve Sabit Açısal Sürtünme:** [rov_vehicle.gd](scripts/physics/rov_vehicle.gd#L663-L670) `inertia` değerini kütle dağılımından değil basit bir dikdörtgen prizmadan hesaplar. Köpükleri kanatlardan söküp aracın tam merkezine topladığınızda atalet momenti ($I_{xx}, I_{zz}$) ve kol uzunluğuna bağlı dönme sürtünmesi düşmediği için gerçekteki gibi keskin **yalpalama (wobble)** davranışının yarısı kaybolur.
5. **`FlightController` Pitch/Roll İntegral (`I`) Eksikliği:** [flight_controller.gd](scripts/physics/flight_controller.gd#L137-L140) Roll ve Pitch için yalnızca **PD** kontrolcüsü çalıştırır (`att_i` yok). 8 motorlu ağır ROV’un önüne kol takıldığında oluşan sabit burun-basma torkunu (`-1.5 N·m`) saf PD kontrolcü tam `0.0°`’ye getiremez, sürekli kalıcı eğim hatası (`steady-state droop`) bırakır. Koşullu (anti-windup + eksen otoritesi kontrollü) `att_i` eklenmesi şarttır.

---

## 2. Birleşik Parça-Tabanlı Hidrostatik ve Atalet Motoru (`HydrostaticAssemblySolver`)

Hem hazır araçların hem de kullanıcının kendi `.STEP` araçlarının **aynı fizik motoruyla** dengelenebilmesi için sabit `dry_mass_kg / cog / cob` sayıları yerine **canlı bileşen birleştiricisi** (`scripts/physics/hydrostatic_assembly.gd`) eklenecektir.

```mermaid
flowchart TD
    A["Temel Çıplak Şasi (Kafes + Tüpler + Motorlar)"] --> S["HydrostaticAssemblySolver (Canlı Fizik Toplayıcı)"]
    B["Kesilebilir / Taşınabilir Köpük Blokları (foam_blocks)"] --> S
    C["Serbest Kurşun/Çelik Balastlar (ballast_weights)"] --> S
    D["Sökülebilir Aksesuarlar (Kol, Fenerler, Sonar, DVL, Ek Pil)"] --> S
    S --> M["Toplam Kuru Kütle, CoG, Islak CoB, BG ve Steiner Atalet Tensörü I"]
    S --> E["Dağıtık Eleman Listesi (Parça Bazlı Batma + Açısal Sürtünme)"]
    M --> V["ROVVehicle._integrate_forces (120 Hz Fizik)"]
    E --> V
    V --> FC["FlightController (Koşullu Pitch/Roll PID-I)"]
    FC --> MX["ThrusterMixer (6-Motor Pitch=0 / 8-Motor Tam 6-DoF)"]
```

### 2.1. Bileşen Grupları ve Gerçekçi Mühendislik Değerleri
Her ROV konfigürasyonu (`ROVConfig`) artık **4 fiziksel katmandan** oluşur:
1. **`base_chassis` (Çıplak Şasi):** Köpüksüz, balastsız ve aksesuarsız çıplak gövde, akrilik tüpler, iç elektronikler ve seçili itici motorların kendi kütle/hacim/merkezleri. *(Özel CAD araçlarda bu değer Bölüm 2.4’teki gibi ıslak dış kabuk + gizli iç kütle toplamından otomatik gelir.)*
2. **`foam_blocks` (Kesilebilir & Taşınabilir Sentetik Köpük Blokları):**
   * Her blok `{id, label, pos, base_size_m, cut_scale_xyz, grade, density_kg_m3, compressibility_per_m, enabled}` yapısındadır.
   * **3 Gerçekçi Köpük Kalitesi:**
     * *Ekonomik PU / EPS Köpük (30 m):* `120 kg/m³` (çok hafif ama `0.0022 /m` yüksek sıkışma — derinde hacim kaybeder!).
     * *Orta Derinlik Epoksi Mikrobalon (100 m):* `380 kg/m³` (`0.00055 /m` sıkışma).
     * *Derin Deniz Sentetik Köpük (300 m — BlueROV2 Standart):* `480 kg/m³` (`0.00028 /m` düşük sıkışma).
3. **`ballast_weights` (Alt Şasiye Serbest Ağırlık Blokları):**
   * Standart ağırlık seçenekleri: **`50 g`, `100 g`, `200 g`, `250 g`, `500 g`, `1000 g`**.
   * Malzeme: **Kurşun (`11.340 kg/m³`)** veya **Paslanmaz Çelik (`7.900 kg/m³`)** *(not: 1 kg kurşun suda `0.088 L` hacim kaplayıp `0.91 kgf` net batma verirken, 1 kg çelik `0.126 L` hacimle `0.87 kgf` net batma verir)*.
4. **`accessories` (Varsayılan Çıplak Araç — İsteğe Bağlı Tak-Çıkar & 3B Görünür Donanımlar):**
   > [!IMPORTANT]
   > **Varsayılan Çıplak Araç + 2× Temel LED Kuralı:** Tüm araçlar (stok BlueROV2 / Heavy dahil) oyuna ilk başladığında **yalnızca 2 adet ön `Lumen LED` fener takılı** olarak gelir (sayısı `0`’a indirilebilir veya `4–6` adete çıkarılıp araç üzerindeki 3B konumu/açısı serbestçe değiştirilebilir). `DVL-A50`, `Ping360`, `Ping1D`, `Lazer`, `Kıskaç`, `İkinci Sabit Kamera` ve `Ek Batarya` gibi diğer tüm ek donanımlar **SÖKÜLÜ (`enabled: false`)** başlar. Kullanıcı Atölyede eklediğinde parça **3B araç gövdesi üzerinde fiziksel olarak monte edilir** ve ilgili HUD / Otopilot / MAVLink yeteneği açılır. Detaylar için bkz. [ROVLAB_ORTAMLAR_GORSELLIK_VE_USV_PLANI.md](ROVLAB_ORTAMLAR_GORSELLIK_VE_USV_PLANI.md).

| Aksesuar | Varsayılan | Kuru Kütle (kg) | Su Hacmi (L) | Deniz Suyu Net Ağırlığı (kgf) | Varsayılan Konum $(x,y,z)$ m | 3B Görünüm & Sistem/Yetenek Kilidi |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **Lumen LED Fener (Adet, 0–6)** | **2× Takılı** | `0.14` | `0.065` | `+0.073` (Batar) | `(±0.115, +0.050, -0.22)` | Sayısı artırılabilir/sökülebilir, **3B konumu ve bakış açısı serbestçe değiştirilebilir**; `0` ise ışık `%0` kilitli |
| **İkinci Sabit Kamera (`Aux Cam`)** | **Sökülü** | `0.21` | `0.110` | `+0.097` (Batar) | Hazır (`Alt/Arka/Ön-Alt`) veya Serbest | **Sabit açılı ek kamera** (ana tilt kameraya ek); zemin tarama veya arka kablo takibi için PiP / ekran geçişi açılır |
| **Newton Subsea Kıskaç** | **Sökülü** | `0.36` | `0.18` | `+0.176` (Batar) | `(0.00, -0.078, -0.24)` | Ön alt rayda görünür; sökülünce `[F]` yakalama/vana kapatma kilitlenir |
| **Ağır 5-Eksen Manipülatör** | **Sökülü** | `1.45` | `0.48` | `+0.958` (Ağır) | `(0.00, -0.082, -0.28)` | Güçlü öne yatma torku (`~-2.6 N·m`), yüksek ön direnç (`+0.018 m²`) |
| **Ping360 Tarama Sonarı** | **Sökülü** | `0.38` | `0.20` | `+0.175` (Batar) | `(0.00, +0.134, -0.115)` | Üst kuleye vidalanır (`BG` kolunu kısaltır); yoksa Sonar HUD `"TAKILI DEĞİL"` |
| **Ping1D Altimetre / Echosounder** | **Sökülü** | `0.19` | `0.085` | `+0.103` (Batar) | `(0.00, -0.105, -0.04)` | Alt gövdede aşağı bakar; yoksa `ALT` verisi & `ALT HOLD` devre dışı |
| **DVL-A50 Alt Hız Sensörü** | **Sökülü** | `0.42` | `0.19` | `+0.225` (Batar) | `(0.00, -0.112, +0.135)` | Alt kızağa 4-ışınlı kafa takılır (`BG` iyileşir); yoksa `POS HOLD` kilitlenir |
| **10 cm Çift Ölçekleme Lazeri** | **Sökülü** | `0.16` | `0.070` | `+0.088` (Batar) | `(±0.050, +0.015, -0.22)` | Kamera yanına takılır; yoksa yeşil lazer noktaları & lazerli denetim kapalı |
| **Ek 4S LiPo Batarya Tüpü** | **Sökülü** | `1.95` | `1.25` | `+0.669` (Batar) | `(0.00, -0.095, +0.04)` | Alt ikinci tüp yuvasında görünür; kapasiteyi 2x çıkarır, ataleti artırır |

### 2.2. Kesin Hidrostatik ve Steiner Paralel Eksen Atalet Formülleri
Her bileşen $i$ (şasi, her bir kesilmiş köpük bloğu, her bir balast ağırlığı ve her takılı aksesuar) için derinliğe ($d$) bağlı hacim $V_i(d) = V_{i,0} \cdot \max(0.75, 1 - c_i d)$ ve kütle $m_i$ kullanılarak:

$$M_{\text{dry}} = \sum_i m_i, \qquad \mathbf{r}_{\text{CoG}} = \frac{1}{M_{\text{dry}}} \sum_i m_i \mathbf{p}_i$$

$$V_{\text{disp}}(d) = \sum_i V_i(d), \qquad \mathbf{r}_{\text{CoB}}(d) = \frac{1}{V_{\text{disp}}(d)} \sum_i V_i(d) \mathbf{p}_i$$

$$\mathbf{BG} = \mathbf{r}_{\text{CoB}} - \mathbf{r}_{\text{CoG}}, \qquad K_{\phi} = K_{\theta} = \rho_{\text{water}} g V_{\text{disp}} \cdot BG_y$$

Paralel Eksen Teoremi (**Steiner Teoremi**) ile bileşenlerin merkeze yakın veya kenarlara yayılmış olmasının dönme ataletine gerçek etkisi şu şekilde hesaplanır:

$$I_{xx} = \sum_i \left( I_{i,xx}^{\text{local}} + m_i \left[ (p_{i,y} - r_{\text{CoG},y})^2 + (p_{i,z} - r_{\text{CoG},z})^2 \right] \right)$$

$$I_{yy} = \sum_i \left( I_{i,yy}^{\text{local}} + m_i \left[ (p_{i,x} - r_{\text{CoG},x})^2 + (p_{i,z} - r_{\text{CoG},z})^2 \right] \right)$$

$$I_{zz} = \sum_i \left( I_{i,zz}^{\text{local}} + m_i \left[ (p_{i,x} - r_{\text{CoG},x})^2 + (p_{i,y} - r_{\text{CoG},y})^2 \right] \right)$$

---

## 3. İstenen 4 Ana Fizik Senaryosunun Matematiksel ve Kodlama Çözümü

### 3.1. Senaryo A — Köpükleri Aracın Orta Noktasına Koyunca `MANUAL` Modda Yalpalaması
Gerçek bir ROV’da köpükler üst-yan omuzlara (`±x, ±z`, yüksek `+y`) yayılır. Kullanıcı köpük bloklarını kesip veya sürükleyip aracın **tam orta noktasına** (`x ≈ 0, y ≈ 0, z ≈ 0`) topladığında **3 fiziksel mekanizma aynı anda devreye girerek** gerçekçi yalpalamayı üretir:

1. **Doğrultma Kolu ($\overline{BG}_y$) ve Metasantrik Sertlik Çöküşü:**
   * Köpükler `y = +0.10 m` seviyesinden `y = 0.00 m` merkezine indiğinde `CoB` aşağı düşer ve $\overline{BG}_y$ `10.2 cm`’den `~1.5 cm`’ye (veya sıfıra) iner.
   * Doğrultma torku $K_\phi = B \cdot \overline{BG}_y$ **%80–90 azalır**. Küçük bir motor hareketi, pervane karşı-torku (`spin_dir` tepkisi) veya su akıntısı aracı anında `25°–55°` yana/öne yatırır; toparlanma periyodu çok uzar.
2. **Steiner Ataletinin (`Ixx, Izz`) Küçülmesi:**
   * Köpük kütlesi ve eklenen su kütlesi (Added Mass) merkezde toplandığı için $(p_x - x_{\text{CoG}})^2$ terimi sıfıra yaklaşır; aynı bozucu tork çok daha yüksek açısal ivme ($\alpha = \tau / I$) üretir.
3. **Dağıtık Parça Bazlı Dönme Sürtünmesi (`Distributed Rotational Hydrodynamic Damping`) — EN KRİTİK EK:**
   * Şu an [rov_vehicle.gd](scripts/physics/rov_vehicle.gd#L950-L957) tek bir sabit `config.drag_angular` katsayısı kullanmaktadır.
   * Bunun yerine her köpük bloğu ve dış kabuk elemanı $k$ kendi lokal akış hızını hesaplar:

$$\mathbf{v}_k = \mathbf{v}_{\text{rel}} + \boldsymbol{\omega} \times \mathbf{r}_k, \qquad \mathbf{F}_{\text{drag},k} = -\frac{1}{2} \rho C_d A_k |\mathbf{v}_k| \mathbf{v}_k, \qquad \boldsymbol{\tau}_{\text{drag}} = \sum_k \mathbf{r}_k \times \mathbf{F}_{\text{drag},k}$$

   * Geniş yerleştirilmiş köpük bloklarında dönmeye karşı direnç $\|\mathbf{r}_k\|^3$ ile orantılıdır (çok güçlü doğal sönümleme sağlar). Köpükler ortaya (`r_k -> 0`) toplandığında bu sönümleme dramatik biçimde düşer ve araç `MANUAL` modda su içinde sürekli **salınarak yalpalar**!

---

### 3.2. Senaryo B — Hiç Ağırlık Koyulmazsa Derine İnememe & Çok Ağırlıkta Sürekli Batma

#### 1) Ağırlıksız (Aşırı Pozitif Yüzdürmeli) Aracın Derine İnememesi: Motor Bazlı Yüzey Ventilasyonu
Mevcut [rov_vehicle.gd](scripts/physics/rov_vehicle.gd#L1002) tüm motorlar için aynı gövde `submergence` değerini kullanmaktadır. Gerçek fizikte her motorun kendi 3B sualtı derinliği kontrol edilmelidir:

```gdscript
# ROVVehicle._integrate_forces içinde her motor i için:
var p_world: Vector3 = xform * pos_local
var thruster_depth_m: float = wave_surface_y - p_world.y
# Pervane su yüzeyinden < 4 cm alttaysa hava emer (surface ventilation)!
var t_sub_i: float = clampf((thruster_depth_m + 0.02) / 0.11, 0.0, 1.0)
# Hava emme kavitasyonu doğrusal değildir (yüzeyde %80 itki kaybı!)
var vent_factor: float = pow(t_sub_i, 1.75)
```

* **Sonuç:** Kullanıcı alt kızaklardaki tüm kurşun ağırlıkları (`1.2–2.0 kg`) söktüğünde veya üstte fazla köpük bıraktığında araç `+2.5` ile `+5.0 kgf` pozitif yüzdürmeyle suyun üstünde yüksekte yüzer (`y ≈ +0.02 m`). Üstteki dikey motorlar (`M5, M6`) su hattının hemen üzerinde/sınırında kalır, `vent_factor ≈ 0.10–0.30`’a düşer, yüzeyde beyaz köpük/sprey fışkırtır (`_wash_particles`) ama **aracı suyun altına çekmeye yetecek itkiyi üretemez**! Pilot aşağı bassa bile araç dalışa geçemez; ittirerek azıcık dalsa bile kolu bıraktığı an mantar gibi yüzeye fırlar.

#### 2) Aşırı Ağırlık (Negatif Yüzdürme) Eklendiğinde Sürekli Batma
* Alt kızaklara gereğinden fazla ağırlık (örneğin toplam `+3.5` – `+6.0 kg` ekstra kurşun) takıldığında:
  * **`MANUAL` Modda:** Motorlar nötrde iken araç hidrostatik net ağırlıkla ($F_{\text{net}} = (B - W) < 0$) doğrudan ve hızlanarak deniz tabanına çöker.
  * **`DEPTH_HOLD` Modda:** Dikey motorlar aracı tutmak için sürekli `%75–100` yukarı güç (`1850–1900 µs`) basar, akım fırlar, ESC sıcaklığı `88°C`’yi geçince termal kısma (`%70` güç limiti) devreye girer ve yük dikey motorların maksimum kaldırma kapasitesini aşıyorsa araç `DEPTH_HOLD` açık olsa bile **sürekli batmaya devam eder** (HUD’da `"⚠ AŞIRI AĞIRLIK: DİKEY İTKİ DOYUMDA"` uyarısı verir).

---

### 3.3. Senaryo C — Tutucu Kol / Aydınlatma Sök-Tak ve Kol Takılınca Öne Yatma
Bir BlueROV2 kullanıcısının Atölyede **kol sökülüyken** aracı mükemmel `0.0°` Pitch / `0.0°` Roll dengesine getirdiğini, ardından **Newton Kıskaç** veya **Ağır 5-Eksen Manipülatör Kolu** taktığını sayısal olarak inceleyelim:

| Durum | Kuru Kütle | Net Yüzdürme | $\Delta z_{\text{CoG}}$ | Statik Burun Torku ($\tau_{\text{pitch}}$) | `MANUAL` Mod Denge Açısı ($\theta_{\text{static}}$) |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Kolsuz Dengeli Araç** | `11.14 kg` | `+0.20 kgf` | `0.0 mm` | `0.00 N·m` | **`0.0°`** (Tam Yatay) |
| **+ Newton Kıskaç Takıldı** | `11.50 kg` | `+0.02 kgf` | `-7.5 mm` (Öne) | `-0.41 N·m` (Burun Aşağı) | **`-3.8°` – `-5.5°`** (Sürekli Öne Eğik) |
| **+ Ağır Manipülatör Takıldı** | `12.59 kg` | `-0.76 kgf` | `-32.0 mm` (Öne) | `-2.63 N·m` (Burun Aşağı) | **`-15°` – `-24°`** (Belirgin Burun Aşağı) |
| **- Sol Fener Söküldü (Tek Fener)** | `11.00 kg` | `+0.27 kgf` | `x: +1.5 mm` | `Roll: -0.08 N·m` (Sağa) | **`+0.8°` – `+1.5°`** Hafif Sağa Yatış |

* **Sürüşteki Hissiyat:** `MANUAL` modda kol takılı araç sürekli öne eğik durur ve ileri gaz verdiğinde aşağı çapraz dalışa geçer; ta ki kullanıcı Atölyede **arka kızağa `+150..500 g` kurşun balast ekleyip** veya **ön-üst köpüğü kesip arka köpüğü bırakarak** `CoG` ve `CoB`’yi yeniden hizalayana kadar!

---

### 3.4. Senaryo D — `STABILIZE` Modunda 8-Motorun Öne Yatmayı Dengelemesi, 6-Motorun Dengeleyememesi

> [!IMPORTANT]
> Bu ayrım gerçek **BlueROV2 Standard (6-Motor)** ile **BlueROV2 Heavy (8-Motor)** arasındaki en temel mühendislik farkıdır ve ROVLab’da iki dosyadaki net bir mekanizmayla %100 doğru çalışacaktır:

1. **Mikser Katmanı ([thruster_mixer.gd](scripts/physics/thruster_mixer.gd#L69-L83)):**
   * **6-Motorlu Model (2 Yan Dikey Motor, $z = 0$):** Mevcut `ThrusterMixer.rebuild()` içinde `Pitch` sütununun kendi tork otoritesi sıfıra yakın (`self_gain < 0.12`) veya yatay kaçak yüksek olduğu için `_pinv[j][3] = 0.0` ve `_axis_scale[3] = 0.0` olarak işaretlenir. Ek olarak `has_axis_authority(axis_idx: int) -> bool` metodu dışa açılır (`6-Motor`: `Roll = true, Pitch = false, Yaw = true`; `8-Motor`: `Roll = true, Pitch = true, Yaw = true`).
2. **Kontrolcü Katmanı ([flight_controller.gd](scripts/physics/flight_controller.gd#L131-L141)) — Koşullu Anti-Windup Pitch/Roll İntegrali (`att_i`):**
   * `FlightController.compute_control()` içine `can_pitch: bool` ve `can_roll: bool` parametreleri eklenir:
     * **8-Motorlu Modelde (`can_pitch == true`):** `STABILIZE` veya `DEPTH_HOLD` açıldığı anda `_pitch_integral` terimi ön kolun yarattığı sabit `-2.6 N·m` burun-basma torkunu öğrenir. Ön dikey motorlar (`M5, M6`) yukarı itki (`~1640 µs`), arka dikey motorlar (`M7, M8`) aşağı itki (`~1360 µs`) uygulayarak aracı **tam `0.0°` ufuk çizgisinde düzleştirir!** *(Ancak bunun gerçekçi bir bedeli vardır: motorlar sürekli trim akımı çeker, batarya hızlı biter ve maksimum dikey hız azalır.)*
     * **6-Motorlu Modelde (`can_pitch == false`):** `_pitch_integral` biriktirilmez (`0.0` tutulur) ve mikserde Pitch sütunu `0` olduğu için **`STABILIZE` açılsa bile araç öne yatık kalmaya devam eder!** Yalnızca yan tarafa asimetrik ağırlık konursa (Roll), 6-motorun iki yan dikey motoru (`M5, M6` at `±x`) Roll’u düzeltebilir!
   * **HUD Geri Bildirimi:** `STABILIZE` modunda `not can_pitch` ve `absf(pitch_deg) > 4.0` ise HUD’da bilgilendirici bir uyarı çıkar: *"⚠ 6-Motor Pitch Kontrolü Yok (%.1f°) — Arka Balast veya Ön Köpük ile Dengeleyin"*.

---

## 4. Hazne İç Hacmi, Motor Ağırlıkları, Köpüksüz Kontrolsüzlük ve `STABILIZE` Hantallığı

### 4.1. Elektronik / Batarya Haznesinin İç Hacmi ($V_{\text{iç}}$) ve Malzeme Fiziği
Kullanıcının Atölyede seçtiği veya CAD’den tanımladığı basınçlı hazne tüpü (`enclosure_tube`) için yalnızca dış boyut değil **iç hava hacmi ($V_{\text{iç}}$)**, **et kalınlığı** ve **gövde malzemesi** (`Akrilik` vs `Alüminyum 6061`) tanımlanacaktır:

| Hazne Tipi (Örnek 30 cm Boy) | Dış Su Hacmi ($V_{\text{dış}}$) | İç Hava Hacmi ($V_{\text{iç}}$) | Boş Gövde Kütlesi | Net Boş Yüzdürme | Isı İletimi (ESC Soğutma) | Ezilme Limiti |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **3" Akrilik Tüp** | `1.73 L` | `1.42 L` | `0.62 kg` | **`+1.15 kgf`** | Düşük (`k = 0.19 W/mK`) | `100 m` |
| **4" Akrilik Tüp (BlueROV2)** | `3.06 L` | `2.43 L` | `1.10 kg` | **`+2.04 kgf`** | Düşük (`k = 0.19 W/mK`) | `100 m` |
| **4" Alüminyum 6061 Tüp** | `3.06 L` | `2.43 L` | `1.95 kg` | **`+1.19 kgf`** | Çok Yüksek (`k = 167 W/mK`) | `300 m` |

* **Boş Hava Şamandırası Kuralı:** Hazne içindeki havanın kütlesi ihmal edilir ($\approx 1.2\text{ g/L}$), ancak dış çeper su taşırır. İçine eklenen Pixhawk/ESC/LiPo yalnızca **kuru kütle ($M_{\text{dry}}$)** ekler; böylece `CoB` çift sayılmaz.
* **Sızıntı Dolumu ve Serbest Yüzey Çalkantısı (`Free Surface Effect`):** [damage_system.gd](scripts/physics/damage_system.gd) içinde sızıntı başladığında içeri dolabilecek maksimum su kütlesi artık **`V_iç * water_density`** ile sınırlandırılır. Tüp kısmen suyla dolduğunda (`%15..%80` doluluk), içindeki suyun eğim yönüne kayması **dinamik serbest yüzey yalpa torku** oluşturur:

$$\Delta \overline{BG}_{\text{FSE}} = -\frac{I_{\text{su yüzeyi}}}{V_{\text{disp}}} = -\frac{\frac{1}{12} L_{\text{tüp}} w_{\text{su}}^3}{V_{\text{disp}}}$$

### 4.2. Motorların Gerçek Kuru & Sualtı Ağırlıkları (Steiner Atalet Katkısı)
Motorlar aracın **en dış köşelerine** yerleştirildiği için ağırlıkları hem `CoG` hem de dönme ataletinin (`Ixx, Iyy, Izz`) **%40–60’ını** belirler. [rov_config.gd](scripts/core/rov_config.gd) içindeki `THRUSTER_LIBRARY` şu gerçek ağırlık ve hacim değerleriyle genişletilecektir (kullanıcı özel motor ağırlığı da girebilir):

| Motor Modeli | Havada Kuru Kütle | Sualtı Hacmi | Deniz Suyu Net Ağırlığı | İleri / Geri Maks İtki (`16 V`) |
| :--- | :---: | :---: | :---: | :---: |
| **M100 Mikro** | `0.165 kg` | `0.090 L` | `+0.073 kgf` | `2.35 / 1.85 kgf` |
| **T200 Standart** | `0.344 kg` | `0.184 L` | `+0.155 kgf` | `5.25 / 4.10 kgf` |
| **Utras Subsea** | `0.460 kg` | `0.215 L` | `+0.240 kgf` | `5.60 / 4.40 kgf` |
| **Mitras Subsea** | `0.540 kg` | `0.235 L` | `+0.299 kgf` | `6.20 / 4.80 kgf` |
| **T500 Ağır İş** | `0.945 kg` | `0.430 L` | `+0.504 kgf` | `16.10 / 12.20 kgf` |

### 4.3. Köpüksüz Aracın "Saçma ve Kontrolsüz" Hareket Etmesinin Tam Fiziği
Üst köpük blokları tamamen söküldüğünde yapay rastgele kuvvet eklemeden, gerçek sualtı mekaniğindeki **4 eşzamanlı etki** aracı doğal olarak kontrolsüzleştirir:
1. **Ters / Sıfır Doğrultma Kolu ($\overline{BG}_y \le 0$):** Üstteki Ping360 ve tüp ağırlığı yüzünden `CoG` yukarıda kalır; araç en ufak itkide **`90°` yan yatar veya `180°` alabora olur**.
2. **Dönük Gövdede Eksen Karışması (`Body-Frame Thrust Coupling`):** Araç `65°` yatıkken `MANUAL` modda "Yukarı" komutuna basıldığında dikey motorlar aracı yana sürer; "İleri" komutu dibe veya yüzeye fırlatır.
3. **Pervane Karşı-Torkuyla Burgu Dönüşü (`Corkscrew Spin`):** Doğrultma sertliği ($K_\phi \approx 0$) ve geniş köpük kanatlarının $r^3$ dönme sürtünmesi yok olduğundan, gaza basıldığı an pervane tepki torkları aracı kendi ekseninde **burgu gibi çevirir**.
4. **Kablo Kıç Çekmesi ve Taban Sekmesi:** Negatif yüzdürmeyle dibe inen köpüksüz araç, zeminle çarpışıp kablo geriliminin de etkisiyle rastgele yönlere savrulur.

### 4.4. `STABILIZE` Modunda Dengeleme Motorlarının Sürekli Çalışması ve "Hantallık / Yavaşlama" Hissi
Dengesiz bir ROV’da (örneğin ağır kol takılı 8-motorlu araçta) `STABILIZE` açıldığında araç düzleşir fakat sürüşün belirgin biçimde **ağırlaşması ve yavaşlaması** 3 gerçek fizik zinciriyle otomatik üretilir (yapay hız kısıtlaması gerekmez):

1. **Denge-Öncelikli İtki Tavanı Daralması (`Attitude-Prioritized Saturation`):** [thruster_mixer.gd](scripts/physics/thruster_mixer.gd#L155-L185) önce denge torkuna (`u_rot`) motor kapasitesi ayırır. Ön dikey motorlar aracı düz tutmak için sürekli `%45` dolu çalışıyorsa (`1680 µs`), pilotun "Hızlı Yüksel / Dal" komutu için motorlarda yalnızca **`%55` tavan (`Headroom`)** kalır — araç fark edilir şekilde ağırlaşır.
2. **Trim Akımı -> Anlık Voltaj Çökmesi (`Voltage Sag`):** Sürekli çalışan trim motorlarının çektiği ekstra `+10..18 A` akım, batarya iç direnci ($R_{\text{int}}$) üzerinden gerilimi düşürür; bu da **yatay motorlar dahil tüm 8 motorun** itkisini aşağı çeker.
3. **Sürekli Yük Altındaki ESC’lerin Erken Isınması:** Trim yapan ön dikey ESC’ler diğerlerinden çok daha hızlı `88°C` termal kısma eşiğine girer.

---

## 5. ESC Termal Koruması, LiPo S-Deşarj Voltaj Düşümü ve BlueSim SITL JSON Köprüsü

### 5.1. Gelişmiş Güç, LiPo S-Eğrisi ve Hazne Tabanlı ESC Termal Modeli
Mevcut [rov_vehicle.gd](scripts/physics/rov_vehicle.gd#L1003-L1083) çekirdeğindeki voltaj-itki ölçeklemesi ve $I^2 R$ ESC ısı modeli şu **4 gerçekçi katmanla** derinleştirilecektir:

1. **Gerçekçi 4S / 6S LiPo S-Deşarj Eğrisi (Son %20’de Belirgin Yavaşlama):**
   * Doğrusal düşüş yerine gerçek hücre gerilimi ($V_{\text{cell}}(\text{SoC})$) tablosu kullanılır (`%100 -> 4.20 V`, `%80 -> 3.92 V`, `%50 -> 3.78 V`, `%20 -> 3.62 V`, `%10 -> 3.40 V`, `%0 -> 3.05 V`).
   * Anlık yük gerilimi:
     $$V_{\text{load}} = N_{\text{cell}} \cdot V_{\text{cell}}(\text{SoC}) - I_{\text{total}} \cdot R_{\text{pack}}, \qquad F_{\text{thrust}}(V) = F_{\text{nom}} \cdot \left(\frac{V_{\text{load}}}{V_{\text{nom}}}\right)^{1.35}$$
   * Pil `%100` doluyken (`16.8 V`) araç çok seri gider; pil `%15` altına indiğinde (`~13.0 V` + yük düşümü `12.2 V`) **maksimum itki ~%35 düşerek araç hissedilir şekilde yavaşlar** ve HUD/QGC’de `LOW BATTERY` alarmı çalar.
2. **Hazne Malzemesine Bağlı ESC Isı Transferi (`Akrilik vs Alüminyum`):**
   * ESC’ler su içinde değil hazne içindedir. Hazne iç hava sıcaklığı $T_{\text{encl}}$ ayrıca takip edilir:
     * **Akrilik Hazne ($h_{\text{cool}}$ düşük):** 8 motor tam gazda `35–50 sn` içinde ESC sıcaklığı `88°C`’ye tırmanır.
     * **Alüminyum Hazne ($h_{\text{cool}}$ 2.8x yüksek):** Su akışı hazne duvarını hızla soğutur, tam gaz süresi belirgin uzar.
3. **İki Kademeli ESC Termal Koruması (`88°C` Kısma + `105°C` Geçici Kapanma):**
   * `T_esc > 88°C`: O motorun çıkışı `%70` ile sınırlandırılır (HUD’da sarı/kırmızı sıcaklık uyarısı).
   * `T_esc > 105°C`: O ESC **`5.0 saniye` termal korumaya (cutout) geçip durur** (`0%` itki), QGC ve HUD’a `STATUSTEXT: "ESC #X OVERHEAT CUTOUT"` gönderir; `80°C` altına soğuyunca otomatik geri devreye girer.
4. **Aşırı Akım Voltaj Çökmesi (`Brownout LED Flicker`):** Toplam akım `> 100 A` pik yaptığında (örneğin 8 motor aynı anda tam gaz + ağır yük) anlık voltaj çöküşü Lumen LED fener parlaklığında kısa bir kısılma (`flicker`) yaratır ve QGC’ye `VOLTAGE SAG` uyarısı düşer.

### 5.2. BlueSim Referansı ve Opsiyonel ArduSub SITL JSON (`UDP 9002`) Köprüsü
Blue Robotics’in Godot tabanlı açık kaynak **BlueSim** simülatörüyle karşılaştırmalı tasarım stratejimiz:
* **ROVLab’ın BlueSim’den Üstün Olduğu Alanlar:** Özel `.STEP` CAD yükleme, köpük kesme/taşıma, serbest balast montajı, kol/fener/sensör sök-tak, hazne iç hacmi ve ESC/LiPo termal-voltaj fiziği, bölgesel hasar ve Pixhawk `.hex/.bin/.param` matris doğrulama.
* **BlueSim’den Alınacak Güçlü Mimari (Opsiyonel `ArduSub SITL` Modu):** BlueSim, gerçek derlenmiş ArduSub SITL ikilisiyle (`sim_vehicle.py -v ArduSub --model JSON`) **UDP 9002 JSON Physics Bridge** üzerinden doğrudan haberleşir:
  * **Gelen Paket (`SITL -> ROVLab`):** 16 kanallı ham PWM dizisi (`1100..1900 µs`).
  * **Giden Paket (`ROVLab -> SITL`):** JSON formatında ham `timestamp`, `imu` (`gyro`, `accel_body`), `position`, `attitude`, `velocity` (NED).
  * `scripts/network/sitl_json_bridge.gd` eklendiğinde, isteyen ileri seviye kullanıcı kendi bilgisayarındaki gerçek `ArduSub SITL` yazılımını **sıfır değişiklikle** ROVLab’ın Fossen + Balast + ESC Termal fizik motoruna bağlayabilecektir!

---

## 6. Simülasyonu Bir Üst Seviyeye Taşıyacak 6 Ek Gerçekçi Sualtı Denge Fiziği

Kullanıcının *"bu ve benzer fizikleri"* talebine yönelik olarak, aynı `HydrostaticAssemblySolver` altyapısı üzerine çok düşük ek maliyetle kurulabilecek **6 ileri düzey gerçekçi denizcilik fiziği**:

1. **Tatlı Su (`1000 kg/m³`) ↔ Tuzlu Deniz Suyu (`1025 kg/m³`) Balast Farkı:**
   * Açık Deniz (`OPEN_SEA`, `1025 kg/m³`) ortamında mükemmel nötr (`+0.20 kgf`) dengelenmiş `11.5 L` hacimli bir ROV, Bulanık Göl (`TURBID_LAKE`, `1000 kg/m³`) haritasına alındığında Arşimet kaldırma kuvveti anında **`288 gram` azalır** ve araç hafifçe batmaya başlar! Gerçekte olduğu gibi göl dalışı öncesinde `250–300 g` kurşun sökmek gerekir.
2. **Köpük Kalitesine Göre Derinlik Sıkışması ("Batan Derinlik Eşiği"):**
   * Ucuz `EPS/PU` köpük seçildiğinde basınç altında hacim hızla küçülür; yüzeyde `+0.40 kgf` yüzen bir ROV, `25 m` derinlikteki batığa indiğinde negatif yüzdürmeye geçip ağırlaşır. Derin deniz sentetik köpüğüne geçmek bu kaybı ortadan kaldırır.
3. **İtici Motor Düzlemi – `CoG` Dikey Ofset Yunuslaması (`Thrust-Line Pitch Moment`):**
   * Yatay iticilerin yüksekliği $y_{\text{thr}}$ ile `CoG` yüksekliği $y_{\text{CoG}}$ arasındaki fark ($h = y_{\text{thr}} - y_{\text{CoG}}$) ileri tam gazda $\tau_{\text{pitch}} = -F_{\text{surge}} \cdot h$ torku yaratır. Kullanıcı kurşun ağırlıkları çok aşağı indirirse, `MANUAL` modda gaza bastığında aracın burnu gerçek BlueROV2’deki gibi hafifçe aşağı/yukarı eğilir.
4. **Parça Bazlı Serbest Yüzey Dalga Sallanması (`Distributed Waterplane Wave Slap`):**
   * Her köpük bloğunun dünya koordinatındaki $(x_k, z_k)$ noktasında `UnderwaterWorld.get_wave_height(x_k, z_k, t)` ayrı ayrı sorgulandığında, dalgalı deniz yüzeyinde bekleyen ROV’un sol ve sağ omuzları dalga tepelerine göre doğal olarak sallanır.
5. **Kablo (Tether) Yüzdürmesi ve Kıç Çekme Trimi:**
   * Atölyede kablo tipi seçilebilecek: *Nötr Tether (`0 g/m`)*, *Hafif Yüzer Sarı Tether (`+8 g/m` — uzadıkça kıçı hafif yukarı kaldırıp burnu eğebilir)* veya *Ağır Zırhlı Kablo (`-18 g/m` — kıçı aşağı çeker)*.
6. **Aksesuarların Sürükleme Direnci (`Cd·A`) ve Sanal Test Havuzu (Dyno) Etkisi:**
   * Tutucu kol ve harici fenerler söküldüğünde aracın ön izdüşüm alanı (`drag_quad.z`) küçülür; **Sanal Test Havuzu (Dyno Lab)** içinde maksimum ileri hızın (`+0.15..0.25 m/s`) arttığı ve aynı menzilde batarya tüketiminin düştüğü sayısal olarak görülür!

---

## 7. Atölye "Dengeleme, Köpük Kesme & Balast Stüdyosu" Arayüz Tasarımı

[workshop_controller.gd](scripts/workshop/workshop_controller.gd) içine (hem hazır araçlar hem özel CAD araçlar için ortak çalışacak şekilde) **"⚖ Denge, Köpük & Ekipman"** paneli eklenecektir:

```text
+---------------------------------------------------------------------------------------------------+
| [1. CAD & ŞASİ]  [● 2. DENGE, KÖPÜK & BALAST]  [3. YAZILIM & ARDUSUB]        [💧 3sn HAVUZ TESTİ] |
+-------------------------------+-----------------------------------+-------------------------------+
| MODÜLER KÖPÜK & KESME         | 3D STÜDYO + CANLI DENGE ÇİZGİSİ   | SÖKÜLEBİLİR EKİPMANLAR        |
| Köpük Kalitesi: [Sentetik300m]|                                   | [✔] Newton Kıskaç (+176g net) |
|                               |    [Köpük 1][Köpük 2][Köpük 3]    | [ ] Ağır 5-DoF Kol (+958g net)|
| Seçili Blok: Ön-Sol Köpük     |      ● Yeşil: CoB (+4.8 cm)       | [✔] Sol Lumen LED (+73g net)  |
| ✂ Uzunluk (Z): [█████░░] %75  |      | BG = 9.1 cm (Stabil)       | [✔] Sağ Lumen LED (+73g net)  |
| ✂ Genişlik(X): [███████] %100 |      ● Kırmızı: CoG (-4.3 cm)     | [✔] Ping360 Sonar (+175g net) |
| ✂ Kalınlık(Y): [██████░] %85  |    [200g]   [200g]   [200g]       | [✔] DVL-A50 Alt   (+225g net) |
| [🎯 Ortaya Topla] [🗑 Bloğu Sil]|                                  | [ ] Ek 4S Batarya (+669g net) |
| [+ Yeni Köpük Bloğu Ekle]     |  CANLI HİDROSTATİK ÖZET:          |                               |
| ----------------------------- |  Kuru Kütle : 11.48 kg            | ALT ŞASİ BALAST MONTAJI       |
|                               |  Net Yüzdürme: +0.21 kgf (İDEAL)  | Ağırlık: [200g Kurşun ▼]      |
| [📐 Otomatik Balast Tavsiyesi]|  Statik Pitch: -0.4° | Roll: 0.0° | [✔] X-Simetrik İkiz Yerleştir |
| "Arka kızağa +200g kurşun     |  Doğrultma BG: 9.1 cm             | [🎯 Alta Tıkla & Ağırlık Tak] |
|  ekle -> Pitch 0.0° olur."    |  6-Motor Pitch: KONTROLSÜZ        | [🗑 Tüm Ağırlıkları Sök]      |
+-------------------------------+-----------------------------------+-------------------------------+
```

* **Hazır Araçlarda Köpük Parçalama:** [bluerov2_model.gd](scripts/models/bluerov2_model.gd) içindeki üst köpük bloğu artık tek parça değil, **6 bağımsız kesilebilir sentetik köpük modülü** (Heavy modelde yan kanatlarla birlikte **8 modül**) olarak oluşturulacak; kullanıcı herhangi bir bloğu kestiğinde 3B modelde o köpük bloğunun kesilmiş/küçülmüş hâli anında görülecektir.
* **Sanal Denge Havuzu Önizlemesi (`💧 3sn Havuz Testi`):** Atölyeden çıkmadan tek tıkla 3B stüdyo tabanına sanal su doldurulup aracın serbest su içindeki yatışını (`Pitch / Roll`), yüzeye çıkma veya dibe batma hızını canlı 3 saniye boyunca izleme imkânı verir.
* **Fiziksel Balast Tavsiye Asistanı (`📐 Tavsiye Hesapla`):** Aracın değerlerini hileyle değiştirmek yerine, gerçek bir mühendis gibi en küçük kareler yöntemiyle net öneri sunar: *"Arka kızağa `(0.0, -0.10, +0.14)` konumuna `200 g` kurşun ekleyin veya Ön-Sol & Ön-Sağ köpüğü `%15` tıraşlayın."*

---

## 8. `.rov.json` Veri Şeması, Dosya Haritası ve 10'lu Otomatik Fizik Doğrulama Matrisi

### 8.1. `ROVConfig` (`.rov.json`) Genişletilmiş Denge ve Hazne Şeması
```json
{
  "enclosure": {
    "material": "acrylic",
    "outer_volume_l": 3.06,
    "inner_air_volume_l": 2.43,
    "dry_mass_kg": 1.10,
    "crush_depth_m": 100.0
  },
  "foam_blocks": [
    {
      "id": "foam_fl",
      "label": "Ön-Sol Sentetik Köpük",
      "position": [-0.085, 0.095, -0.125],
      "base_size_m": [0.145, 0.062, 0.125],
      "cut_scale_xyz": [1.0, 0.85, 0.75],
      "grade": "syntactic_300m",
      "density_kg_m3": 480.0,
      "compressibility_per_m": 0.00028,
      "enabled": true
    }
  ],
  "ballast_weights": [
    {
      "id": "w_aft_r",
      "label": "Arka-Sağ 200g Kurşun",
      "position": [0.140, -0.103, 0.115],
      "mass_kg": 0.200,
      "material": "lead",
      "density_kg_m3": 11340.0
    }
  ],
  "accessories": {
    "gripper_type": "newton",
    "lights_mounted": [true, true],
    "has_sonar": true,
    "has_dvl": true,
    "extra_battery": false
  },
  "battery": {
    "cells": 4,
    "capacity_ah": 18.0,
    "internal_resistance_ohm": 0.018
  }
}
```

### 8.2. Etkilenecek Dosyalar ve Görev Dağılımı

| Durum | Dosya | Yapılacak Değişiklik |
| :--- | :--- | :--- |
| **Yeni** | `scripts/physics/hydrostatic_assembly.gd` | `HydrostaticAssemblySolver`: Hazne iç/dış hacmi, motor ağırlıkları, köpük blokları, balastlar ve aksesuarlardan canlı `CoG`, `CoB`, Steiner atalet tensörü `I`, serbest yüzey etkisi ve balast tavsiye hesaplayıcısı |
| **Yeni** | `scripts/network/sitl_json_bridge.gd` | Opsiyonel BlueSim uyumlu ArduSub SITL `--model JSON` (`UDP 9002`) fizik köprüsü |
| **Güncelle** | [rov_config.gd](scripts/core/rov_config.gd) | `enclosure`, `foam_blocks`, `ballast_weights`, `accessories`, `battery` yapıları ve gerçek motor kütle/hacim tablosu (`T200/T500/M100/Mitras/Utras`) |
| **Güncelle** | [bluerov2_model.gd](scripts/models/bluerov2_model.gd) | Monolitik köpük yerine `foam_blocks`’tan üretilen 6–8 bağımsız kesilebilir köpük bloğu; `ballast_weights`’ten dinamik kurşun/çelik küpleri; `accessories` durumuna göre kol/fener/sonar/DVL görselleri |
| **Güncelle** | [rov_vehicle.gd](scripts/physics/rov_vehicle.gd) | Parça bazlı dağıtık kaldırma, `r^3` açısal sürtünme, motor bazlı yüzey ventilasyonu (`vent_factor`), Steiner `inertia`, 4S/6S LiPo S-eğrisi, akrilik/alüminyum ESC soğutma ve `105°C` termal cutout |
| **Güncelle** | [thruster_mixer.gd](scripts/physics/thruster_mixer.gd) | `has_axis_authority(axis_idx)` sorgusu (`6-Motor Pitch=false`, `8-Motor Pitch=true`) ve denge-öncelikli tavan daralması |
| **Güncelle** | [flight_controller.gd](scripts/physics/flight_controller.gd) | Koşullu anti-windup Pitch/Roll İntegrali (`att_i`) — yalnızca `can_pitch / can_roll == true` iken aktif |
| **Güncelle** | [workshop_controller.gd](scripts/workshop/workshop_controller.gd) | Köpük kesme sürgüleri, köpük taşıma/ortaya toplama, alt kızak serbest ağırlık montajı, hazne tipi/iç hacim ayarı, ekipman sök-tak anahtarları ve 3 sn Sanal Denge Havuzu testi |
| **Güncelle** | [dive_hud.gd](scripts/ui/dive_hud.gd) | 6-Motor Pitch uyarısı, yüzey ventilasyon/aşırı ağırlık/ESC `OVERHEAT` uyarıları, sökülen DVL/Sonar/Fener durum senkronu |

### 8.3. 10'lu Otomatik Fizik Doğrulama Test Matrisi (`tests/run_tests.gd` İçin)

| Test # | Senaryo | Beklenen Sayısal Fizik Sonucu (PASS Kriteri) |
| :---: | :--- | :--- |
| **T1** | **Köpükler Merkeze Toplanır (`MANUAL`)** | $\overline{BG}_y < 2.5\text{ cm}$ ve $I_{xx}$ `%35+` düşer; `0.4 N·m` yanal darbe sonrası Roll salınımı normal ROV’a göre `> 2.2x` daha büyük genlikte yalpalar |
| **T2** | **Köpük Tamamen Sökülür (`MANUAL`)** | $\overline{BG}_y \le 0$; gaz verildiğinde araç alabora olur (`|Roll| > 75°` veya burgu dönüşü) ve eksenler karışarak kontrolsüz sapar |
| **T3** | **Tüm Balastlar Sökülür (`0 g` Ağırlık)** | Net yüzdürme `> +1.8 kgf`; araç yüzeyde yüksekte kalır, üst dikey motorlar yüzey ventilasyonu yaşar (`vent_factor < 0.45`) ve tam aşağı komutla `1.5 m` altına inemez |
| **T4** | **Aşırı Balast (`+4.5 kg` Kurşun)** | `MANUAL` modda nötr komutta dikey hız $v_y < -0.35\text{ m/s}$ ile sürekli batar; `DEPTH_HOLD` modda dikey motor yükü `> %85`’e çıkar |
| **T5** | **Kolsuz Dengele → Kol Tak (`MANUAL`)** | Kolsuz statik Pitch `< 0.5°`; ağır manipülatör / Newton kol takıldığında `MANUAL` modda `2.0 sn` içinde burun belirgin öne yatar (`Pitch < -4.0°` / `-12.0°`) |
| **T6** | **Öne Yatan 8-Motor → `STABILIZE`** | `8-Motor Heavy` ön kol takılıyken `STABILIZE` açıldığında `3.0 sn` içinde Pitch açısını `|Pitch| < 1.2°`’ye düzleştirir ve dikey tırmanma hızı trim headroom daralması nedeniyle `%20+` yavaşlar |
| **T7** | **Öne Yatan 6-Motor → `STABILIZE`** | `6-Motor Standard` aynı ön kolla `STABILIZE` açıldığında Pitch otoritesi `0` olduğu için öne yatık kalır (`Pitch < -3.5°`) — fiziksel olarak sahte dengeleme yapmaz! |
| **T8** | **Deniz (`1025`) → Tatlı Su Gölü (`1000`)** | Denizde nötr (`+0.15 kgf`) olan `11.5 L` ROV göle geçtiğinde net yüzdürme negatife (`~-0.14 kgf`) düşüp yavaşça batmaya başlar |
| **T9** | **LiPo `%10` Düşük Şarj Voltaj Düşümü** | Pil `%100` (`16.8 V`) vs `%10` (`~13.2 V`) tam ileri gaz testinde düşük pilde maksimum sürat `%20+` yavaşlar |
| **T10** | **Akrilik vs Alüminyum Hazne ESC Isınması** | Sürekli tam gazda Akrilik haznedeki ESC sıcaklığı Alüminyum hazneye göre `> 1.8x` hızlı artar ve `105°C` üstünde `5 sn` termal cutout devreye girer |
