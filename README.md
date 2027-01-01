# ROVLab — Taktik Sualtı ROV Simülatörü & Araç Mühendislik Platformu

**ROVLab**, hem yüksek gerçekçilikli sualtı görev simülasyonu hem de yeni ROV araç tasarımları için üretim öncesi mühendislik test platformudur. Tamamı **Siyah / Kızıl Kırmızı / Fosfor Yeşili** taktik cam-kokpit tasarım diline sahiptir.

---

## Öne Çıkan Özellikler

* **Fossen 6-DoF Hidrodinamik Fizik Motoru (120 Hz):** Anizotropik ek su kütlesi (Added Mass), Munk hidrodinamik momenti ve Coriolis-Merkezcil kuplaj, CoD (Direnç Merkezi) kaynaklı eğim torku, hücum açısı kaldırma kuvveti, derinliğe bağlı sentetik köpük sıkışması, ezilme derinliği hasarı, J-eğrisi akış hızı itki düşüşü, batarya gerilim ölçeklemesi, CW/CCW pervane karşı-torku, ESC ısınma/soğuma modeli ve Morison denklemli okyanus kablosu (tether) fiziği.
* **Yeniden Dağıtımlı (RPI) 6-DoF İtici Mikser & Canlı PID Ayarı:** Herhangi bir N-motor yerleşimine ve anlık motor arızalarına adapte olan RPI kontrol tahsisi + ArduSub 5 uçuş modu (`MANUEL`, `STABILIZE`, `DEPTH HOLD`, `POS HOLD`, `ALT HOLD — Dip Takip`).
* **Prosedürel PBR Görsel Motoru:** Karbon fiber, fırçalanmış alüminyum, paslı deniz çeliği ve sentetik köpük normal/roughness dokuları; içi boş gerçek profil Kort nozulları, bükülmüş 3 kanatlı pervaneler, hacimsel fener ve güneş ışınları (god-rays), Snell Penceresi su yüzeyi, Voronoi kaustik & kum dalgalı taban, hidrotermal siyah baca dumanları ve yüzme shader'lı 3D balık sürüleri.
* **Sanal Test Havuzu & Mühendislik Dinamometresi (Dyno Lab):** Bollard itki, hidrodinamik direnç/güç poları, maksimum sürat ve menzil eğrisi, 30° yalpa serbest salınım stabilite testi, 1 m Depth-Hold PID basamak tepkisi, tek motor arıza dayanıklılık matrisi ve `.md` / `.csv` dışa aktarım.
* **Açık Deniz, Mothership & USV Tandem Operasyonları:** Liman, adalar, fener, gemi/batık sahaları (`assets/models/open_ocean/`), 4 USV modeli (`blueboat`, `degz_kemi_carrier`, `degz_kemi_jet`, `degz_kemi_utras`), su yüzeyi kaldırma/itki fiziği, hava/zaman döngüsü ve tandem USV-ROV HUD (`usv_tandem_hud.gd`).
* **12 Dalış Ortamı & 10 ROV Modeli:** 5 temel ortam (`baslangic`, `havuz`, `baraj_dalisi`, `atolye`, `abisal_cukur`) + 7 Keşif sahası (`fener_burnu`, `sedef_batigi`, `poyraz`, `ag_koyu`, `mermer_gecidi`, `bazalt`, `sogut_koprusu`); 10 ROV ve 9 refit modeli.
* **Parametrik Araç Builder & CAD Atölyesi (`.STEP`, `.3MF`, `.STL`, `.OBJ`, `.GLB`, `.GLTF`):** Hazır şasi mimarileri, canlı boyutlandırma, CAD'den otomatik hacim/CoB/atalet tensörü/sürüklenme alanı çıkarımı, ArduSub yerleşim eşleştirme, CAD PBR boyayıcı, donanım montaj editörü ve X-simetrik 3D yüzeye bileşen montajı.

---

## Oyunu İndirip Oyna (Hazır Sürüm)

Kurulum yapmadan doğrudan oynamak için bu deponun **Releases** sekmesinden güncel Windows paketini indirin, arşivi çıkarın ve `rovlab.exe` dosyasını çalıştırın.

> Derlenmiş `.exe` / `.pck` dosyaları GitHub'ın 100 MB tek dosya sınırını aştığı için git geçmişinde değil **Releases** altında paylaşılır.

---

## Geliştirici Kurulumu (Kaynak Koddan Çalıştırma)

