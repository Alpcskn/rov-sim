# ROVLab — Faz 4 (USV / İDA Su Üstü Bot Modülü) & Faz 5 (Kemi + ROV Ana Gemi / Tandem Operasyonu) Detaylı Mühendislik ve Mimari Tasarım Raporu

> [!IMPORTANT]
> Bu belge yalnızca **mimari tasarım, fizik modelleme ve uygulama yol haritası** niteliğindedir; mevcut ROVLab oyun ve simülasyon dosyalarında **hiçbir değişiklik yapılmamıştır**.
> Plan, mevcut üç ana mühendislik belgesinin doğrudan devamı olarak ve çalışan ROV çekirdeğine **sıfır regresyon** prensibiyle tasarlanmıştır:
> * [ROVLAB_ARAC_EKLEME_VE_ARDUSUB_PLANI.md](ROVLAB_ARAC_EKLEME_VE_ARDUSUB_PLANI.md) (Özel `.STEP` CAD & ArduSub)
> * [ROVLAB_DENGELEME_VE_HIDROSTATIK_FIZIK_RAPORU.md](ROVLAB_DENGELEME_VE_HIDROSTATIK_FIZIK_RAPORU.md) (Hidrostatik Denge, Batarya, ESC, BlueSim)
> * [ROVLAB_ORTAMLAR_GORSELLIK_VE_USV_PLANI.md](ROVLAB_ORTAMLAR_GORSELLIK_VE_USV_PLANI.md) (Jerlov Optik, `OceanCurrentField`, Modüler Donanım)

---

## 1. Yönetici Özeti ve Kapsam

Bu plan iki büyük genişleme aşamasını kapsar:

1. **Faz 4 — Su Üstü Araçları (USV / İDA) Modülü:**
   * Uygulama girişinde **2 ana platform kapısı** (`🤖 ROV — Sualtı Merkezi` | `🚤 USV / BOT — Su Üstü Merkezi`).
   * Gerçek dünya teknik verilerine dayanan **3 yerleşik bot modeli**:
     * **BlueBoat** (*Blue Robotics referans* — yalnızca çift pervaneli `2× M200` katamaran).
     * **Degz Kemi — Utras** (*Degz Robotics referans* — çift `Degz Utras` iticili, yavaş / yüksek torklu / hassas manevra modeli).
     * **Degz Kemi — Jet** (*Degz Robotics referans* — gömme su jeti + yönlendirilebilir nozul + geri itki kepçeli, `15 knot` planing yüksek hız modeli).
   * **Degz Kemi Çift Kamera Sistemi:** Üst direkte **hareketli (`180°` Pan/Tilt) ana FPV kamera** + pruvada **tak-çıkar opsiyonel sabit kamera** (PiP + tek tuş geçiş).
   * Gerçekçi su üstü gemi/tekne fiziği (çok noktalı su hattı kaldırma integrali, metasantrik doğrultma $GM_T$, Froude/planing hidrodinamiği, su jeti vs pervane mekaniği, rüzgâr sürüklemesi, su üstü atmosferi, Kelvin izi & köpük) + **ArduRover** otopilotu & MAVLink (`MAV_TYPE_SURFACE_BOAT = 11`).
2. **Faz 5 (Ön Tasarım & Fizibilite) — Kemi Ana Gemi (Mothership) + ROV Tandem Operasyonu:**
   * Kemi'nin kıç/karın kızak yuvasında bir ROV taşıyıp uzak dalış bölgesine götürmesi, `LOITER` kilidinde ROV'u denize indirmesi, canlı hareketli kablo (tether) çapası + USBL üstten takip ile ROV sürüşüne geçilmesi, görev bitince ROV'un tekrar Kemi'ye alınıp üsse dönülmesi.
   * Faz 4 geliştirilirken **Faz 5'te tek satır mimari söküm olmaması** için eklenecek 5 hazırlık kancası.

---

## 2. Giriş Ekranı ve Uygulama Akış Mimarisi (ROV ↔ USV Çift Kapı)

Mevcut [main_menu.gd](scripts/ui/main_menu.gd) ROV için çok temiz ve dolu bir komuta merkezidir; bot seçeneklerini aynı menüye sıkıştırmak yerine temiz bir **2 katmanlı giriş akışı** tasarlanacaktır:

```mermaid
flowchart TD
    BOOT["Uygulama Acilisi: PlatformLauncherOverlay"] --> SPLIT{"Platform Secimi"}
    SPLIT -->|"1. ROV MERKEZI (Sualti)"| ROV_MENU["MainMenuOverlay (Mevcut ROV Hangari)"]
    SPLIT -->|"2. BOT / USV MERKEZI (Su Ustu)"| USV_MENU["USVMenuOverlay (Yeni Bot Hangari)"]

    ROV_MENU --> ROV_DIVE["Sualti Dalis (ArduSub 6-DoF)"]
    ROV_MENU --> ROV_WS["ROV CAD & Denge Atolyesi"]
    ROV_MENU --> ENV["Ortamlar & Deniz Durumu (F8 - Ortak)"]

    USV_MENU --> USV_SAIL["Su Ustu Seyir (ArduRover 6-DoF)"]
    USV_MENU --> USV_WS["USV Donanim, Batarya & .STEP Bot Atolyesi"]
    USV_MENU --> USV_TANDEM["[Faz 5] Kemi + ROV Tandem Operasyonu"]
    USV_MENU --> ENV

    ROV_MENU <-->|"Ust Bar: Platform Degistir"| USV_MENU
```

### 2.1. Giriş Ekranı (`PlatformLauncherOverlay`) Tasarımı
* **Arka Plan Canlı 3B Sahnesi:** Kamera tam su hattı kesitinde (*over-under split-line* açısı veya yavaş dönen okyanus ufku): su üstünde **Degz Kemi** ve **BlueBoat** dalgalarda salınırken, hemen aşağıda su altında **KOBRA-6 ROV** asılı durur.
* **İki Büyük Seçim Kartı (Aydınlık Frosted-Platinum `CockpitTheme` diliyle):**
  1. **`🤖  ROV // SUALTI ARAÇLARI`**
     * *Alt Başlık:* `6-DoF Sualtı Dalış • ArduSub • 5 Stok ROV + Özel .STEP • 8 Sualtı Görevi`
     * Tıklandığında mevcut [main_menu.gd](scripts/ui/main_menu.gd) ekranına geçiş yapar (**sıfır değişiklik, mevcut tüm ROV akışı %100 korunur**).
  2. **`🚤  BOT / USV // İNSANSIZ SU ÜSTÜ ARAÇLARI`**
     * *Alt Başlık:* `Su Üstü Seyir • ArduRover • BlueBoat & Degz Kemi (Utras / Jet) • Batimetri & [Faz 5] ROV Taşıma`
     * Tıklandığında yeni `USVMenuOverlay` komuta merkezine girer.
