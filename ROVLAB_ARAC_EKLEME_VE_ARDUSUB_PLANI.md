# ROVLab v3 — Özel Araç Ekleme (.STEP), Performans Optimizasyonu ve Pixhawk ArduSub (.param / .hex / .bin) Doğrulama Mimarisi

> [!IMPORTANT]
> Bu teknik doküman, **ROVLab** simülatörünün (Godot 4.3 Forward+) harici CAD montajlarını (`.STEP / .STP / .STL / .OBJ / .GLB`) performans kaybı olmadan içe aktarması, çok parçalı sualtı motorlarını (nozul + pervane) akıllıca gruplayıp üfleme yönü/numaralandırmasını doğrulaması ve kullanıcının kendi yüklediği **Pixhawk `.hex` / `.bin`** firmware’i veya **`.param`** dosyasını 3B fizikle çapraz test ederek üretim öncesi hataları yakalaması için hazırlanmış **Antigravity IDE uygulama şartnamesidir**.

---

## İçindekiler
1. [Mimari Genel Bakış ve Uçtan Uca Kullanıcı Akışı](#1-mimari-genel-bakış-ve-uçtan-uca-kullanıcı-akışı)
2. [Akıllı .STEP / CAD Parça Ayıklama, İç-Parça Gizleme ve Performans Hattı](#2-akıllı-step--cad-parça-ayıklama-iç-parça-gizleme-ve-performans-hattı)
3. [Akıllı Motor Kümeleme (Nozul + Pervane), Numaralandırma ve Üfleme Yönü Arayüzü](#3-akıllı-motor-kümeleme-nozul--pervane-numaralandırma-ve-üfleme-yönü-arayüzü)
4. [Atölye 2. Sekmesi: Yazılım ve ArduSub Firmware (.param / .hex / .bin) Doğrulama Motoru](#4-atölye-2-sekmesi-yazılım-ve-ardusub-firmware-param--hex--bin-doğrulama-motoru)
5. [Araç Garajım (Kalıcı Hangar), QGC Canlı Senkronizasyon ve .rov.json v3 Veri Şeması](#5-araç-garajım-kalıcı-hangar-qgc-canlı-senkronizasyon-ve-rovjson-v3-veri-şeması)
6. [Dosya Bazlı Uygulama Haritası, Faz Sıralaması ve Otomatik Test Planı](#6-dosya-bazlı-uygulama-haritası-faz-sıralaması-ve-otomatik-test-planı)

---

## 1. Mimari Genel Bakış ve Uçtan Uca Kullanıcı Akışı

Mevcut [workshop_controller.gd](scripts/workshop/workshop_controller.gd) tek panelli yapısı, üretim öncesi gerçek mühendislik iş akışını yansıtacak şekilde **2 Ana Sekmeli** bir **Araç Ekleme & Doğrulama Stüdyosu**na dönüştürülecektir:
* **Sekme 1 — `1. Mekanik & CAD Tasarım`:** Parça ayıklama, ıslak hacim/iç kütle ayrımı, nozul-pervane kümeleme, üfleme yönü ve motor numarası doğrulama.
* **Sekme 2 — `2. Yazılım & ArduSub (.param / .hex / .bin)`:** Firmware/parametre çözümleme, fiziksel 3B tork/kuvvet matrisi ($W_{\text{CAD}}$) ile yazılım matrisinin ($M_{\text{ArduSub}}$) çapraz kontrolü, sanal 6-DoF joystick testi ve birebir firmware mikseriyle suya indirme.

```mermaid
flowchart TD
    A["1. CAD Seçim & Sürükle-Bırak (.step / .stp / .stl / .obj / .glb)"] --> B["Ön Performans Uyarı Bandı"]
    B --> C["step_to_glb.py (OpenCASCADE + Hiyerarşi Korumalı ISO 10303-21)"]
    C --> D["Burun ve Yukarı Eksen Hizalama (+X/-X/+Y/-Y/+Z/-Z -> Godot -Z/+Y)"]
    D --> E["3 Katmanlı Parça Ayıklama (Vida / Motor İçi / Hazne İçi 14-Işın Testi)"]
    E --> F["Optimizasyon Onay Penceresi (Gizlenen Parçalar & Geri Açma Listesi)"]
    F --> G["Islak Dış Hacim (CoB) vs İç Kuru Kütle (CoG) Hesabı"]
    G --> H["Mekansal Motor Kümeleme (9.5 cm Yakınlık + Nozul/Pervane Eşleştirme)"]
    H --> I["Motor Doğrulama Paneli (M1..M12 Numara, Mavi Üfleme / Yeşil İtki Oku)"]
    I --> J["2. Sekme: Yazılım & ArduSub (.param / .hex / .bin / .apj / .BIN)"]
    J --> K["ardusub_firmware_analyzer.py (Param + ARM Thumb-2 VFP setup_motors)"]
    K --> L["7 Maddeli Fizik x Yazılım Çapraz Doğrulama (G = W_CAD * D_pin * M_fw)"]
    L --> M["Canlı 6-Eksen Sanal Test & Araç Garajım (.rov.json v3) Kaydı"]
    M --> N["Suya İndir: Birebir ArduSub Matrisi veya Otomatik RPI + QGC Sync"]
```

---

## 2. Akıllı `.STEP / CAD` Parça Ayıklama, İç-Parça Gizleme ve Performans Hattı

Gerçek bir ROV’un SolidWorks, Fusion 360 veya Inventor’dan alınan `.STEP` montajında tipik olarak **80–300+ katı parça** ve **250.000+ üçgen** bulunur: onlarca M3/M4 vida-somun, T200/Mitras içindeki stator/rotor/mıknatıs/rulmanlar ve su geçirmez akrilik tüp içindeki Pixhawk, ESC, BEC ve kablo klemensleri. Bunların tamamının GPU’ya yüklenmesi ciddi FPS düşüşüne, üçgen sızıntılarına ve yavaş açılışa yol açar.

### 2.1. Yükleme Öncesi Açık Uyarı Bandı (Pre-Import Guidance)
[workshop_controller.gd](scripts/workshop/workshop_controller.gd) içindeki CAD seçme alanının hemen üstünde ve `FileDialog` başlık alanında her zaman görünür, yüksek kontrastlı bir uyarı kutusu yer alacaktır:

> [!WARNING]
> **Performans İçin CAD Hazırlık Uyarısı (Arayüz Metni):**
> *"⚠️ Yükleyeceğiniz `.STEP / .STP` montajında vida, somun, pul, motor iç rotor/statoru ve tüp içi elektronik kartlar gibi dışarıdan görünmeyen gereksiz parçaların CAD programınızda gizlenmiş (Suppress/Hide) olması açılış hızını ve FPS performansını ciddi oranda artırır. Eğer bu parçaları gizlemediyseniz endişelenmeyin: ROVLab içe aktarma sırasında bunları otomatik tespit edip kapatacaktır. Yükleme tamamlandığında gizlenen parçalar size sorulacak; istediklerinizi tek tıkla geri açabileceksiniz."*

### 2.2. `.STEP` Dönüştürücü İyileştirmeleri (`scripts/tools/step_to_glb.py`)
Mevcut [step_to_glb.py](scripts/tools/step_to_glb.py) hattı şu 3 kritik geliştirme ile güçlendirilecektir:
1. **Alt Montaj Hiyerarşisi & Transform Çıkarımı (`MAPPED_ITEM` / `ITEM_DEFINED_TRANSFORMATION`):**
   * SolidWorks / Fusion 360 çok parçalı STEP dosyalarında her motor veya vida aynı geometriyi paylaşır ve montajdaki konumu `REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION` -> `ITEM_DEFINED_TRANSFORMATION(axis_from, axis_to)` ile verilir.
   * Saf-Python ayrıştırıcıya tam `4x4` matris zinciri eklenecek ve çıktı `.glb` içindeki düğüm adları **`<UstMontajAdi>/<AltParcaAdi>`** biçiminde (`Örn: Mitras_Motor_1/Nozul`, `Mitras_Motor_1/Pervane`, `Tup_Ic_Montaj/M3x12_Vida`) korunacaktır.
2. **İsimsiz Parça & Renk Kurtarma:** `PRODUCT_DEFINITION_FORMATION`, `NEXT_ASSEMBLY_USAGE_OCCURRENCE` ve `DRAUGHTING_PRE_DEFINED_COLOUR` etiketleri de okunarak parça isimlerinin `SOLID_412` yerine anlamlı kalması sağlanır.
3. **OpenCASCADE (`cascadio` / `gmsh`) Parça Sayısı Limiti & Zaman Aşımı Koruması:** Büyük STEP montajlarında kaba üçgenleme (`deflection = 0.002 m` adaptif tolerans) kullanılarak vida dişlerinin 50.000 üçgene şişmesi baştan engellenir.

### 2.3. 3 Katmanlı Otomatik Parça Sınıflandırma (`scripts/cad/cad_optimizer.gd`)
Her içe aktarılan CAD parçası için 3 katmanlı analiz çalışır ve parça otomatik olarak `KEEP_VISIBLE`, `HIDE_FASTENER`, `HIDE_MOTOR_INTERNAL` veya `HIDE_ENCLOSED_INTERNAL` sınıflarından birine atanır:

| Katman | Sınıf | İsim Tabanlı Anahtar Kelimeler (TR + EN + CAD Norm) | Geometrik / Uzamsal Doğrulama Kuralı |
| :--- | :--- | :--- | :--- |
| **1. Katman** | `HIDE_FASTENER` (Bağlantı Elemanı) | `M1.6, M2, M2.5, M3, M4, M5, M6, M8, M10, M12, VIDA, CIVATA, SOMUN, PUL, RONDELA, SEGMAN, PIM, PERCIN, SCREW, BOLT, NUT, WASHER, ORING, O-RING, CONTA, GASKET, ISO, DIN, ANSI, STANDOFF, SPACER, ARALAYICI, KELEPCE, HEX` | Montajda `>= 16` parça varsa: hacim $V_i < 0.004\text{ L}$ (`4 cm³`), en uzun kenar $L_{\max} < 0.038\text{ m}$ (`3.8 cm`) ve üçgen sayısı $T_i \ge 24$ olan tüm mikro katılar (isimsiz `Part_104` vidaları da yakalar). |
| **2. Katman** | `HIDE_MOTOR_INTERNAL` (Motor İç Çekirdeği) | `ROTOR, STATOR, WINDING, SARGI, BOBIN, COIL, MAGNET, MIKNATIS, BEARING, RULMAN, BURC, BUSHING, SHAFT, MIL, CORE, CEKIRDEK, CIRCLIP` | En büyük boyutu `< 0.065 m` olan ve AABB kutusu, bir motor nozulunun (`HOUSING`) AABB’si içinde `> %88` oranında eşmerkezli gömülü duran parçalar (**dönen pervane `PROPELLER` hariç tutulur!**). |
| **3. Katman** | `HIDE_ENCLOSED_INTERNAL` (Hazne İçi / Görünmeyen) | `PCB, ESC, PIXHAWK, NAVIGATOR, FLIGHT_CONTROLLER, RASPBERRY, RPI, JETSON, BEC, POWER_MODULE, KART, DEVRE, KLEMENS, WAGO, INTERNAL_TRAY, KIZAK_IC, BATT_CELL, LIPO` | **AABB İçerme + 14-Yönlü Dış Işın (Occlusion) Testi:** Kendisinden `> 2.8x` büyük bir dış kabuk parçasının AABB sınırları içinde `>= %92` kapsanan VE dışarıdan merkeze atılan **14 ışının `%100`’ü** başka katılar tarafından kesilen parçalar. |

> [!TIP]
> **Şeffaf Akrilik Tüp İstisnası:** Ekrandaki kapsayıcı kabuk parçasının malzemesi `acrylic_tube` (şeffaf akrilik / cam) ise, kullanıcıya optimizasyon penceresinde özel bir seçenek sunulur: *"🔍 Şeffaf tüp içindeki elektronik kartlar varsayılan olarak gizlendi. Tüpün içinden görünmesi için düşük maliyetle açık bırakmak ister misiniz?"*

### 2.4. Kritik Fizik Ayrımı: "Islak Dış Hacim (`CoB`)" vs "İç Kuru Kütle (`CoG`)"
Kullanıcı tüpün içindeki LiPo bataryayı, Pixhawk’ı veya ESC kartlarını performans için görsel olarak gizlediğinde iki kritik fizik hatasını önlemeliyiz:
1. Gizlenen batarya **ağırlıktan düşülürse** aracın ağırlık merkezi (`CoG`) ve toplam kütlesi yanlış çıkar!
2. Kapalı tüpün içindeki parçanın hacmi de Arşimet deplasmanına eklenirse **hem tüp hem içindeki kart iki kez su taşırmış sayılır (`CoB` şişer)**!

Bu nedenle [cad_importer.gd](scripts/cad/cad_importer.gd) içindeki her alt parçaya iki bağımsız özellik eklenir:
* `render_visible: bool` — Sadece GPU çizimini kontrol eder.
* `role_physics: int` — Fizik rolünü belirler: `WETTED_EXTERIOR` (dış ıslak yüzey), `ENCLOSED_MASS_ONLY` (sadece iç kütle/CoG katkısı) veya `IGNORED_MICRO_FASTENER`.

Toplam kütle, ağırlık merkezi (`CoG`), net su taşırma hacmi (`CoB`) ve batarya/elektronik dahil hidrostatik denge şu kesin formüllerle hesaplanır:

$$M_{\text{dry}} = \sum_{i \in \text{Wetted} \cup \text{Enclosed}} \left(\rho_i \cdot \frac{V_i}{1000}\right) + M_{\text{fasteners}}, \qquad \mathbf{r}_{\text{CoG}} = \frac{1}{M_{\text{dry}}} \sum_{i \in \text{Wetted} \cup \text{Enclosed}} m_i \mathbf{c}_i$$

$$V_{\text{displaced}} = \sum_{i \in \text{Wetted}} V_i, \qquad \mathbf{r}_{\text{CoB}} = \frac{1}{V_{\text{displaced}}} \sum_{i \in \text{Wetted}} V_i \mathbf{c}_i$$

### 2.5. Yükleme Sonrası Etkileşimli Onay Penceresi (`CADOptimizationModal`) ve Sürüş Optimizasyonları
Model yüklendiği anda Atölye üzerinde aşağıdaki onay penceresi açılır. Satırın üzerine fareyle gelindiğinde o parça 3D model üstünde **parlak sarı/kırmızı tel çerçeveyle** vurgulanır ki kullanıcı adını bilmediği bir parçayı bile görerek açıp kapatabilsin:

```text
+----------------------------------------------------------------------------------+
|  ⚡ CAD PERFORMANS OPTİMİZASYONU VE GİZLENEN PARÇA KONTROLÜ                      |
+----------------------------------------------------------------------------------+
|  Analiz Özeti: 148 parça (312.400 üçgen) -> 60 görünür parça (74.200 üçgen)     |
|  Tahmini Kazanç: %76 daha az üçgen | Draw-Call: 148 -> 4 (Sürüşte Birleştirilir) |
|                                                                                  |
|  Performans için aşağıdaki dışarıdan görünmeyen / bağlantı parçaları kapatıldı.  |
|  Fizik ağırlık (CoG) katkıları korunur. Geri açmak istediklerinizi işaretleyin:  |
|                                                                                  |
|  [ ] 🔩 Bağlantı Elemanları (58 parça, 142.000 üçgen)         [Tümünü Aç]        |
|      [ ] M3x12_Allen_Vida_01 .. 36 (36 adet benzer vida gruplandı)              |
|      [ ] Oring_Kapak_4inch (0.002 L)                                             |
|  [ ] ⚙️ Motor İç Çekirdeği (18 parça, 64.000 üçgen)           [Tümünü Aç]        |
|      [ ] Mitras_Stator_1..6 (6 adet)   |  [ ] Rulman_6802_1..12 (12 adet)       |
|  [ ] 🖥️ Hazne İçi / Gizli Elektronik (12 parça, 32.200 üçgen)  [Tümünü Aç]        |
|      [ ] Pixhawk_6X_Kart (İç Kütle: Aktif)  | [ ] LiPo_4S_Batarya (İç Kütle)    |
|  ------------------------------------------------------------------------------  |
|  [ ] Şeffaf akrilik tüp içindeki elektronik kartları görsel olarak açık tut      |
|  [ ] Çok yoğun gövdelerde çarpışma hitbox'ını basitleştir (Önerilen: AÇIK)        |
|                                                                                  |
|  [ Tümünü Açık Bırak (Ham Model) ]        [ ✔ Seçimi Onayla & Optimize Yükle ]   |
+----------------------------------------------------------------------------------+
```

**Suya İndirme (`ROVVehicle`) Sırasındaki GPU ve Fizik Optimizasyonları:**
1. **Statik Gövde Mesh Birleştirme (Draw-Call Batching):** [rov_vehicle.gd](scripts/physics/rov_vehicle.gd) içinde `render_visible == true` olan ve hareketli pervane olmayan tüm CAD alt parçaları materyal/renk bazında **tek bir birleştirilmiş `ArrayMesh`** hâline getirilir (100+ ayrı node yerine **1–4 draw-call**!). Yalnızca tespit edilen CAD pervane parçaları ayrı `Node3D` child’ı olarak bırakılır ve motor devriyle döndürülür.
2. **Bileşik Hitbox (`Compound Convex Colliders`):** Tüm ROV’u tek bir dış kutuya sarmak (katamaran tünellerini ve açık şasi boşluklarını kapatır) yerine, hacmi `> 0.12 L` olan ana `WETTED_EXTERIOR` parçalardan **3–10 adet hafif `ConvexPolygonShape3D`** üretilerek `ROVVehicle` gövdesine eklenir. Böylece tüneller ve kafes aralıkları fiziksel olarak açık kalır.
3. **Hızlı Burun / Yukarı Eksen Çevirici:** Yükleme sırasında araç yan yatmış veya burun `+X` yönüne bakıyorsa tek tıkla **`[Burun: -Z | +Z | +X | -X | +Y | -Y]`** seçicisiyle tüm geometri ve parça merkezleri döndürülür.

---

## 3. Akıllı Motor Kümeleme (Nozul + Pervane), Numaralandırma ve Üfleme Yönü Arayüzü

Kullanıcı STEP dosyasını yüklediğinde bir motor tek parça değil **3–6 ayrı katı parçadan** (*Nozul/Kort, Pervane, Stator/Rotor, Braket, Vida*) oluşabilir. Oyuncunun tüm motor parçalarını tek tek seçmek zorunda kalmaması için **4 aşamalı kümeleme ve doğrulama sistemi** kurulacaktır.

### 3.1. Marka / İsim Sözlüğü ve Parça Rolü Çıkarımı
`CADOptimizer.cluster_thruster_assemblies()` tasarım ağacındaki düğüm ve parça adlarını tarar:
* **Marka / Tip Tanıma Sözlüğü:**
  * `MITRAS`: Otomatik **Mitras Subsea** thrust profili önerilir (`~6.2 kgf` ileri / `~4.8 kgf` geri).
  * `UTRAS`: Otomatik **Utras Subsea** thrust profili önerilir (`~5.6 kgf` ileri / `~4.4 kgf` geri).
  * `T200`, `T500`, `M100`, `M200`, `DEGZ`, `SUALTI_MOTOR`, `SU_ALTI_MOTOR`, `THRUSTER`, `ITICI`, `MOTOR`, `PROPULSOR`.
* **Alt Parça Rolü Etiketleme:**
  * **Gövde / Nozul (`SUBROLE_HOUSING`):** `NOZUL, NOZZLE, KORT, SHROUD, DUCT, GUARD, KORUMA, KAPAK, MOUNT, BRAKET`.
  * **Dönen Pervane (`SUBROLE_PROPELLER`):** `PERVANE, PROP, PROPELLER, IMPELLER, BLADE, KANAT, FAN`.
  * **Gizlenecek İç Çekirdek (`SUBROLE_CORE`):** Bölüm 2.3’teki `HIDE_MOTOR_INTERNAL` kuralıyla gizlenir.

### 3.2. "Nozul + Pervane" Sorununu Çözen 4 Aşamalı Kümeleme Algoritması
1. **Aşama 1 — STEP Alt-Montaj Kökünden Gruplama:** Eğer STEP hiyerarşisinde `Mitras_Motor_On_Sag/Nozul` ve `Mitras_Motor_On_Sag/Pervane` aynı alt montaj üst düğümünü paylaşıyorsa, ikisi otomatik olarak **tek bir Mantıksal Motor (`Cluster #k`)** kabul edilir.
2. **Aşama 2 — `9.5 cm` Öklid Merkez Kümeleme (Düz Export İçin):** STEP dosyası düz export alınmışsa (hiyerarşi yoksa), motor/nozul/pervane adayı parçalar arasından merkezleri (`centroid`) birbirine **`d ≤ 0.095 m` (`9.5 cm`)** olanlar Union-Find algoritmasıyla birleştirilir. *(Güvenlik kilidi: AABB’si toplam ROV gövde uzunluğunun `%38`’inden büyük olan ana şasi parçaları asla kümelere dahil edilmez.)*
3. **Aşama 3 — İsimsiz İç Pervaneyi Otomatik Yutma:** Nozul parçası `T200_Nozul_1` isimli olup içindeki pervane `Solid_88` gibi isimsiz kalmışsa, hacmi `< 0.08 L` olup merkezi nozul merkezine **`≤ 4.5 cm`** mesafede bulunan ana şasi dışı küçük parça o motora otomatik bağlanır ve `SUBROLE_PROPELLER` olarak işaretlenir.
4. **Aşama 4 — 3B Ekranda Tek Tıkla "Küre Yakalama" (`1-Click Sphere Grab`):** Tasarım ağacındaki isimler tamamen rastgele (`Part_1 .. Part_120`) ise, kullanıcı **"🎯 3B Parçadan Motor Yakala"** modunda ekrandaki nozula **veya** pervaneye **sadece 1 kez tıklar**:
   * Tıklanan yüzey noktasının etrafındaki **`8.5 cm` yarıçaplı küre** içindeki (ana şasi hariç) nozul + pervane + koruma parçalarının tamamı **tek seferde** 1 Mantıksal Motor altında toplanır. Oyuncu tek tek alt parça seçmek zorunda kalmaz.

> [!TIP]
> **Özel CAD Pervanesinin Gerçekçi Dönüşü:** Bir motor kümesinde `SUBROLE_PROPELLER` alt parçası ayrıştırıldığında, sürüş sırasında ve QGC Motor Testi’nde simülatör o motorun üstüne ikinci bir yapay T200 çizmez; doğrudan kullanıcının kendi CAD pervanesini merkez ekseni etrafında gerçek devirle döndürür.

### 3.3. Otomatik Üfleme Ekseni Çıkarımı ve Zorunlu Kullanıcı Onayı
* **Nozul Yüzey Normalleri Kovaryansı (Keyfi Açılar İçin):** Seçilen motor nozulunun/gövdesinin üçgen normalleri $\mathbf{n}_t$ toplanarak $3 \times 3$ kovaryans matrisi $C = \sum_t A_t (\mathbf{n}_t \mathbf{n}_t^T)$ oluşturulur. Silindirik nozul duvarının yüzey normalleri dönme eksenine dik ($\mathbf{n}_t \cdot \hat{\mathbf{a}} \approx 0$) olduğu için **$C$ matrisinin en küçük özdeğerine karşılık gelen özvektörü**, motor `37°`, `45°` veya dikey açılı olursa olsun tam eksen doğrultusunu $\pm\hat{\mathbf{a}}$ verir.
* **İleri / Yukarı Yön Varsayımı ve Kullanıcı Doğrulaması:** Yatay motorlarda varsayılan itki bileşeni buruna (`-Z`), dikeylerde yukarı (`+Y`) yöneltilir; ancak CAD modelinde motor ters takılmış olabileceği için **oyuncunun aşağıdaki panelden görsel olarak onaylaması/düzeltmesi zorunlu tutulur**.

### 3.4. Motor Doğrulama, Numaralandırma ve Üfleme Yönü Arayüzü
* **3D Çift Ok Gösterimi (Sıfır Kafa Karışıklığı):** Seçili motorun üzerinde:
  * **Mavi Akış Oku + Animasyonlu Jet Çizgisi:** `Suyu Üflediği Yön` (pervanenin suyu ittiği akıntı yönü).
  * **Yeşil Kalın Kuvvet Oku:** `+PWM (>1500 µs) verildiğinde aracı ittiği/götürdüğü yön` (`Ters yöne kuvvet`).
  * Üstlerinde büyük **`M1 .. M8`** 3B numara rozetleri.
* **Kontrol Satırları:**
  * `[M# Sıra Değiştir (1..12)]` | `[Tip: Mitras / Utras / T200 / T500 / M100 / Özel]`
  * **`[⇄ Üfleme Yönünü Ters Çevir (180°)]`** | `[90° Eksene Çevir (X/Y/Z)]` | `[İnce Açı: Pitch/Yaw °]`
  * `[Pervane Dönüş: CW / CCW]` | **`[▶ 3D Üfle Test Et]`** (tıklandığında pervane 2 sn döner, mavi su jeti efekti çıkar!)
  * Üst yardımcı buton: **`[🔢 ArduSub Standart Sırasıyla Otomatik Numaralandır]`** (yatayları köşe kadranına göre M1..M4, dikeyleri M5..M8 olarak sıralar).

---

## 4. Atölye 2. Sekmesi: Yazılım ve ArduSub Firmware (`.param` / `.hex` / `.bin`) Doğrulama Motoru

Oyuncu kendi özel aracını ekledikten sonra Atölye üst çubuğundaki **`[2. YAZILIM & ARDUSUB FİRMWARE]`** sekmesine geçer. Kullanıcının gerçek hayatta Pixhawk’a yüklediği **`.param`**, **`.hex`** veya **`.bin`** (ve `.apj` / SD kart DataFlash `.BIN`) dosyalarının tamamı desteklenir.

### 4.1. Desteklenen Firmware & Parametre Girişleri (`ardusub_firmware_analyzer.py`)

```mermaid
flowchart LR
    F["Kullanıcı Dosyası"] --> EXT{"Uzantı / Sihirli Bayt"}
    EXT -- ".param / .parm" --> P["QGC TSV / MP CSV Parametre Çözücü"]
    EXT -- ".hex (Intel HEX)" --> H["Kayıt Doğrulama + Düz Flash İmajı"]
    EXT -- ".apj (ArduPilot JSON)" --> A["Base64 + zlib Açma -> Flash İmajı"]
    EXT -- ".bin (Flash)" --> B["ARM Cortex-M Vektör Kontrolü (0x0800...)"]
    EXT -- ".BIN (0xA3 0x95 Log)" --> L["DataFlash FMT/PARM Kayıt Çıkarıcı"]
    H --> R["ARM Thumb-2 + VFPv4 setup_motors() Tarayıcı"]
    A --> R
    B --> R
    P --> V["Birleşik ArduSub Konfigürasyonu (Matris + SERVO/MOT + PID)"]
    L --> V
    R --> V
```

#### A) QGC / MissionPlanner `.param` / `.parm` Dosya Çözücü
Hem QGroundControl’ün 5 sütunlu TSV biçimini (`sysid\tcompid\tPARAM\tVALUE\tTYPE`) hem MissionPlanner `PARAM,VALUE` biçimini okur ve şu kritik parametre gruplarını çıkarır:
* **Şasi & Motor Yönü:** `FRAME_CONFIG` (`0..7`), `MOT_1_DIRECTION` .. `MOT_12_DIRECTION` (`+1` / `-1`).
* **Fiziksel Pixhawk Pin Eşleşmesi (`SERVO1..16_FUNCTION` & `REVERSED`):** ArduPilot’ta `33..40` arası değerler `Motor1..Motor8`, `82..85` arası değerler `Motor9..Motor12` çıkışlarını ifade eder! Örneğin kullanıcı `SERVO5_FUNCTION = 38` ve `SERVO6_FUNCTION = 37` yapmışsa motorların pin bazında yer değiştirdiğini veya `SERVO1_REVERSED = 1` yapıldığını otomatik yakalar.
* **Kontrol & Güvenlik:** `ATC_ANG_*`, `ATC_RAT_*`, `PSC_POSZ_*`, `PSC_VELZ_*`, `JS_GAIN_*`, `BTN0..15_FUNCTION`, `BATT_LOW_VOLT`, `BATT_CAPACITY`, `FS_LEAK_ENABLE`, `FS_PILOT_INPUT`.

#### B) Derlenmiş Pixhawk Firmware İmajı Çözücü (`.hex` / `.bin` / `.apj`)
Harici ek program kurulumu gerektirmeyen saf Python **ARM Cortex-M + VFPv4** analiz modülü şu adımları izler:
1. **Flash İmajını Kurma:**
   * **`.hex` (Intel HEX):** `:LLAAAATT[DD..]CC` satırlarını checksum kontrolüyle çözer; `0x04` (Extended Linear Address — örn. `0x08004000`) bloklarını birleştirerek bellek imajını oluşturur.
   * **`.apj`:** ArduPilot JSON konteynerinden `board_id` bilgisini okur ve Base64 + `zlib` sıkıştırmasını açar.
   * **`.bin`:** ARM Cortex-M vektör tablosunu doğrular (`Initial SP` SRAM aralığında `0x20000000..0x24100000`, `Reset_Handler` Thumb biti tek ve Flash içinde `0x08000001..0x08200000`).
2. **Firmware Kimlik & Kart Tespiti:** `.rodata` içinden `"ArduSub V..."` sürüm dizesini, git commit hash’ini ve kart adını (`Pixhawk1 / fmuv2 / fmuv3 / CubeOrange / CubeBlack / SpeedyBeeF405Wing / Navigator`) okur. Kullanıcı yanlışlıkla `ArduCopter` veya `ArduPlane` firmware’i seçmişse **anında kırmızı uyarıyla durdurur**.
3. **ARM Thumb-2 VFPv4 `AP_Motors6DOF::setup_motors()` Motor Matrisi Çıkarımı:**
   * `arm-none-eabi-gcc` Hard-Float ABI (`AAPCS-VFP`) altında her `add_motor_raw_6dof(motor_num, roll, pitch, yaw, throttle, forward, lateral, test_order)` çağrısı `r1 = motor_num`, `r2 = test_order` ve **`s0..s5` kayan nokta yazmaçlarına `[roll, pitch, yaw, throttle, forward, lateral]`** değerlerini yükleyip aynı `BL <target>` adresine atlar.
   * Çözümleyici, ikili kodda en az **30+ ardışık benzer `BL`** içeren `setup_motors()` fonksiyonunu bulur; çağrılardan hemen önceki `VMOV.F32 Sd, #imm8` (`±0.25, ±0.5, ±1.0`), `VLDR.32 Sd, [PC, #offset]` (literal pool’dan okunan `0.707107f`, `0.866f`, özel ağırlıklar), `VNEG.F32` ve `VMOV` komutlarını simüle ederek firmware içine gömülü **tüm frame matrislerini (özellikle `SUB_FRAME_VECTORED`, `VECTORED_6DOF` ve `SUB_FRAME_CUSTOM = 7`)** çıkarır!
   * Her çıkarılan matris tabloda **% Doğruluk Güven Seviyesi** ile gösterilir ve istenirse **.hex/.bin + .param ikilisi aynı anda** yüklenebilir (*`.hex/.bin` özel matris tablosunu, `.param` ise `FRAME_CONFIG`, `MOT_k_DIRECTION`, `SERVOn_FUNCTION` ve PID’leri sağlar*).
4. **DataFlash Uçuş Kaydı (`.BIN`):** Pixhawk SD kartındaki gerçek bir havuz/deniz testi logu (`0xA3 0x95` başlıklı) atıldığında `PARM` kayıtlarından o dalıştaki tüm parametreleri otomatik çeker.
5. **Kaynak / Betik Desteği (Opsiyonel):** Mevcut `AP_Motors6DOF.cpp` (`add_motor_raw_6dof(...)`) ve `.lua` (`Motors_6DoF:add_motor(...)`) dosyaları da desteklenir; tablodan elle de düzenlenebilir.

---

### 4.2. 7 Maddeli "3D Fizik × ArduSub Yazılım" Otomatik Doğrulama Motoru (`ardusub_validator.gd`)

ArduSub gövde eksen konvansiyonu (**+X İleri, +Y Sancak/Sağ, +Z Aşağı**) ile Godot’daki CAD motor verisi (**-Z İleri, +X Sağ, +Y Yukarı**) önce ortak NED gövde uzayına çevrilir:

$$\mathbf{f}_j^{\text{NED}} = \begin{bmatrix} -d_{j,z} \\ d_{j,x} \\ -d_{j,y} \end{bmatrix}, \qquad \mathbf{r}_j^{\text{NED}} = \begin{bmatrix} -(p_{j,z} - g_z) \\ p_{j,x} - g_x \\ -(p_{j,y} - g_y) \end{bmatrix}, \qquad \boldsymbol{\tau}_j^{\text{NED}} = \mathbf{r}_j^{\text{NED}} \times \mathbf{f}_j^{\text{NED}}$$

Buradan fiziksel CAD etki matrisi $W_{\text{CAD}} \in \mathbb{R}^{6 \times N}$ ve yazılımdaki pin/yön çarpanlarıyla birleşen efektiv ArduSub matrisi çarpılarak **6×6 Kapalı Çevrim Sistem Kazanç Matrisi $G$** elde edilir:

$$G_{6 \times 6} = W_{\text{CAD}} \cdot D_{\text{pin/dir}} \cdot M_{\text{ArduSub}}$$

Burada $G$'nin sütunları yazılımdan gelen saf `[Roll, Pitch, Yaw, Throttle(+Up), Forward, Lateral]` komutlarına karşılık 3B araç üzerinde oluşan gerçek `[Roll, Pitch, Yaw, Fx_Fwd, Fy_Right, -Fz_Up]` kuvvet/torklarını temsil eder. Doğrulama motoru aşağıdaki **7 kontrolü** otomatik çalıştırır:

1. **Kontrol 1 — Firmware Türü, Motor Sayısı ve `SERVO_FUNCTION` Pin Eşleşme Denetimi:**
   * Yanlış otopilot (`ArduCopter`), eksik/fazla motor sayısı (`CAD: 8 motor`, `Firmware FRAME_CONFIG=1: 6 motor` uyuşmazlığı) ve `SERVO1..16_FUNCTION` içindeki `33..44` motor çıkışlarının pin çakışması veya yer değişimi tespit edilir.
2. **Kontrol 2 — Ana Eksen İşaret / Ters Motor Denetimi (Diagonal $G_{kk} > 0$):**
   * Yazılımda `Forward +1` komutu verildiğinde 3B araç gerçekten **ileri (-Z Godot)** mi itiliyor yoksa geri mi gidiyor? `Yaw +1` sağa mı çeviriyor? `Throttle +1` yukarı mı kaldırıyor? Ters çıkan her eksende **hangi motorların (`M1..MN`) ve hangi `MOT_k_DIRECTION` / `SERVOk_REVERSED` parametresinin ters olduğu** nokta atışı raporlanır.
3. **Kontrol 3 — Eksenler Arası Kaçak / İstenmeyen Savrulma & Pitch Kaçışı (Off-Diagonal $\frac{|G_{ik}|}{|G_{kk}|}$):**
   * Saf `Forward`, `Lateral` veya `Throttle` komutunda diğer eksenlere taşan tork/kuvvet oranı ölçülür (`> %12 UYARI`, `> %28 KRİTİK HATA`).
   * Örnek çıktı: *"⚠️ `Lateral (+1)` komutunda `%31` istenmeyen `Yaw` dönmesi var — arka motorlar `CoG`’ye öndekilerden daha yakın. Önerilen düzeltme: M3 ve M4 `Lateral` çarpanını `1.0` yerine `0.78` yapın!"*
4. **Kontrol 4 — Ölü Eksen veya Yetersiz Serbestlik Derecesi (`Rank(W_CAD)` vs `Rank(G)`):**
   * CAD modeldeki motorlar 6 serbestlik derecesini fiziksel olarak sağlayabiliyorken yazılım matrisinde örneğin `Pitch` sütununun tamamen `0` bırakılması veya fiziksel olarak dikey eksenle kontrol edilemeyen bir torkun yazılımda aktif edilmesi yakalanır.
5. **Kontrol 5 — İleri-Geri İtki Asimetrisi Testi (T200 / Mitras / Utras Gerçek Pervane Eğrisi):**
   * Çift yönlü fırçasız motorlar ileri yönde `%100` (`5.25 kgf`) verirken geri yönde ortalama `~%78` (`4.10 kgf`) itki üretir. Doğrulayıcı, yazılım simetrik `±1.0` çarpan gönderdiğinde gerçek sualtı motorlarında oluşacak yunuslama/kayma kaymasını hesaplar.
6. **Kontrol 6 — CW / CCW Pervane Karşı-Tork Dengesi:**
   * Düz gidiş ve dalış sırasında aynı anda çalışan motorların `spin_dir` toplamının ($\sum s_j |u_j|$) sıfıra yakın olup olmadığını denetler; dengesiz pervanelerde kendi ekseninde dönme uyarısı verir.
7. **Kontrol 7 — Kütle/Atalet Uyumlu PID ve Failsafe Parametre Kontrolü:**
   * Yüklenen `.param` içindeki `BATT_LOW_VOLT` (örneğin 4S bataryalı araçta 6S eşiği `19.8 V` kalmışsa anında failsafe uyarısı), `FS_LEAK_ENABLE`, `FS_PILOT_INPUT`, `PSC_POSZ_P` ve `ATC_ANG_*` kazançlarını CAD aracın gerçek kütlesi ve eylemsizlik tensörüyle kıyaslar.

---

### 4.3. Atölye 2. Sekmesi Arayüz Tasarımı, Canlı Sanal Test ve Dışa Aktarım

```text
+---------------------------------------------------------------------------------------------------+
| [1. MEKANİK & CAD TASARIM]   [● 2. YAZILIM & ARDUSUB FİRMWARE (.param/.hex/.bin)]   [▶ SUYA İNDİR]|
+-------------------------------+-----------------------------------+-------------------------------+
| DOSYA YÜKLE & ÇÖZÜMLE         | CANLI 3D FİZİK x YAZILIM TESTİ    | DOĞRULAMA & MATRİS DÜZENLEYİCİ|
|                               |                                   |                               |
| [📁 .param/.hex/.bin Yükle]   |    (3B Araç + Net Vektör Oku)     | M1..M8 ArduSub Faktör Tablosu |
| Dosya: arducustom_v3.hex      |                                   | M# | Rll|Pit|Yaw|Thr|Fwd|Lat  |
| Kart : CubeOrange (ArduSub4.1)|  M1 [████░░░░] 1710us (+İleri)    | M1 | 0.0|0.0|+1 |0.0|+1 |-1   |
| + Param: custom_rov.param     |  M2 [████░░░░] 1710us (+İleri)    | M2 | 0.0|0.0|-1 |0.0|+1 |+1   |
| FRAME_CONFIG: 7 (CUSTOM)      |  M3 [░░░████░] 1290us (-Geri)     | ...                           |
|                               |                                   |                               |
| Sürüş Mikseri Modu:           | Sanal Çubuk Komutu Gönder:        | --- 7 MADDELİ RAPOR ---       |
| (●) Birebir Yüklediğim Matris | [İleri +1] [Geri] [Yana +1]       | [PASS] Kart & 8 Motor Uyumlu  |
| ( ) ROVLab Oto RPI Mikser     | [Yukarı +1] [Yaw +1] [Pitch +1]   | [PASS] Tüm Eksen İşareti Doğru|
|                               |                                   | [WARN] Fwd'da %14 Pitch Kaçışı|
| Hazır ArduSub Şablonları:     | Net Çıktı: Fx=+14.2kgf, Tz=-0.1Nm | [✨ Matrisi Otomatik İyileştir]|
| [Vectored 6DoF] [Heavy 8DoF]  | [▶ Suda Yüklediğim Matrisle Test] | [📤 Dışa Aktar: .param/.cpp]  |
+-------------------------------+-----------------------------------+-------------------------------+
```

> [!IMPORTANT]
> **"Birebir ArduSub Matrisi ile Suda Sür" Özelliği:** [thruster_mixer.gd](scripts/physics/thruster_mixer.gd) içine eklenecek `use_custom_ardusub_matrix` modu seçildiğinde, ROVLab kendi otomatik pseudoinverse mikserini devre dışı bırakır ve suda **birebir kullanıcının `.hex/.bin/.param` dosyasından çıkan matris ve motor yönleriyle** motorları sürer. Yani yazılımınızda ters bir motor veya yanlış eksen çarpanı varsa araç suda gerçekten kontrolden çıkar — hatayı daha havuza/denize inmeden yakalarsınız!

**Çift Yönlü Kod & Parametre Dışa Aktarımı:** Doğrulanan veya otomatik iyileştirilen matris tek tıkla:
1. **`custom_verified.param`** (QGroundControl’e yüklemeye hazır `FRAME_CONFIG`, `MOT_k_DIRECTION`, `SERVOn_FUNCTION`, önerilen PID’ler)
2. **`AP_Motors6DOF_custom.cpp`** (ArduSub kaynak kodundaki `SUB_FRAME_CUSTOM` bloğuna birebir yapıştırılacak `add_motor_raw_6dof(...)` C++ satırları)
3. **`custom_motors.lua`** (Pixhawk/Navigator SD kartının `APM/scripts/` klasörüne atılacak hazır Lua betiği) olarak dışa aktarılır.

---

## 5. Araç Garajım (Kalıcı Hangar), QGC Canlı Senkronizasyon ve `.rov.json` v3 Veri Şeması

Şu an kaydedilen `.rov.json` tasarımları [main_menu.gd](scripts/ui/main_menu.gd) ve [dive_hud.gd](scripts/ui/dive_hud.gd) içindeki araç listesine otomatik düşmemektedir. v3 güncellemesiyle `user://designs/*.rov.json` ve `res://designs/*.rov.json` klasörleri açılışta otomatik taranarak **"Araç Garajım"** rafına eklenecek ve seçildiğinde gerçek **QGC / BlueOS Cockpit** ([mavlink_params.gd](scripts/network/mavlink_params.gd)) parametreleri de özel araçla canlı eşitlenecektir.

### `.rov.json` v3 Şema Örneği
```json
{
  "format": "rovlab_v3",
  "design_name": "KUSTOM-8-MITRAS",
  "cad_file_path": "C:/CAD/my_rov_assembly.step",
  "cad_orientation": { "bow_axis": "-Z", "up_axis": "+Y", "z_up_to_y_up": true },
  "optimization": {
    "batch_static_hull": true,
    "compound_collider": true,
    "hidden_part_names": ["M3x12_Vida_01", "Mitras_Stator_1", "Pixhawk_PCB"],
    "part_overrides": {
      "Kopuk_Blok": { "material": "foam", "density": 450.0, "role_physics": "WETTED_EXTERIOR", "render_visible": true },
      "Pixhawk_PCB": { "material": "acrylic_tube", "density": 1400.0, "role_physics": "ENCLOSED_MASS_ONLY", "render_visible": false }
    }
  },
  "thruster_clusters": [
    {
      "motor_number": 1,
      "model": "MITRAS",
      "housing_parts": ["Mitras_Nozul_1"],
      "propeller_part": "Mitras_Pervane_1",
      "spin_dir": 1
    }
  ],
  "ardusub_software": {
    "mixer_mode": "custom_ardusub",
    "source_firmware": "ardusub_custom_v41.hex",
    "source_param": "kustom8.param",
    "frame_config": 7,
    "servo_functions": [33, 34, 35, 36, 37, 38, 39, 40],
    "motor_matrix_nx6": [
      [0.0, 0.0, 1.0, 0.0, 1.0, -1.0]
    ],
    "imported_params": {
      "PSC_POSZ_P": 1.65,
      "BATT_LOW_VOLT": 20.4
    }
  }
}
```

---

## 6. Dosya Bazlı Uygulama Haritası, Faz Sıralaması ve Otomatik Test Planı

### 6.1. Yeni Oluşturulacak ve Güncellenecek Dosyalar

| Durum | Dosya Yolu | Sorumluluk |
| :--- | :--- | :--- |
| **Yeni** | `scripts/tools/ardusub_firmware_analyzer.py` | `.param/.parm`, Pixhawk `.hex/.bin/.apj`, DataFlash `.BIN`, `.cpp/.lua` ayrıştırma ve ARM Thumb-2 + VFPv4 `setup_motors()` matris çıkarımı |
| **Yeni** | `scripts/cad/cad_optimizer.gd` | 3 katmanlı parça ayıklama, 14-ışın iç parça testi, 9.5 cm motor kümeleme, nozul eksen SVD, mesh batching & bileşik hitbox |
| **Yeni** | `scripts/physics/ardusub_validator.gd` | NED tork/kuvvet dönüşümü, $G = W_{\text{CAD}} \cdot D \cdot M$ 7’li çapraz kontrol, otomatik matris iyileştirici ve `.param/.cpp/.lua` çıktı üretici |
| **Yeni** | `scripts/workshop/cad_optimization_modal.gd` | Yükleme sonrası gizlenen parça özet penceresi, kategori filtreleri ve 3B fare üstü vurgulama |
| **Yeni** | `scripts/workshop/ardusub_software_tab.gd` | Atölye 2. Sekme arayüzü, `N × 6` tablo editörü ve canlı 6-DoF sanal joystick testi |
| **Güncelle** | [step_to_glb.py](scripts/tools/step_to_glb.py) | STEP alt montaj transform zinciri (`MAPPED_ITEM`) ve anlamlı düğüm adlarının `.glb`’ye aktarımı |
| **Güncelle** | [cad_importer.gd](scripts/cad/cad_importer.gd) | Islak hacim (`CoB`) vs iç kütle (`CoG`) rol ayrımı, eksen çevirici ve pervane alt-mesh ayrımı |
| **Güncelle** | [rov_config.gd](scripts/core/rov_config.gd) | `rovlab_v3` JSON şeması, `MITRAS` / `UTRAS` motor ön tanımları ve özel `N × 6` matris alanı |
| **Güncelle** | [thruster_mixer.gd](scripts/physics/thruster_mixer.gd) | Özel ArduSub matrisiyle doğrudan sürüş (`use_custom_ardusub_matrix`) ve otomatik RPI arasında anlık geçiş |
| **Güncelle** | [rov_vehicle.gd](scripts/physics/rov_vehicle.gd) | Birleştirilmiş statik CAD mesh’i + dönen CAD pervaneleri + çoklu `ConvexPolygonShape3D` bileşik çarpışma |
| **Güncelle** | [workshop_controller.gd](scripts/workshop/workshop_controller.gd) | Yükleme öncesi performans uyarısı, 2 sekmeli düzen, tek tık küre motor yakalama, mavi/yeşil oklar, numara sihirbazı |
| **Güncelle** | [mavlink_params.gd](scripts/network/mavlink_params.gd) | İçe aktarılan `.param` ayarlarının QGC / BlueOS Cockpit ile anlık senkronizasyonu |
| **Güncelle** | [main_menu.gd](scripts/ui/main_menu.gd) ve [dive_hud.gd](scripts/ui/dive_hud.gd) | `user://designs/*.rov.json` **"Araç Garajım"** otomatik listeleme ve hızlı araç seçimi |

### 6.2. Uygulama Fazları (Antigravity IDE İş Sırası)
1. **Faz 1 — `.STEP` Optimizasyon & İç-Parça Gizleme Hattı:** `step_to_glb.py` montaj transformu + `CADOptimizer` (vida, rotor/stator, 14-ışın kapalı kart tespiti + ıslak hacim/iç kütle hesabı) + Ön Uyarı Bandı & Onay Penceresi.
2. **Faz 2 — Motor Kümeleme, Numara & Üfleme Yönü Paneli:** `Mitras/Utras/T200` kümeleme (`9.5 cm` + tek tık küre yakalama), nozul ekseni SVD, mavi üfleme / yeşil itki okları, ArduSub otomatik numaralandırma ve CAD pervane dönüşü + mesh batching.
3. **Faz 3 — Pixhawk Firmware & `.param` Analiz Motoru:** `ardusub_firmware_analyzer.py` (`.param`, Intel `.hex`, `.bin`, `.apj`, DataFlash `.BIN`, Thumb-2 VFP `setup_motors()` çıkarımı + 30+ satır sentetik & gerçek test binary doğrulaması).
4. **Faz 4 — Atölye 2. Sekme & 7’li Fizik × Yazılım Doğrulama:** `ardusub_validator.gd`, `ardusub_software_tab.gd`, `ThrusterMixer` özel matris yürütme modu ve `.param / .cpp / .lua` dışa aktarımı.
5. **Faz 5 — Araç Garajım, QGC Senkronizasyonu ve Uçtan Uca Otomatik Testler:**
   * [run_tests.gd](tests/run_tests.gd) içine çok parçalı STEP vida/iç-kart gizleme, nozul+pervane tek motora kümeleme, ıslak `CoB` vs iç `CoG` doğruluğu ve özel matris çapraz testleri.
   * `tests/test_custom_vehicle_pipeline.py` ile örnek `.param`, sentetik ARM Thumb-2 `.hex` / `.bin` ve hatalı ters motor senaryolarının %100 otomatik doğrulanması.