### Gereksinimler
* **Godot 4.3 (Standard, GDScript)** — [godotengine.org/download/archive/4.3-stable](https://godotengine.org/download/archive/4.3-stable/)
* *(Opsiyonel)* **Python 3.10+** — `.step`/`.stp` CAD dönüştürücü (`scripts/tools/step_to_glb.py`), ArduSub firmware/param analiz aracı (`scripts/tools/ardusub_firmware_analyzer.py`) ve QGC/BlueOS bağlantı testi için
* *(Opsiyonel)* **Blender** — `tools/blender/*.py` betikleriyle 3D araç ve ortam modellerini yeniden üretmek için

### Adımlar
1. Depoyu klonlayın:
   ```bash
   git clone https://github.com/Alpcskn/rov-sim.git
   cd rov-sim
   ```
2. **Godot 4.3**'ü açıp `Import` ile bu klasördeki [`project.godot`](project.godot) dosyasını seçin. (İlk açılışta `.godot/` önbelleği otomatik oluşturulur.)
3. Alternatif olarak Windows'ta doğrudan başlatıcıları kullanabilirsiniz (Godot 4.3'ü `PATH`, `GODOT_PATH` ortam değişkeni veya `tools\Godot_v4.3-stable_win64.exe` konumunda otomatik arar):
   * **Simülatörü Başlat:** [`Baslat_Simulasyon.bat`](Baslat_Simulasyon.bat)
   * **Godot 4.3 Editöründe Aç:** [`Baslat_Editor.bat`](Baslat_Editor.bat)
   * **QGC / BlueOS Cockpit Bağlantı Testi:** [`Test_QGC_Cockpit_Baglanti.bat`](Test_QGC_Cockpit_Baglanti.bat)

### Otomatik Testleri Çalıştırma
```bash
godot --headless --path . -s tests/run_tests.gd
```

---

## Proje Yapısı

```text
assets/menu/        # Ana menü vitrin görseli
assets/models/      # 10 ROV, 4 USV, 9 refit, 12 ortam, 20 açık deniz, aksesuar ve adaptör .glb + dokular
data/               # Ortam, Keşif sahaları ve araç montaj manifest dosyaları (JSON)
designs/            # Örnek özel araç tasarımları (*.rov.json)
sample_cad/         # Test ve demo için örnek CAD dosyaları (.step, .3mf, .stl, .obj)
scenes/             # Godot sahne dosyaları (main_menu_scene, workshop_scene, dive_scene, main)
scripts/            # GDScript çekirdek kodları (fizik, USV, açık deniz, CAD, UI, ağ) + scripts/tools Python yardımcıları
shaders/            # Sualtı, kostik, su yüzeyi, blueprint, balık/yosun ve kokpit shader'ları
tests/              # Headless doğrulama, canlı alt sistem ve QGC/BlueOS bağlantı testleri
tools/blender/      # 3D araç, USV, açık deniz, Keşif ve refit modellerini üreten Python betikleri
```

---

## Kokpit Kontrolleri

| Kontrol | Klavye | Gamepad / Joystick |
| :--- | :--- | :--- |
| İleri / Geri & Yana Kayma | `W`/`S` ve `A`/`D` | Sol Analog |
| Dalış / Çıkış (Heave) | `Space` (Yukarı) / `Shift` (Aşağı) | `R2` / `L2` |
| Dönüş (Yaw) & Pitch/Roll Trim | `Q`/`E`, `T`/`G`, `Z`/`C` (`X` = Sıfırla) | Sağ Analog / `L1` `R1` |
| Newton Kıskaç (Yakala / Bırak / Vana) | `F` | `A` / `×` |
| Uçuş Modları | `1` Manuel, `2` Stabilize, `3` Depth, `4` PosHold, `5` AltHold | Üst Bar |
| Optik Görüş Modu (Optik / ISP / NVG Yeşil / Termal) | `I` | Alt Bar |
| Canlı Telemetri Osiloskopu / 3D İtki Okları | `O` / `B` | Alt Bar / Çekmece |
| FPV ↔ 3. Şahıs Kamera / Işık / 10 cm Lazer | `V` (`F5`) / `L` / `K` | Alt Bar |
| Kokpit Komuta Menüsü / Mühendislik Çekmecesi / CAD Atölyesi | `Esc` / `Tab` / `F10` | Üst Bar |

---

## Bilinen Hatalar, Yol Haritası & Katkı

* Bilinen hata listesi (ilk katkılar için harika bir başlangıç!): [`OYUN_TEST_VE_HATA_RAPORU.md`](OYUN_TEST_VE_HATA_RAPORU.md)
* Mimari ve plan dokümanları: `ROVLAB_*.md`
* Katkı rehberi: [`CONTRIBUTING.md`](CONTRIBUTING.md)
* Lisans: [`LICENSE`](LICENSE) (MIT)