* **Ortak Paylaşılan Sistemler:** `[F8]` [environments_panel.gd](scripts/ui/environments_panel.gd) (Beaufort dalga, akıntı, tuzluluk, Seed), `[F9]` [controls_settings.gd](scripts/ui/controls_settings.gd) (Klavye + Joystick profilleri — Bot profili sekmesi eklenir) ve **Dyno Lab** her iki taraftan da erişilebilir.

---

## 3. Referans Araç Tasarımları ve Teknik Özellik Karşılaştırması

Aşağıdaki parametreler doğrudan **Blue Robotics BlueBoat** ve **Degz Robotics Kemi / Utras** gerçek teknik veri sayfaları temel alınarak simülatör fiziğine kalibre edilmiştir:

| Özellik | **Model 1: BlueBoat** *(Blue Robotics Ref.)* | **Model 2A: Degz Kemi — Utras** *(Hassas / Yavaş)* | **Model 2B: Degz Kemi — Jet** *(Hızlı / Planing)* |
| :--- | :--- | :--- | :--- |
| **Gövde Tipi** | İkiz Ponton Katamaran (Geniş, yüksek stabilite) | Tek Gövde (Monohull) Derin-V / Yarı-Planiyer (PE/ABS) | Tek Gövde (Monohull) Derin-V Planing (PE/ABS + Gömme Emiş) |
| **Boyutlar (`L × W × H`)** | `1.20 × 0.93 × 0.46 m` | `1.10 × 0.416 × 0.57 m` | `1.10 × 0.416 × 0.57 m` |
| **Boş / Görev Ağırlığı** | `14.5 kg` boş / `~18.5–29.5 kg` yüklü | `~22.0 kg` boş / `~24.0 kg` görev (`+8 kg` yük) | `~23.0 kg` boş / `~24.5 kg` görev (`+8 kg` yük) |
| **İtki Sistemi** | **`2× M200` Pervaneli** (Açık weedless pervane, diferansiyel) | **`2× Degz Utras` İtici** (Kanallı çift motor, diferansiyel) | **`1× Su Jeti (Waterjet)`** (Yönlendirilebilir nozul ±30° + Reverse Bucket) |
| **Toplam Statik İtki** | `~8.2 kgf` (`~80 N`, 2× 4.1 kgf) | `~14–22 kgf` (limitli/kalibre 2× Utras; yüksek düşük hız torku) | `~24–28 kgf` yüksek debili jet çıkışı |
| **Azami Hız** | **`~3.0 m/s`** (`~6 knot` / `11 km/sa`) | **`~3.8–4.5 m/s`** (`~7.5–8.5 knot` / `14–16 km/sa`) | **`~7.7 m/s`** (**`15 knot`** / `~27.8 km/sa`) |
| **Geri Manevra & Pivot** | Yerinde `360°` tank dönüşü + tam geri | Yerinde `360°` hassas pivot + güçlü geri fren | Gaz açıkken keskin viraj; geri itki kepçesi (~%50 verim), gazsız dümen zayıf |
| **Batarya & Seyir Süresi** | `2–8× 4S Li-Ion` (`532–2128 Wh`, çok uzun menzil) | `6S 30 Ah` değiştirilebilir batarya (`~2.5–3 saat` yavaş seyir) | `6S 30 Ah` değiştirilebilir batarya (`~1.5–2 saat` karma / hızlı tüketim) |
| **Ana Kamera** | Sabit/eğimli yüzey seyir kamerası (direk) | **Üst Direk Hareketli FPV (`180°` Pan + Tilt gimbal)** | **Üst Direk Hareketli FPV (`180°` Pan + Tilt gimbal)** |
| **Opsiyonel Ön Kamera** | Aşağı bakan sualtı/batimetri gözlem podu | **Ön Burun Sabit Geniş Açı Kamera** *(Sök-Tak, sabit eksen)* | **Ön Burun Sabit Geniş Açı Kamera** *(Sök-Tak, sabit eksen)* |
| **Aydınlatma** | Navigasyon fenerleri (İskele kırmızı / Sancak yeşil / Beyaz) | `3000 lümen` ön projektör barı + navigasyon fenerleri | `3000 lümen` ön projektör barı + navigasyon fenerleri |
| **İdeal Kullanım Alanı** | Otonom batimetri haritalama, uzun menzil sensör tarama | Hassas kıyı/liman keşfi, dar alan, **Faz 5 ROV taşıma & `LOITER`** | Hızlı intikal, geniş alan devriye, slalom, yüksek sürat kurtarma |

### 3.1. BlueBoat — 3B Prosedürel Model & Tasarım Detayları
* **Gövde Silüeti:** İki adet uzun, hidrodinamik mavi-antrasit/kırmızı-karbon (ROVLab livery veya orijinal Blue Robotics koyu mavi-beyaz seçeneği) katamaran pontonu, ortada iki çapraz alüminyum kiriş ve orta sensör/batarya havuzu, arkada kıç aynasından suya inen **2 adet `M200` yosun-tutmaz açık pervane**.
* **Katı Kural:** Kullanıcı talebi gereği **BlueBoat yalnızca pervaneli** olacak (su jeti varyantı yok); `M200` motorları `THRUSTER_LIBRARY` içine (`fwd_kgf: 4.10, rev_kgf: 3.10, weedless: true`) eklenecek.
* **Avantajı:** `0.75 m` ponton aralığı sayesinde büyük $GM_T$ stabilitesi; dalgalı denizde (`B3–B4`) sensörleri ve batimetri demetini çok düz tutar.

### 3.2. Degz Kemi — İki Varyant & Çift Kamera Mimarisi
* **Gövde Silüeti:** Gerçek Degz Kemi'nin `110 × 41.6 × 57 cm` oranlarına sadık keskin pruvalı monohull gövde, siyah/kırmızı-antrasit taktik kaplama, üstte su geçirmez kapak, `3000 lümen` ön LED barı, GPS/pusula/RF anten direği ve **üst merkezde yükseltilmiş hareketli FPV kamera kubbesi/kulesi (`y ≈ +0.46 m`)**.
* **İtki Varyantları:**
  1. **`kemi_utras` (Çift Utras Pervaneli — Yavaş & Hassas):** Gövde kıç altında iskele/sancak konumlanmış `2× Degz Utras` kanallı itici. Yüksek torklu, düşük/orta hızda santimetrik kontrol, akıntıya karşı taş gibi `LOITER` kilidi ve sessiz yanaşma için optimize edilir.
  2. **`kemi_jet` (Su Jeti — Hızlı & Planing):** Gövde altında çıkıntısız gömme su emiş ızgarası, kıç aynasında hareketli **vektörel jet nozulu** (sağa/sola gerçek 3B animasyonlu döner!) ve geri gazda yukarıdan kapanan **3B animasyonlu geri itki kepçesi (`Reverse Bucket`)**. `15 knot` (`7.7 m/s`) süratte planing rejimine kalkıp arkasında beyaz su jeti kuyruğu (*rooster tail*) bırakır!
* **Degz Kemi Çift Kamera Sistemi (Birebir İstenen Yapı):**
  * **1. Üst Direk Hareketli FPV Kamera (Varsayılan Ana Görüntü):**
    * Konum: Üst kule zirvesi (`local ≈ (0.0, +0.48, -0.06)`).
    * Hareket: **Yatay Pan `[-90°, +90°]` (`180°` tam tarama!)** + **Dikey Tilt `[-45°, +20°]`** + isteğe bağlı **2-eksen ufuk stabilizasyonu** (bot dalgada `12°` yatarken görüntü ufka paralel kalabilir — gerçek gimbal hissi, `[H]` veya HUD'dan açılıp kapatılabilir!).
    * Kontrol: Klavye yön tuşları (`Oklar`), gamepad sağ D-Pad veya fare sağ-tık sürükle; tek tuşla merkeze (`0°, 0°`) sıfırlama.
    * 3B Görsel: Kamera kafası çevrildikçe Kemi'nin tepesindeki 3B kamera podu da gerçek zamanlı döner!
  * **2. Ön Burun Opsiyonel Sabit Kamera (`aux_bow_camera` — Tak-Çıkar Modüler):**
    * Konum: Pruva baş bodoslama üstü (`local ≈ (0.0, +0.16, -0.50)`, sabit `-6°` suya eğimli, `110°` geniş açı).
    * Hareket: **Tamamen sabit** (pan/tilt yok, doğrudan gövdeye bağlıdır — teknenin dalga üstündeki gerçek baş-kıç vurmasını ve gittiği yönü birebir gösterir).
    * Modülerlik: Atölyede/Hangarda tek tıkla takılıp sökülebilir (tıklandığında burundaki 3B kamera modülü belirir/kaybolur, `+0.18 kg` burun ağırlığı hidrostatik trimi etkiler).
    * **Görüntüleme Modları (`[V]`):**
      1. `Üst Hareketli FPV (Ana)` + (takılıysa) `Ön Sabit Kamera (PiP)` — pilot üst kamerayla kıyıyı/hedefi tararken pruva yolunu küçük pencereden takip edebilir!
      2. `Ön Sabit Kamera (Ana)` + `Üst Hareketli FPV (PiP)` — yüksek hızda Kemi Jet sürerken burundan aksiyon görüşü!
      3. `3. Şahıs Dış Takip Kamerası` + `Üst FPV (PiP)` — botun dalga üstündeki hareketini ve Kelvin izini dışarıdan izleme!

---

## 4. Gerçekçi Bot Mekaniği İçin Fizik ve Hidrodinamik Motor Tasarımı

Su üstü araçlarının "buzda kayan kutu" gibi değil, **gerçek suyun içinde oturan, dalgayı yaran ve itki tipine göre bambaşka karakter veren** tekneler gibi hissettirmesi için 7 temel fizik alt sistemi gereklidir:

```mermaid
flowchart LR
    WAVE["UnderwaterWorld.get_wave_height(x,z,t)"] --> BUOY["1. Cok Istasyonlu Su Hatti Kaldirma (WaterplaneBuoyancy)"]
    CURR["OceanCurrentField (Yuzey 0-6m) + Ruzgar"] --> HYDRO["2. Karina Direnci, Froude Planing & Ruzgar Suruklemesi"]
    CTRL["ArduRover Controller / Pilot"] --> PROP{"3. Itki Tipi"}
    PROP -->|"BlueBoat / Kemi Utras"| DIFF["Diferansiyel Cift Pervane + Kavitasyon"]
    PROP -->|"Kemi Jet"| JET["Vektorel Su Jeti + Reverse Bucket + Emis Ventilasyonu"]
    BUOY --> RB["USVVehicle (RigidBody3D 6-DoF @ 60-120Hz)"]
    HYDRO --> RB
    DIFF --> RB
    JET --> RB
    RB --> FX["4. Kelvin V-Izi, Bow Spray, Rooster Tail, Ses & Lens Damlalari"]
```

### 4.1. Çok İstasyonlu Su Hattı Kaldırma & Metasantrik Doğrultma (`WaterplaneBuoyancySolver`)
ROV'daki tek noktalı batık `CoB` yerine, tekne gövdesi gerçek deniz mimarisine uygun **12–16 hidrostatik hacim istasyonuna** bölünür:
* **BlueBoat (Katamaran):** İskele pontonda `6` + Sancak pontonda `6` = **`12 istasyon`** (`x = ±0.37 m`).
* **Degz Kemi (Monohull V-Gövde):** Omurga hattında `5` + İskele çene (*chine*) `5` + Sancak çene `5` = **`15 istasyon`** (enine V-kesit açısı $\beta \approx 18^\circ$ deadrise!).
* Her fizik adımında her istasyon $(x_i, y_i, z_i)$ için:
  1. Lokal dalga yüksekliği $h_i = h_{\text{wave}}(x_i, z_i, t)$ ve dalga yüzey hızı $\mathbf{v}_{\text{wave},i}$ örneklenir.
  2. Batma derinliği $d_i = \text{clamp}(h_i - (y_i - \frac{H_i}{2}),\; 0,\; H_i)$ bulunur.
  3. **Hidrostatik Kaldırma Kuvveti:** $F_{b,i} = \rho_{\text{su}} \cdot g \cdot V_i(d_i)$ (tuzluluk `1000 / 1025 / 1030 kg/m³` doğrudan `world.get_water_density_kg_m3()` üzerinden gelir — tatlı suda bot `~2.5%` daha derine oturur!).
  4. **Su Yüzeyi Dikey Sönümleme & Dalga Çarpma (*Slamming*):** İstasyon havadan suya ilk girdiğinde ($d_i: 0 \to >0$ ve $v_{y,i} < -0.6\text{ m/s}$) ekstra doğrusal olmayan çarpma sönümü + **su sıçrama partikülü + gövde şapırtı sesi** tetiklenir!
  5. **Doğal Sonuç:** Katamaran BlueBoat'un yüksek $GM_T$'si ve Kemi'nin virajda yatması hiçbir hile kod olmadan otomatik ortaya çıkar.

### 4.2. Froude Rejimi, Kambur Direnci (*Hump Drag*) ve Planing (Savitsky Yaklaşımı)
Özellikle **`Degz Kemi Jet (15 knot)`** ile **`BlueBoat (6 knot)`** arasındaki farkı hissiyat olarak büyüleyici kılan şey Froude sayısıdır:
$$Fr = \frac{v_{\text{fwd}}}{\sqrt{g \cdot L_{\text{wl}}}}$$
($L_{\text{wl}} \approx 1.05\text{ m} \implies \sqrt{g L_{\text{wl}}} \approx 3.21\text{ m/s}$):
* **$Fr < 0.45$ (`0 – 1.4 m/s`, Deplasman Rejimi):** Bot suyun içinde oturur, düşük sürtünme, sakin iz.
* **$Fr \in [0.45,\; 0.95]$ (`1.4 – 3.0 m/s`, Yarı-Planing / Kambur Bölgesi):** Gövde kendi pruva dalgasına tırmanır; dalga yapma direnci pik yapar (**hump drag**), pruva $+5^\circ\text{–}9^\circ$ yukarı kalkar. **BlueBoat** ve **Kemi Utras** bu bölgede/sınırında çalışır.
* **$Fr > 1.05$ (`3.4 – 7.7 m/s`, Tam Planing — Kemi Jet!):** V-karina altında dinamik hidrodinamik kaldırma kuvveti oluşur:
  $$L_{\text{dyn}} = \frac{1}{2}\,\rho\, C_{L,\text{planing}}(\alpha_{\text{trim}}, \beta)\, v_{\text{fwd}}^2\, B_{\text{wl}}^2$$
  Bu kaldırma kuvveti kıç ve orta-ön istasyonları sudan yukarı kaldırır → ıslak alan azalır, sürtünme düşer, pruva trimi şık bir **`+3.5°–5°`** açısına oturur ve **Degz Kemi Jet** su üstünde kayarak `15 knot`'a ulaşır!

### 4.3. Anizotropik Karina/Omurga Yanal Direnci & Viraj Dinamiği
* **Boyuna Direnç ($C_{d,\text{lon}} \approx 0.12\text{–}0.18$)** ile **Yanal Omurga Direnci ($C_{d,\text{lat}} \approx 1.35\text{–}1.90$)** arasında **~10 kat fark** vardır.
* Bu yanal direnç kuvveti `CoG`'nin biraz altında (`y_keel < y_cog`) etki ettiği için, **Kemi Jet** yüksek hızda sağa kırdığında merkezkaç + omurga momenti gövdeyi gerçek bir sürat teknesi gibi **virajın içine doğru yatırır (*inward heel*)**; savrulmadan ray gibi döner!

### 4.4. Pervane (BlueBoat / Kemi Utras) vs Su Jeti (Kemi Jet) İtki Mekaniği

| Mekanik Özellik | **Çift Pervane (`BlueBoat` / `Kemi Utras`)** | **Su Jeti (`Degz Kemi Jet`)** |
| :--- | :--- | :--- |
| **Dönüş Mekaniği** | Diferansiyel itki (`T_sol = thr + steer`, `T_sag = thr - steer`). **Dururken yerinde 360° döner!** | Kıç nozul vektörleme (`F_x = T * sin(δ)`, `F_z = -T * cos(δ)`). **Gaz kapalıyken (`T≈0`) dönüş zayıftır** (hafif hidro-kanatçık etkisi hariç); virajda hafif gaz gerekir! |
| **Geri Vites / Fren** | Motorlar ters döner (~%75 verimli güçlü geri itki) | **Geri İtki Kepçesi (`Reverse Bucket`)** nozulun önüne iner (~%48–55 verim, su öne-aşağı püskürür, ani fren + yavaş geri manevra) |
| **Dalgada Hava Emme** | Pervane kıç dalgasında yüzeye çıkarsa kısmi ventilasyon (`%45` itki düşüşü) | Emiş ızgarası dalga tepesinde havaya çıkarsa **ani su jeti hava emmesi (`%80` itki düşüşü + devir yükselme sesi)**; suya inince `0.35 sn` içinde tekrar basınçlanır |
| **Sığ Su / Yosun / Hayalet Ağ** | Kemi Utras'ta yosun/ağ dolanma riski; BlueBoat `M200` weedless pervane yosuna dirençli | Gövde altı gömme ızgara: **sıfır dış çıkıntı, sığ suda kayaya/yosuna takılmaz!** |

### 4.5. Rüzgâr Sürüklemesi (*Windage*) & Yüzey Akıntısı Birleşimi
* Su altındaki gövde kesiti doğrudan mevcut [ocean_current_field.gd](scripts/world/ocean_current_field.gd) motorunun **0–6 m Yüzey Ekman katmanından** etkilenir.
* Su üstündeki gövde & kamera kulesine (`y > h_wave`) Beaufort şiddetiyle ölçekli **rüzgâr sürükleme kuvveti** ($\mathbf{F}_{\text{wind}} = \frac{1}{2}\rho_{\text{air}} C_{d,a} A_{\text{proj}} |\mathbf{v}_{\text{rel}}|\mathbf{v}_{\text{rel}}$) eklenir. Kemi'nin üst kulesi pruvadan hafif geride olduğu için rüzgârda doğal **weathercocking** (rüzgâra dönme) etkisi oluşur.

### 4.6. Su Üstü Atmosfer, Sonsuz Okyanus Yüzeyi & Görsel/İşitsel Hissiyat
Mevcut [water_surface.gdshader](shaders/water_surface.gdshader) ve [underwater_world.gd](scripts/world/underwater_world.gd) yalnızca sualtı kamerasına göre ayarlıdır. Faz 4'te eklenecek su üstü görsel iyileştirmeleri:
1. **Çift Ortamlı Kamera Atmosferi (`ABOVE_WATER` ↔ `UNDERWATER`):**
   * Aktif kamera su yüzeyinin üstündeyken (`cam.y > h_wave + 0.04`):
     * `underwater_sky.gdshader` anında **gerçekçi açık deniz gökyüzüne** (gündüz mavi-gümüş ufuk + güneş diski, kıyı sıcak pus, gece ay ışıklı yıldızlı lacivert gökyüzü, fırtınada kapalı gri bulut tavanı) döner!
     * Yoğun sualtı sisi kapatılıp yerine **`350 m` uzaklıkta yumuşak deniz ufku pusu** açılır; [cockpit_screen_fx.gdshader](shaders/cockpit_screen_fx.gdshader) sualtı mavi filtresini kapatıp yerine **lens su damlaları (*bow splash droplets*)** uygular!
   * Kamera suya daldığında (ör. Faz 5'te ROV'a geçildiğinde veya BlueBoat sualtı kamerasında) anında mevcut **Jerlov sualtı optiği + Beer–Lambert derinlik kararmasına** geçer.
2. **Geniş Kamera Takipli Okyanus Ağı (`600×600 m`):** `water_surface_mesh` USV'nin XZ konumuna ızgara adımıyla kilitlenerek takip eder (köşe titremesi olmadan sonsuz deniz hissi!), böylece `15 knot` Kemi Jet açık denizde rahatça seyredebilir.
3. **Su Üstü Efektleri:**
   * **Kelvin V-İzi (Wake Ribbon):** Hıza bağlı genişleyen ve sönen V-şeklinde beyaz köpük izi (BlueBoat'ta ikiz ponton çift izi, Kemi'de tek derin-V izi).
   * **Su Jeti Kuyruğu (`Rooster Tail`):** Kemi Jet tam gazda kıçtan fışkıran yüksek hızlı beyaz su sütunu + geri vites kepçesinde yanlara patlayan fren köpüğü.
   * **Pruva Sıçraması (`Bow Spray`) & Dalga Beyaz Köpükleri (`Whitecaps`):** Beaufort `B4–B5`'te dalga tepelerinde beyaz köpük + gövde dalgayı yardıkça yanlara sıçrayan su partikülleri.
   * **Su Üstü Ses Motoru (`USVAudio`):** Çift pervane (BlueBoat/Utras) vs yüksek devirli su jeti pompası (Kemi Jet) + dalga şapırtısı (*hull slap*) + emiş hava emme (*ventilation whine*) + rüzgâr uğultusu.

---

## 5. ArduRover Otopilot, Kontroller ve İşe Yarayabilecek Ek Özellikler

### 5.1. ArduRover Uçuş/Seyir Modları & MAVLink / QGC / BlueOS Entegrasyonu
Mevcut [mavlink_bridge.gd](scripts/network/mavlink_bridge.gd) ve [sitl_json_bridge.gd](scripts/network/sitl_json_bridge.gd) neredeyse birebir yeniden kullanılır:
* `HEARTBEAT` tipi: **`MAV_TYPE_SURFACE_BOAT (11)`**, otopilot: `ARDUPILOTMEGA (3)` (ArduRover).
* **7 ArduRover Modu:**
  1. `MANUAL (0)`: Doğrudan gaz + dümen/diferansiyel kontrol.
  2. `ACRO (1)`: Dönüş hızı (*yaw rate*) kilitli; akıntıda burun kendi kendine savrulmaz.
  3. `STEERING (3)`: Hedef hız + hedef dönüş oranı kontrolü (en rahat manuel sürüş modu!).
  4. `HOLD (4)`: Motorları keser, tekne akıntıyla serbest kalır.
  5. `LOITER (5)`: **GPS + Pusula Konum Kilidi** — akıntı ve rüzgârda burnunu akıntıya çevirip yerinde sabit durur (*Degz Kemi Utras & BlueBoat'ta mükemmel; Kemi Jet'te daire çizerek / periyodik jet vuruşuyla konum tutar!*).
  6. `GUIDED (15)`: Mini-haritada veya QGroundControl'de tıklanan GPS koordinatına otonom gider (L1 rota takip algoritması!).
  7. `AUTO (10)` & `RTL (11)`: Çok noktalı otonom görev rotası ve **Otonom Eve Dönüş (Return-to-Home)**!

### 5.2. Bot Kontrolleri (Klavye + ArduRover Gamepad Haritası)
* **Klavye:** `W/S` İleri-Geri Gaz, `A/D` Sola-Sağa Dönüş, `Ok Tuşları` / `Sağ-Tık Fare` Kemi Üst FPV Pan/Tilt, `C` Kamera Merkeze, `V` Kamera Döngüsü (Üst FPV ↔ Ön Sabit ↔ 3. Şahıs), `L` 3000 lm Fener, `1–7` ArduRover Modları, `M` ARM/DISARM, `G` Otonom Grid/Harita Paneli, `F8` Ortamlar.
* **Gamepad (ArduRover Standardı — `[F9]` içinde ayrı Bot Profili):**
  * Sol/Sağ Çubuk: Gaz & Dümen (tek çubuk veya tank-sürüş / RC araba `RT` Gaz + `LT` Fren/Geri + `Sol Çubuk X` Dümen seçeneği!).
  * Sağ Çubuk (veya D-Pad): Kemi Üst FPV 180° Pan/Tilt!

### 5.3. Oyunu ve Mühendislik Değerini Üst Seviyeye Taşıyacak Ek Özellikler
1. **Canlı Batimetrik Derinlik Haritalama (Bathymetry Heatmap & `.XYZ/.CSV` Export):**
   * BlueBoat veya Kemi'de `Singlebeam / Multibeam` sonar açıkken tekne su üstünde gezdikçe altındaki gerçek [underwater_world.gd](scripts/world/underwater_world.gd) deniz tabanını (kalibrasyon platformu, boru hattı, kanyon, batık!) gerçek zamanlı **renkli izobat derinlik haritasına** boyar! Kullanıcı haritayı `.csv/.xyz` olarak dışa aktarabilir.
2. **Oyun İçi 2B Taktik Harita & Otonom `Survey Grid` (Çim Biçme Makinesi) Planlayıcı:**
   * Haritada dikdörtgen bir bölge çizip tarama aralığı (`5 m / 10 m`) ve seyir hızı seçin → simülatör otomatik paralel rota noktaları üretir, `AUTO` modunda BlueBoat/Kemi tüm alanı kendi kendine tarar ve bitince `RTL` ile iskeleye döner!
3. **4 km RF Sinyal & Video Gecikmesi + Failsafe RTL (Gerçek Degz Kemi Özelliği):**
   * İsteğe bağlı açılabilen gerçekçi link modeli: mesafe arttıkça `RSSI` düşer, büyük engel (offshore platform) arkasında hafif görüntü paraziti/gecikme oluşur; sinyal koparsa **Otomatik `RTL` (Eve Dönüş)** devreye girer!
4. **Su Üstü USV Görev Parkurları (6 Görev):**
   * `USV-00`: Serbest Deniz Seyri & Dalga Testi
   * `USV-01`: Yüksek Hızlı Şamandıra Slalom & Fren Testi (*Degz Kemi Jet 15 knot için biçilmiş kaftan!*)
   * `USV-02`: Otonom Batimetrik Deniz Tabanı Haritalama (*BlueBoat ile Survey Grid — batık ve boru hattının %85'ini tara*)
   * `USV-03`: Boğaz Akıntısında Hassas Yanaşma & `LOITER` (*Kemi Utras ile 0.7 m/s akıntı ve rüzgârda 3 iskele şamandırasında sabit dur*)
   * `USV-04`: Gece Kıyı Keşif & Hedef Tespiti (*3000 lm fener + 180° hareketli üst FPV kamerayla karanlıkta 4 şamandıra/sızıntı işaretle*)
   * `USV-05 [Faz 5]`: Kemi + ROV Uzak Mesafe Batık Kurtarma Operasyonu!
5. **USV Atölye & Dyno Lab Entegrasyonu:**
   * Mevcut Atölye'de **Bot `.STEP` İçe Aktarma** desteği (kullanıcı kendi tasarladığı İDA/USV `.STEP` modelini yükleyip su hattını, batma derinliğini/draft'ını, $GM_T$ stabilitesini, batarya konumunu ve motor/su jeti noktasını yerleştirebilecek!).
   * **USV Dyno Testleri:** Hız vs Direnç (Kambur Direnç / Planing eğrisi), Dönüş Çapı (*Turning Circle*), Zig-Zag Manevra Testi (*Kempf*), Dalga Yalpa Tepkisi (*RAO*) ve Pil Menzil Grafiği (km @ m/s)!
6. **Alabora / Kendini Doğrultma (`Self-Righting`) & Su Alma:**
   * Kemi `B5` fırtınada sert bir yan dalga alıp devrilirse, düşük batarya `CoG` + sızdırmaz üst hacim sayesinde gerçek kurtarma botları gibi kendini yavaşça doğrultabilir (veya kullanıcı `[R]` kurtarma ile düzeltebilir).
7. **Su Üstü HUD (Denizcilik Enstrümanları):**
   * Hız (`knot` + `m/s`), Pusula & `COG` (Course Over Ground — akıntı/rüzgâr sapma açısı!), `SOG`, Batarya & Kalan Menzil (`km`), Anlık Derinlik (Echosounder grafik şeridi), Rüzgâr/Akıntı gülü, Kemi Üst Kamera `Pan/Tilt` açı göstergesi ve Mini-Harita!

---

## 6. Faz 5 Ön Analiz ve Fizibilite: Kemi + ROV Ana Gemi (Mothership) Tandem Operasyonu

Kullanıcının ileri safha hedefi: **Degz Kemi ile bir ROV'u belirlenen açık deniz bölgesine taşıyıp, orada ROV'u denize indirerek ROV sürüşüne devam etmek.**

### 6.1. Mühendislik Fizibilite Kontrolü — Kütle & Boyut Gerçeği
Gerçek dünyadaki sayıları masaya yatıralım:
* **Standart Degz Kemi:** `110 × 41.6 cm`, `24 kg` gövde, **`8 kg` faydalı yük kapasitesi**.
* Mevcut ROV filomuzun kütleleri:
  * **MANTİS-4 (`micro_observer`):** `~5.5 kg`, `26 × 22 × 20 cm` → **Standart Kemi'nin `8 kg` sınırına birebir uyar!**
  * **KOBRA-6 (`bluerov2_std`):** `~11.5 kg`, `45 × 34 × 25 cm` → Standart Kemi için `+3.5 kg` fazla!
  * **ANAKONDA-8 (`bluerov2_heavy`):** `~13.5 kg` → Standart Kemi için `+5.5 kg` fazla!

**Çözüm — İki Gerçekçi Taşıma Konfigürasyonu:**
1. **Standart Degz Kemi + Kompakt/Mikro ROV (`<= 8 kg`, ör. MANTİS-4 veya hafif özel `.STEP` ROV):**
   * Kemi'nin kıç/alt kızak yuvasına (*stern cradle*) kilitlenir. Ek `+5.5 kg` yük Kemi'nin su hattını `~3.5 cm` aşağı çeker ve seyir hızını gerçekçi biçimde `%15–25` düşürür (Kemi Jet yüklüyken planing'e daha geç kalkar; ROV suya inince Kemi hafifleyip tekrar çevikleşir!).
2. **Degz Kemi-Carrier (Yan Denge Şamandıralı / Güçlendirilmiş Kızak Kiti) veya BlueBoat Carrier (`<= 15 kg`):**
   * Kemi'ye tak-çıkar yan destek pontonları (*outrigger kit*) takıldığında veya `15 kg` taşıma kapasiteli **BlueBoat** ana gemi olarak seçildiğinde **KOBRA-6 (`11.5 kg`)** ve **ANAKONDA-8 (`13.5 kg`)** dahi güvenle açık denize taşınıp indirilebilir!

### 6.2. 5 Aşamalı Tandem Operasyon Akışı (`MothershipOpsStateMachine`)

```mermaid
stateDiagram-v2
    [*] --> STOWED_TRANSIT: Kemi + ROV Kizakta Kilitli (Tek Agirlik)
    STOWED_TRANSIT --> DEPLOYING: Hedef Bolgede [F] ROV Indir (Kemi LOITER'a Gecer)
    DEPLOYING --> ROV_ACTIVE_TANDEM: 2.5sn Vinc Salinimi + Kablo Kemi'ye Bagli
    ROV_ACTIVE_TANDEM --> ROV_ACTIVE_TANDEM: [B] Anlik Kemi <-> ROV Kontrol Gecisi
    ROV_ACTIVE_TANDEM --> RECOVERING: ROV Yuzeyde Kemi Kicina (<1.8m) Yanasir [H]
    RECOVERING --> STOWED_TRANSIT: Vinc ROV'u Kizaga Ceker & Kilitler
    STOWED_TRANSIT --> [*]: RTL / Iskeleye Donus (Gorev Tamam)
```

1. **Aşama 1 — `STOWED_TRANSIT` (Yüzey İntikali):**
   * ROV görsel olarak Kemi'nin kıç/karın taşıma kızağında oturur (`rov.freeze = true`, Kemi'nin kütlesine + `CoG`'sine ROV'un gerçek kütlesi dinamik eklenir).
   * Pilot Kemi'yi **Utras** veya **Jet** ile kıyıdan `150–400 m` açıktaki dalış bölgesine (ör. Derin Batık veya Açık Deniz Kulesi) sürer.
2. **Aşama 2 — `DEPLOYING` (Konum Kilidi & Denize İndirme):**
   * Pilot bölgeye ulaşıp **`[F] ROV'u Denize İndir`** dediğinde:
     * Kemi otomatik **`LOITER`** moduna geçerek akıntı ve rüzgârda yerini sabitler.
     * Kıç kilit mandalı açılır, küçük vinç ROV'u `2.5 sn` içinde yumuşakça suya indirir (su sıçraması + kabarcık efekti), ROV'un fiziği (`freeze = false`) devreye girer ve Kemi üzerindeki yük kütlesi anında düşer (Kemi suda gözle görülür biçimde `3–5 cm` yükselir!).
3. **Aşama 3 — `ROV_ACTIVE_TANDEM` (ROV Sürüşü + Canlı Hareketli Kemi Tether Çapası!):**
   * Aktif kontrol ve kamera anında **ROV FPV**'ye (veya 3. şahıs ROV kamerasına) geçer; kamera suya girdiği için ortam otomatik **Jerlov sualtı optiğine** döner!
   * **En Büyük Mühendislik Kazanımı:** [tether_sim.gd](scripts/physics/tether_sim.gd) artık sabit TMS kafesi yerine **Kemi'nin kıçındaki canlı hareketli vinç makarasına (`kemi.get_tether_winch_world()`)** bağlanır!
   * Kemi su üstünde 2 otonom destek modundan birinde çalışır:
     * **`LOITER` (Sabit Çapa):** Kemi indirildiği GPS noktasında akıntıya karşı sabit durur.
     * **`FOLLOW_ROV` (USBL Akustik Üstten Takip):** Kemi, ROV'un su altındaki USBL konumunu takip ederek daima ROV'un `5–10 m` üstünde kalır → **68 m kablo sınırıyla sınırsız yatay menzil!**
   * Pilot istediği an **`[B]` (Araç Değiştir)** ile ROV'u `DEPTH HOLD / POS HOLD`'da bırakıp Kemi'ye geçerek botu başka bir noktaya çekebilir veya Kemi'nin üst FPV kamerasını küçük PiP pencereden izleyebilir!
   * **Çoklu MAVLink (`SYS_ID=1` ROV + `SYS_ID=2` Kemi):** QGroundControl haritasında Kemi su üstünde, ROV hemen altında eşzamanlı görünür!
4. **Aşama 4 — `RECOVERING` (Geri Alma & Kilitleme):**
   * ROV görevini (ör. kara kutu toplama, vana kapatma) bitirip yüzeye çıkar ve Kemi'nin arkasındaki yeşil kılavuz ışıklı yakalama hunisine (`<1.8 m`) yanaşır.
   * **`[H] Kemi'ye Al & Kilitle`**: Vinç kabloyu sarar, ROV (taşıdığı kara kutuyla birlikte!) kızağa çekilip kilitlenir.
5. **Aşama 5 — `RETURN_TO_BASE` (Üsse Dönüş):**
   * Kontrol Kemi'ye döner; pilot manuel veya tek tuşla **`RTL`** ile Kemi'yi ve üzerindeki ROV'u ana iskeleye geri getirir!

### 6.3. Faz 4'te Şimdiden Konulacak 5 "Faz 5 Hazırlık Kancası" (Sıfır Yeniden Yazım!)
Faz 4'ü kodlarken şu 5 küçük mimari kancayı şimdiden eklemek, Faz 5 geldiğinde tüm sistemi **eklenti gibi tek parça oturtmayı** sağlar:

| # | Hazırlık Kancası | Etkilenen / Yeni Dosya | Faz 5'te Sağlayacağı Kazanç |
| :---: | :--- | :--- | :--- |
| **1** | `TetherSim` dinamik çapa düğümü (`anchor_node: Node3D`) | [tether_sim.gd](scripts/physics/tether_sim.gd) | Kablo üst ucu tek satırla sabit TMS'ten hareketli Kemi kıç vincine bağlanır |
| **2** | Çoklu araç odak yöneticisi (`ControlFocus = ROV \| USV \| TANDEM`) | [main.gd](scripts/main.gd) | ROV ve USV aynı `World3D`'de çakışmadan eşzamanlı fizik koşturur; `[B]` ile anında geçiş |
| **3** | `CameraMediumState` (`ABOVE_WATER` ↔ `UNDERWATER`) | [underwater_world.gd](scripts/world/underwater_world.gd) | Kemi (gökyüzü+ufuk) ↔ ROV (Jerlov sualtı) geçişinde sıfır görsel hata |
| **4** | `USVConfig.rov_carrier_bay` veri yapısı | `scripts/core/usv_config.gd` *(Faz 4)* | Kızak lokal konumu, maks. yük (kg), vinç noktası ve kütle ekleme API'si hazır olur |
| **5** | `MAVLinkBridge` çoklu `sys_id` desteği (`SYS_ID=1` ROV, `SYS_ID=2` USV) | [mavlink_bridge.gd](scripts/network/mavlink_bridge.gd) | QGC/Cockpit'te hem Kemi hem ROV aynı anda haritada & telemetride görünür |

---

## 7. Dosya & Modül Mimarisi (Sıfır Çakışma Garantisi)

Mevcut ROV kodunu bozmadan eklenmesi planlanan temiz modül ağacı:

### 7.1. Faz 4 — Yeni Eklenecek Dosyalar
* **Çekirdek & Fizik:**
  * `scripts/core/usv_config.gd` — `USVConfig` (BlueBoat, Degz Kemi Utras, Degz Kemi Jet + özel `.STEP` bot presetleri, kamera/ışık/batimetri donanımları, `rov_carrier_bay`).
  * `scripts/physics/waterplane_buoyancy.gd` — `WaterplaneBuoyancySolver` (12–16 istasyonlu su hattı integrali, $GM_T/GM_L$, dalga slamming).
  * `scripts/physics/usv_propulsion.gd` — `USVPropulsion` (Çift pervane diferansiyel vs vektörel su jeti + reverse bucket + emiş ventilasyonu).
  * `scripts/physics/usv_vehicle.gd` — `USVVehicle` (`RigidBody3D`, Froude/planing hidrodinamiği, rüzgâr sürüklemesi, 2 kamera: hareketli üst FPV gimbal + opsiyonel sabit ön kamera).
  * `scripts/physics/rover_controller.gd` — `RoverController` (ArduRover 7 mod + L1 rota takipçisi + `LOITER` + `RTL`).
* **3B Modeller, Efektler & Ses:**
  * `scripts/models/blueboat_model.gd` — Prosedürel BlueBoat katamaran 3B modeli (`2× M200` pervane, pontonlar, sensör havuzu).
  * `scripts/models/degz_kemi_model.gd` — Prosedürel Degz Kemi 3B modeli (`Utras` çift motor ve `Jet` hareketli nozul+kepçe varyantı, `180°` dönebilen üst FPV kulesi, tak-çıkar ön sabit kamera, `3000 lm` LED bar).
  * `scripts/world/surface_fx.gd` — Kelvin V-izi, su jeti rooster-tail, pruva sıçraması ve lens su damlası FX.
  * `scripts/audio/usv_audio.gd` — Pervane vs Su Jeti pompa sesi, dalga şapırtısı, rüzgâr ve ventilasyon sesi.
* **Harita, Batimetri, Arayüz & Görevler:**
  * `scripts/world/bathymetry_mapper.gd` — Canlı 2B/3B deniz tabanı derinlik haritalama & `.csv/.xyz` dışa aktarım.
  * `scripts/world/usv_mission_manager.gd` — 5 USV görevi + Survey Grid rota üreticisi.
  * `scripts/ui/platform_launcher.gd` — Açılışta 2 kapılı `ROV ↔ USV` seçim ekranı.
  * `scripts/ui/usv_menu.gd` — Bot / USV Komuta Merkezi & Hangarı.
  * `scripts/ui/usv_hud.gd` — Denizcilik HUD'u (knot/m/s, COG/SOG, Kemi Pan/Tilt göstergesi, canlı batimetri mini-haritası, kamera döngüsü, PiP).
* **Faz 5 — Tandem Modülü (Gelecek Aşama):**
  * `scripts/world/mothership_coordinator.gd` — `MothershipOpsStateMachine` (kızak kilitleme, kütle aktarımı, vinç indirme/çekme, canlı Kemi tether çapası, USBL `FOLLOW_ROV` ve `[B]` araç geçişi).

### 7.2. Mevcut Dosyalarda Yapılacak Minimum Dokunuşlar (Faz 4 Uygulandığında)
* [underwater_world.gd](scripts/world/underwater_world.gd) & [water_surface.gdshader](shaders/water_surface.gdshader): `CameraMediumState` (`ABOVE_WATER` / `UNDERWATER`) geçişi + `600×600 m` kamera takipli su yüzeyi + üstten Fresnel/whitecap iyileştirmesi.
* [rov_config.gd](scripts/core/rov_config.gd): `THRUSTER_LIBRARY` içine `M200` eklenmesi (Utras zaten tanımlı!).
* [main.gd](scripts/main.gd): `PlatformLauncherOverlay` açılış yönlendirmesi + `AppDomain` (`ROV` / `USV` / `TANDEM`) kontrol köprüsü.
* [mavlink_bridge.gd](scripts/network/mavlink_bridge.gd): `MAV_TYPE_SURFACE_BOAT (11)` + ArduRover mod eşlemesi.

---

## 8. Önerilen Uygulama Sırası ve Doğrulama Kriterleri

### Faz 4 Uygulama Adımları (5 Aşama)
1. **Faz 4A — Su Üstü Dünya & Fizik Çekirdeği:** `CameraMediumState`, `600×600 m` okyanus, `WaterplaneBuoyancySolver`, `USVPropulsion` (Pervane + Su Jeti + Ventilasyon) ve `USVVehicle`.
   * *Doğrulama:* BlueBoat `6 knot`, Kemi Utras `~8 knot` (360° pivot), Kemi Jet `15 knot` planing + gazsız dönüş testi + tuzluluk `1000 ↔ 1030 kg/m³` draft değişimi.
2. **Faz 4B — 3B Araçlar & Çift Kamera Sistemi:** `BlueBoatModel` + `DegzKemiModel` (Utras & Jet görsel varyantları, `180°` dönebilen üst FPV kulesi, sök-tak sabit ön kamera, 3D animasyonlu jet nozulu & reverse bucket).
   * *Doğrulama:* RTX 4060 GPU ekran görüntüleri — 3 model, hareketli üst FPV dönüşü, ön sabit kamera PiP, Kelvin izi ve rooster tail.
3. **Faz 4C — Giriş Ekranı, USV Menüsü, HUD & Kontroller:** `PlatformLauncherOverlay` (ROV ↔ Bot seçimi), `USVMenuOverlay`, `USVHUD`, Bot klavye/gamepad profili ve `USVAudio`.
   * *Doğrulama:* ROV ↔ USV menü geçişlerinde sıfır sızıntı, tüm 261 mevcut ROV testi hâlâ `%100 PASS`.
4. **Faz 4D — ArduRover Otopilot, Batimetri, Survey Grid & USV Görevleri:** `RoverController` (`MANUAL..RTL`), `BathymetryMapper`, `USVMissionManager` (5 görev) ve MAVLink `SURFACE_BOAT`.
   * *Doğrulama:* `LOITER` rüzgâr/akıntıda konum tutma (`<1.2 m`), `AUTO` Survey Grid rota tamamlama, `RTL` eve dönüş, `.csv` batimetri çıktısı.
5. **Faz 4E — USV Atölye (`.STEP` Bot) & Dyno Lab Entegrasyonu:** Özel bot `.STEP` yükleme, draft/$GM_T$ önizleme ve hız-direnç/dönüş çapı Dyno grafikleri.

### Faz 5 Uygulama Adımları (Tandem / Mothership)
1. **Faz 5A — Kızak Kilidi & Kütle Birleştirme:** Kemi kıç kızağı + opsiyonel outrigger/BlueBoat taşıyıcı + dinamik kütle/draft aktarımı.
2. **Faz 5B — Vinç İndirme, Canlı Hareketli Tether & `[B]` Kontrol Geçişi:** `TetherSim` canlı Kemi bağlantısı + `LOITER / FOLLOW_ROV` üstten destek + `ABOVE_WATER ↔ UNDERWATER` anında kamera/optik geçişi.
3. **Faz 5C — Geri Alma (`RECOVERY`), Çoklu MAVLink (`SYS_ID 1+2`) & Tandem Görevi (`USV-05`).**

---

## 9. Onay Bekleyen 3 Küçük Tasarım Tercihi (Kodlamaya Geçmeden Önce)

1. **Degz Kemi Görsel Renk Paleti:** Kemi'yi gerçek hayattaki gibi **turuncu-siyah / sarı-siyah** yüksek görünürlüklü deniz renginde mi, yoksa ROVLab'ın imza **kırmızı-karbon siyah** taktik renginde mi (veya Hangar'dan tek tıkla renk seçmeli mi) yapalım?
2. **Faz 5'te Hangi ROV'lar Kemi ile Taşınabilsin?**
   * *Gerçekçi sıkı limit:* Standart Kemi'ye yalnızca `≤ 8 kg` ROV'lar (`MANTİS-4` ve hafif özel CAD ROV'lar), `KOBRA-6 / ANAKONDA-8` (`11.5–13.5 kg`) için ise Kemi'ye takılan **Outrigger Taşıyıcı Kiti** veya **BlueBoat Carrier** gereksin.
   * *Esnek simülasyon modu:* İstenirse standart Kemi'de de ağır ROV taşınabilsin ama gövde ciddi şekilde suya gömülüp yavaşlasın.
3. **Önce Faz 4'ü bitirip test edelim, ardından mı Faz 5'e geçelim?** (Önerilen: Evet — önce kaya gibi stabil, bug'sız Faz 4 USV modülünü çıkarıp doğrulayalım, hemen ardından Faz 5 Tandem'i üzerine tertemiz ekleyelim.)
