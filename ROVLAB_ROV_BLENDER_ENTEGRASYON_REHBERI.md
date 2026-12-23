# ROVLab — Blender 3B ROV Filosu Godot 4.3 Entegrasyon Rehberi

> **Belge Amacı:** Bu doküman, `tools/blender/out/` altında üretilip görsel olarak doğrulanmış **5 adet ROV gövdesi, 15 modüler aksesuar, 33 sökülebilir CNC adaptör ve `rov_mount_manifest.json`** varlıklarını Godot 4.3-stable (**Forward Plus**) simülatörüne **sıfır dengeleme ve fizik regresyonu** ile entegre edecek IDE / kodlama ajanı için eksiksiz teknik başvuru kılavuzudur.
>
> **Tarih:** 2026-12-18 · **Hedef Motor:** Godot 4.3-stable (`Forward Plus`, 120 Hz fizik, `gravity = 9.80665 m/s²`, MSAA 2×) · **Durum:** Tasarım doğrulandı, **hiçbir Godot `.gd` / `.tscn` / `.tres` dosyasına henüz dokunulmadı.**

---

## İçindekiler

1. [Kapsam, Altın Kurallar ve Mimari Kararlar](#1-kapsam-altin-kurallar-ve-mimari-kararlar)
2. [En Büyük 5 Kritik Tuzak (İlk Okumada Bilinmesi Gerekenler)](#2-en-buyuk-5-kritik-tuzak-ilk-okumada-bilinmesi-gerekenler)
3. [Dosya Yerleşimi ve Godot 4.3 `.glb` İçe Aktarma (Import) Stratejisi](#3-dosya-yerlesimi-ve-godot-43-glb-ice-aktarma-import-stratejisi)
4. [Poligon Bütçesi ve Ön-İhracat Optimizasyonu (Blender → Oyun-Hazır `.glb`)](#4-poligon-butcesi-ve-on-ihracat-optimizasyonu-blender--oyun-hazir-glb)
5. [5 ROV Kesin Geometri, Düğüm Hiyerarşisi ve Motor/Pivot Tabloları](#5-5-rov-kesin-geometri-dugum-hiyerarsisi-ve-motorpivot-tablolari)
6. [15 Aksesuar, 33 Adaptör ve `rov_mount_manifest.json` (62 Slot) Montaj Kuralları](#6-15-aksesuar-33-adaptor-ve-rov_mount_manifestjson-62-slot-montaj-kurallari)
7. [Materyal ve Shader Eşleştirme Tablosu (Cycles → Godot 4.3 Forward+)](#7-materyal-ve-shader-eslestirme-tablosu-cycles--godot-43-forward)
8. [KRİTİK BÖLÜM: Dengeleme, Hidrostatik ve Fizik Güvenliği (Sıfır Regresyon)](#8-kritik-bolum-dengeleme-hidrostatik-ve-fizik-guvenligi-sifir-regresyon)
9. [Dosya Bazlı Adım Adım Kod Değişiklik Planı ve GDScript İskeletleri](#9-dosya-bazli-adim-adim-kod-degisiklik-plani-ve-gdscript-iskeletleri)
10. [Zorunlu Doğrulama ve `tests/run_tests.gd` Kontrol Listesi](#10-zorunlu-dogrulama-ve-testsrun_testsgd-kontrol-listesi)

---

## 1. Kapsam, Altın Kurallar ve Mimari Kararlar

### 1.1 Kapsam İçi ve Dışı Varlıklar

| Durum | Varlık Grubu | Kaynak Yol (`tools/blender/out/`) | Adet / Boyut |
| :--- | :--- | :--- | :--- |
| **DAHİL** | 5 ROV Gövdesi (motor + kalıcı hardpoint + `Slot_*` dahil) | `kobra6_mitras_std.glb`, `anakonda8_mitras.glb`, `golyat8_utras.glb`, `enginx_mitras.glb`, `mantis4_m100.glb` | 5 dosya · **24.45 MB** (25.637.672 B) |
| **DAHİL** | 15 Standart Modüler Aksesuar | `accessories/acc_*.glb` | 15 dosya · **2.77 MB** (2.904.592 B) |
| **DAHİL** | 33 Sökülebilir CNC Adaptör | `adapters/adp_*.glb` | 33 dosya · **1.04 MB** (1.091.204 B) |
| **DAHİL** | Montaj Manifesti (62 slot) | `rov_mount_manifest.json` | 1 dosya · **37.3 KB** |
| **HARİÇ** | Eski çıplak KOBRA-6 gövdesi | `kobra6_hull_std.glb` (2.303,9 KB) | Motorsuz/slotsuz eski sürüm — **kopyalama!** |
| **HARİÇ** | 4 Degz Kemi USV (su üstü) varyantı | `degz_kemi_{jet,utras,tender,carrier}.glb` | Ayrı bir USV entegrasyon rehberinde ele alınacak |
| **HARİÇ** | BlueBoat / Mothership / `.blend` / `.step` / `.png` | `tools/blender/...` | `tools/blender/.gdignore` arkasında kalacak |

> **Toplam `.glb` paketi:** `28.26 MB` (29.633.468 B). Tüm `.glb` dosyalarının ikili JSON başlıkları doğrulandı: **`StudioFloor` ve stüdyo ışıkları tüm 5 ROV `.glb` dosyasından temiz biçimde dışlanmıştır** (`has_StudioFloor=False`, `has_StudioLights=False`).

### 1.2 İki Aşamalı Altın Strateji (Fizik Bozulmasını Önlemek İçin)

Bu entegrasyon **tek seferde hem görsel hem fiziksel parametre değiştirmek yerine** iki temiz aşamaya bölünmelidir:

- **Aşama 1 — Fizik-Korumalı Görsel Entegrasyon (ÖNERİLEN İLK ADIM / PR-1):**
  - `rov_config.gd` içindeki mevcut `THRUSTER_LIBRARY`, `thrusters[i].position`, `thrusters[i].rotation_deg`, `thrusters[i].model`, `hull_size_hint` ve `hydrostatic_assembly.gd` içindeki `ACCESSORY_SPECS`, `foam_blocks`, `ballast_weights` **DOKUNULMADAN** bırakılır.
  - Sadece 3B görseller (5 ROV + 15 aksesuar + 33 adaptör) native Godot `PackedScene` olarak yüklenir; pervane, kabarcık (`GPUParticles3D`), itki vektör oku, gimbal, LED, sonar başlığı, çeneler ve aktif ön araçlar `.glb` içindeki gerçek düğümlere bağlanır.
  - **Garanti:** `dry_mass_kg`, `displaced_volume_liters`, `cog_offset`, `cob_offset`, `BG_y`, `inertia`, `ThrusterMixer`, `T1–T9`, hover/drive ve `DynoBench` skorları **bit düzeyinde %100 aynı** kalır.
- **Aşama 2 — Motor/Aksesuar Konum & `MITRAS`/`UTRAS` Fizik Kalibrasyonu (OPSİYONEL PR-2):**
  - `config.thrusters` konum/yönlerini Blender `Mount_M*` değerlerine çekme, `T200/T500` → `MITRAS/UTRAS` geçişi, `compute_wake_pairs` eş-eksenli filtresi ve per-ROV `Slot_*` aksesuar fizik konumları (tüm sayısal etkileri ve gerekli balast telafileri [Bölüm 8](#8-kritik-bolum-dengeleme-hidrostatik-ve-fizik-guvenligi-sifir-regresyon)'de hazır verilmiştir).
  - **Kritik Uyarı:** Aşama 2'ye **Aşama 1'de `tests/run_tests.gd` 0 hata ile geçmeden** başlanmamalıdır.

### 1.3 `CADImporter` / `config.cad_file_path` KESİNLİKLE Kullanılmayacak!

5 yerleşik (built-in) ROV `.glb` dosyasını **asla** `config.cad_file_path` üzerinden `CADImporter.load_cad_file()` ile yükleme! Nedenleri:

1. `CADImporter` tüm parçaları tek `ArrayMesh` içinde düzleştirir; `Slot_*` Empty düğümleri, `Mount_M*`, `CameraGimbal` ve `*_Propeller` hiyerarşisi kaybolur.
2. `auto_center = true` gövde orijinini kaydırır (`hull_aabb` ofseti bozulur).
3. `HydrostaticAssemblySolver.solve()` (`scripts/physics/hydrostatic_assembly.gd:544`), `config.cad_file_path` doluysa **basınç tüpünü (`enclosure`) tamamen atlar** (`3.06 L` hacim kaybı!).
4. `ROVVehicle.rebuild_from_config()` (`scripts/physics/rov_vehicle.gd:721`), `config.inertia_override` değerini `ipk * dry_mass_kg` ile ezer ve `rov_vehicle.gd:756` satırında `_gripper_collision.disabled = true` yapar.
5. `WorkshopController` özel CAD optimizasyon panelini (`_parts_section`) açar.

**Doğru Mimari:** `config.cad_file_path == ""` olarak kalır. `BlueROV2Model.build_vehicle(cfg)` içinde yeni bir yardımcı sınıf (`scripts/models/rov_asset_loader.gd`) çağrılır, `.glb` dosyaları Godot 4.3'ün yerel `PackedScene` yükleyicisi (`ResourceLoader.load`) ile yüklenir ve mevcut `Dictionary` sözleşmesi **aynı anahtarlarla** (+ opsiyonel `is_builtin_glb`, `embedded_thrusters`, `slot_nodes`, `tool_rig`, `tether_anchor_local`, `laser_tips`, `aux_cam_lens` anahtarlarıyla) döndürülür. `.glb` dosyası diskte yoksa veya kullanıcı kendi `.STEP/.STL/.OBJ` CAD dosyasını yüklediyse mevcut prosedürel/CAD akışı yedek (fallback) olarak çalışmaya devam eder.

```mermaid
flowchart TD
    A["ROVVehicle.rebuild_from_config(cfg) / WorkshopController._rebuild_preview()"] --> B{"cfg.cad_file_path.is_empty()?"}
    B -- "Hayir (Kullanici CAD)" --> C["CADImporter.load_cad_file() - Mevcut akis"]
    B -- "Evet (Yerlesik ROV)" --> D["BlueROV2Model.build_vehicle(cfg)"]
    D --> E{"ROVAssetLoader.has_builtin_glb(cfg.variant_id)?"}
    E -- "Evet" --> F["ROVAssetLoader.build_builtin_rov(cfg)"]
    E -- "Hayir (Fallback)" --> G["Mevcut prosedurel _build_*_rov(cfg)"]
    F --> H["1. .glb PackedScene instantiate"]
    H --> I["2. Materyal remap (46 PBR) + lamp_lenses override"]
    I --> J["3. Dahili Foam/Ballast/LED/Enclosure senkronu"]
    J --> K["4. Manifest (62 slot) aksesuar + adaptor montaji"]
    K --> L["5. Mount_M* + Propeller + Shroud baglama"]
    L --> M["Dictionary dondur (mevcut sozlesme + embedded_thrusters)"]
```

### 1.4 Varyant ID ↔ Dosya Adı ↔ Manifest Anahtarı Eşleşmesi

> **DİKKAT:** `ENGİN-X`'in `ROVConfig.variant_id` değeri **`"torpedo_hybrid"`** olup `"enginx_rov"` değildir!

| # | Araç Adı | `ROVConfig.variant_id` | `chassis_type` | `.glb` Dosya Adı | Manifest Anahtarı | Kök Düğüm | Slot | Motor |
| :-: | :--- | :--- | :--- | :--- | :--- | :--- | :-: | :-: |
| 1 | **KOBRA-6** | `"bluerov2_std"` | `"open_frame"` | `kobra6_mitras_std.glb` | `"kobra6_mitras_std"` | `KOBRA6_Root` | 16 | 6× Mitras |
| 2 | **ANAKONDA-8** | `"bluerov2_heavy"` | `"heavy_work"` | `anakonda8_mitras.glb` | `"anakonda8_mitras"` | `ANAKONDA8_Root` | 16 | 8× Mitras |
| 3 | **GOLYAT-8** | `"goliath_catamaran"` | `"catamaran"` | `golyat8_utras.glb` | `"golyat8_utras"` | `GOLYAT8_Root` | 16 | 8× UTRAS |
| 4 | **ENGİN-X** | `"torpedo_hybrid"` | `"torpedo"` | `enginx_mitras.glb` | `"enginx_mitras"` | `ENGINX_Root` | 9 | 6× Mitras |
| 5 | **MANTİS-4** | `"micro_observer"` | `"micro_sphere"` | `mantis4_m100.glb` | `"mantis4_m100"` | `MANTIS4_Root` | 5 | 4× M100 |

### 1.5 Koordinat Sistemi Doğrulaması

Blender (`+X` sağ, `+Y` ileri, `+Z` yukarı) → glTF 2.0 (`export_yup = True`) / Godot 4.3 (`+X` sağ, `+Y` yukarı, `-Z` ileri) dönüşümü \((x, y, z)_B \rightarrow (x, z, -y)_G\) tüm 5 ROV, 15 aksesuar ve 33 adaptörde **ihraç sırasında uygulanmıştır**. `rov_mount_manifest.json` içindeki tüm `pos` ve `rot_deg` değerleri **doğrudan Godot koordinatlarındadır** (ekstra eksen döndürmesi yapma!).

---

## 2. En Büyük 5 Kritik Tuzak (İlk Okumada Bilinmesi Gerekenler)

İkili `.glb` dosyaları ve Godot kaynak kodu doğrudan incelenerek yakalanan, **atlandığında anında görsel veya fiziksel bozulmaya yol açan** 5 gizli tuzak:

1. **46 Materyalin 40'ı `.glb` İçinde SAF BEYAZ (`[1, 1, 1, 1]`) ve TEBEŞİR MAT (`roughness = 1.0`) İhraç Edilmiştir!**
   - `tools/blender/rov_common.py` Cycles'ta `ShaderNodeAmbientOcclusion → MixRGB → Base Color` ve `ShaderNodeTexNoise → MapRange → Roughness` bağladığı için Blender'ın glTF 2.0 ihracatçısı tüm prosedürel düğüm zincirini düşürüp `baseColorFactor = [1, 1, 1, 1]` ve `roughnessFactor = 1.0` (0 doku!) yazmıştır.
   - Ayrıca `Ping360_AcousticDome` `alphaMode = "OPAQUE"` (`[0.08, 0.1, 0.12, 1.0]`) olarak çıkmıştır (opak simsiyah görünür).
   - **Çözüm:** [Bölüm 7](#7-materyal-ve-shader-eslestirme-tablosu-cycles--godot-43-forward)'deki eksiksiz **46 materyallik sRGB `MATERIAL_PALETTE` + `PBRMaterials` eşleştiricisini** runtime'da (veya Godot post-import script'inde) mutlaka uygula! (Veya Blender re-export script'iyle sabit renkleri yazdır + yine de `PBRMaterials` dokularını ekle.)

2. **Aksesuar `.glb` Dosyalarında Blender `.001–.004` Ekleri Kalmıştır (Godot Bunları `_` Yapar)!**
   - `acc_rope_cutter.glb`: `RailClamp.001` → Godot'ta **`RailClamp_001`**
   - `acc_cleaning_brush.glb`: `RailClamp.002` → Godot'ta **`RailClamp_002`**
   - `acc_thermal_probe.glb`: `RailClamp.003` → Godot'ta **`RailClamp_003`**
   - `acc_lift_bag_dispenser.glb`: `RailClamp.004` → Godot'ta **`RailClamp_004`**
   - `acc_heavy_arm_5dof.glb`: `JawLeft.001`, `JawRight.001`, `GrabAnchor.001` → Godot'ta **`JawLeft_001`**, **`JawRight_001`**, **`GrabAnchor_001`**
   - **Çözüm:** Asla tam string `find_child("RailClamp")` veya `find_child("JawLeft")` kullanma! Daima önek eşleşmesi (`find_child("RailClamp*", true, false)` / `name == prefix or name.begins_with(prefix + "_")`) kullan.

3. **İki Bağımsız Motor Oluşturma Yolu (Çift T200 Pod Çakışması!)**
   - Hem `ROVVehicle.rebuild_from_config()` (`scripts/physics/rov_vehicle.gd:738-790`) hem de `WorkshopController._rebuild_preview()` (`scripts/workshop/workshop_controller.gd:1952-2004`) ayrı ayrı `BlueROV2Model.build_vehicle(config)` çağırdıktan sonra `config.thrusters` üzerinde dönüp **`BlueROV2Model.build_t200_pod(t)`** üretir!
   - Ayrıca `WorkshopController` (`workshop_controller.gd:2006-2035`), her kamera ve fener için üstüne parlayan yeşil/kırmızı `BoxMesh` ve `CylinderMesh` koyar.
   - **Çözüm:** Her iki dosyada da `def_res.get("is_builtin_glb", false)` kontrolü ekleyip yerleşik motorlara (`Mount_M*`) yeni shroud **ekleme**; yalnızca itki vektör oku ve `GPUParticles3D` kabarcık yayıncısını bağla.

4. **`ENGİN-X` Yanal Tünelleri (`M3`/`M4`) Ters `-Z` İşaretine Sahiptir & `AuxFixedCamera` `Z = 180°` Terstir!**
   - `enginx_mitras.glb` içinde `Mount_M3_FwdLat` ve `Mount_M4_AftLat` yerel `-Z = [-1, 0, 0]` (iskele) yönüne bakar; oysa `rov_config.gd:305-306` `rotation_deg = [0, -90, 0]` (`-Z = [+1, 0, 0]`, sancak) tanımlar. Ok ve kabarcık yönünü `dot(mount_neg_z, cfg_dir) < 0` ise `180°` Y döndürerek hizala!
   - `Slot_AuxCam_Rear` (`rot_deg = [0, 180, 180]`, tüm 5 ROV'da) ve `Slot_AuxCam_Fwd` (`rot_deg = [0, 18, 180]`, 3 ROV'da) U-çatal montajı nedeniyle **180° baş aşağıdır**. `_aux_camera` düğümünü doğrudan bu slota bağlarsan **kamera görüntüsü ters (baş aşağı) çıkar!** Daima `CamLens_Origin` pozisyonunu alıp `looking_at(target, Vector3.UP)` (veya Z roll'u sıfırlayarak) kullan.

5. **`THRUSTER_LIBRARY` İçindeki Mevcut `MITRAS`/`UTRAS` Değerleri Hatalıdır — Direkt Geçiş `KOBRA-6`'yı Batırır!**
   - `rov_config.gd:16-17`: `MITRAS = 6.20 kgf / 0.540 kg / 0.235 L`, `UTRAS = 5.60 kgf / 0.460 kg / 0.215 L` (hem gerçek Degz verilerinin tersi — Mitras >3 kgf, UTRAS ~11 kgf — hem de ağırlık/hacim dengesi `T200`/`T500`'den çok farklı!).
   - Bunlara direkt geçişte `KOBRA-6` **`-0.663 kgf` ile anında batar** ve `T3` testini (`0g balast = +1.611 kgf < 1.80 kgf`) **geçemez**; `GOLYAT-8` ise **`+2.313 kgf` ile mantar gibi yüzeye fırlar**! (Detaylar: [Bölüm 8.4](#84-mitras--utras-thruster_library-tutarsizligi-case-c1-vs-c2).)

---

## 3. Dosya Yerleşimi ve Godot 4.3 `.glb` İçe Aktarma (Import) Stratejisi

### 3.1 Hedef Klasör Yapısı

`tools/` klasörü `.gitignore` içinde ve `tools/blender/.gdignore` Godot taramasından gizlidir. Çalışma zamanında kullanılacak `.glb` ve manifest dosyalarını proje kökünde şu klasörlere **kopyala** (kaynak `.blend`, `.step` ve `tools/blender/out/` dosyalarını silme veya taşıma):

```text
res://
├── assets/
│   └── models/
│       ├── rovs/
│       │   ├── kobra6_mitras_std.glb
│       │   ├── anakonda8_mitras.glb
│       │   ├── golyat8_utras.glb
│       │   ├── enginx_mitras.glb
│       │   └── mantis4_m100.glb
│       ├── accessories/          (15 adet acc_*.glb)
│       └── adapters/             (33 adet adp_*.glb)
└── data/
    └── rov_mount_manifest.json   (62 slot manifesti)
```

> **Kopyalama Komutu (Windows PowerShell 5.1):**
> ```powershell
> New-Item -ItemType Directory -Force assets\models\rovs, assets\models\accessories, assets\models\adapters, data | Out-Null
> Copy-Item tools\blender\out\kobra6_mitras_std.glb, tools\blender\out\anakonda8_mitras.glb, tools\blender\out\golyat8_utras.glb, tools\blender\out\enginx_mitras.glb, tools\blender\out\mantis4_m100.glb assets\models\rovs\
> Copy-Item tools\blender\out\accessories\acc_*.glb assets\models\accessories\
> Copy-Item tools\blender\out\adapters\adp_*.glb assets\models\adapters\
> Copy-Item tools\blender\out\rov_mount_manifest.json data\
> ```
> *(Not: `kobra6_hull_std.glb` ve `degz_kemi_*.glb` kopyalanmamıştır. `.import` dosyaları oluşturulduktan sonra Godot'yu bir kez `--editor --quit` veya editörde açıp import önbelleğini (`.godot/imported/`) üret.)*

### 3.2 Önerilen `.glb.import` Ayarları (Godot 4.3 `scene` Importer)

Tüm 53 `.glb` dosyası için **Import** sekmesinde (veya `.import` dosyasında) şu ayarları doğrula:

| Parametre | Değer | Neden? |
| :--- | :--- | :--- |
| `nodes/root_type` | `"Node3D"` | Hafif kök; `RigidBody3D` zaten `ROVVehicle` |
| `nodes/import_as_skeleton_bones` | `false` | Armature/kemik yok, tüm mafsallar `Node3D` hiyerarşisi |
| `meshes/create_shadow_meshes` | `true` (ROVs/ACC), `false` (ADP/küçük vidalar) | Gölge performansını artırır |
| `meshes/generate_lods` | **`true`** | **Zorunlu!** Özellikle ham STEP motorlarda uzak kamerada FPS'i 3–5× korur |
| `meshes/ensure_tangents` | `true` | `PBRMaterials` triplanar normal map uyumu |
| `meshes/light_baking` | `0` (Disabled) | ROV'lar dinamik hareketli nesnelerdir |
| `skins/use_named_skins` | `false` | Skin yok |
| `animation/import` | `false` | Animasyonlar GDScript ile sürülüyor |
| `materials/extract` | `0` (Keep Internal) | Materyaller `ROVAssetLoader` tarafından `PBRMaterials` ile runtime'da cache'li override edilecek |
| **`_subresources` / physics collider** | **KESİNLİKLE `false` / `NONE`** | `.glb` içinde `StaticBody3D` / `Trimesh` collider oluşursa `ROVVehicle` (`RigidBody3D`) kendi gövdesiyle çarpışır veya çift çarpışma üretir! |
| `gltf/naming_version` | `1` (Godot 4 varsayılanı) | `.` karakterini `_` yapar (`RailClamp.001` → `RailClamp_001`) |
| `gltf/embedded_image_handling` | `1` (Discard/Embed — fark etmez, 0 gömülü doku var) | Tüm `.glb` dosyaları `tex=(False,False,False)` |

> **Önemli `ResourceLoader` İpucu:** `res://assets/models/.../*.glb` dosyalarını oyun başlangıcında veya ilk seçimde **yalnızca 1 kez** `load()` / `ResourceLoader.load()` ile yükleyip `ROVAssetLoader._scene_cache` sözlüğünde tut; her `rebuild_from_config()` çağrısında `packed.instantiate()` yap. **ASLA** `GLTFDocument.new().append_from_file()`'ı her çerçevede/rebuild'de çağırma (250k+ üçgende saniyeler sürer). `headless` testlerde `.godot/imported/` önbelleğinin oluşmuş olması için editörü bir kez çalıştırmak veya `.\tools\Godot_v4.3-stable_win64_console.exe --headless --import` komutunu (Godot 4.3'te desteklenir) çalıştırmak gerekir; `load()` `null` dönerse yedek olarak `GLTFDocument` değil prosedürel fallback'e düş.

---

## 4. Poligon Bütçesi ve Ön-İhracat Optimizasyonu (Blender → Oyun-Hazır `.glb`)

Ham STEP motor (`Mitras.step` ve `UTRAS_site_versiyon.step`) ağları glTF içinde **instanced** (örneklenmiş) olduğu için dosya boyutu küçük (`~6 MB`) görünür; ancak **GPU her karede her motor örneğini ayrı ayrı tarar** (`eval_tris`):

| Dosya | `.glb` Boyutu | Düğüm (`nodes`) | Benzersiz Mesh | Benzersiz Üçgen | **Kare Başı Eval Üçgen** | Optimizasyon Önerisi |
| :--- | :-: | :-: | :-: | :-: | :-: | :--- |
| `kobra6_mitras_std.glb` | 6.452,3 KB | 540 | 269 | 309.170 | **1.245.572** | Mitras 6 parçasını decimate et → **~195k** |
| `anakonda8_mitras.glb` | 6.248,6 KB | 543 | 247 | 300.234 | **1.611.358** | Mitras 6 parçasını decimate et → **~230k** |
| `golyat8_utras.glb` | 6.130,8 KB | 519 | 218 | 282.343 | **1.498.522** | UTRAS 6 parçasını decimate et → **~215k** |
| `enginx_mitras.glb` | 5.226,7 KB | 247 | 96 | 260.522 | **1.177.564** | Mitras 6 parçasını decimate et → **~170k** |
| `mantis4_m100.glb` | 978,5 KB | 168 | 104 | 39.128 | **48.532** | Zaten oyun-hazır (dokunmaya gerek yok) |
| 15 Aksesuar Toplamı | 2.77 MB | — | — | — | **113.472** (tümü birden!) | Sadece `acc_cleaning_brush` (`CB_Tuft_*`, 70 mesh) birleştirilebilir |
| 33 Adaptör Toplamı | 1.04 MB | — | — | — | ~1–4k / adaptör | Zaten oyun-hazır |

**Üçgen Yükünün %90'ı Yalnızca Şu 10 Benzersiz STEP Mesh'indedir:**
- **Mitras:** `Mitras_kucuk_on_burun_step` (54.830), `Mitras_mitras_dıs_govde_05_05_2022_13_step` (46.450), `Mitras_kucuk_arka_burun_step` (40.852), `Mitras_mitras_pervane_10_05_step` (30.683), `Mitras_mitras_pervane_10_05_step_CCW` (30.683), `Mitras_krom-aparat_30_06_step` (7.532). *(Toplam ~180k/motor → ratio `0.10` ile **~18k/motor**!)*
- **UTRAS:** `Utras_buyuk_on_burun` (52.604), `Utras_buyuk_dıs_govde_04_03_2022` (48.365), `Utras_buyuk_arka_burun` (39.950), `Utras_Utras-Pervane` (16.740), `Utras_Utras-Pervane_CCW` (16.740), `Utras_alüminyum_parca` (6.616). *(Toplam ~164k/motor → ratio `0.12` ile **~20k/motor**!)*
- **Not:** `GOLYAT-8`'deki `MainCanister_Alu5in` (15.744 tris) ve `MANTİS-4`'teki `Front_Dome` (4.032 tris) düşük maliyetlidir; `CleaningBrush`'taki 70 ayrı `CB_Tuft_*` fırça kılı (`106` mesh / `14.236` tris) draw-call azaltmak için materyal bazında (`Nylon_Yellow` ve `StainlessSteel_316`) 2 mesh'te birleştirilebilir.

> **Opsiyonel Hızlı Blender 5.3 Optimizasyon Komutu** *(Aşama 1'i önce ham `.glb` ile test edip FPS düşükse — veya doğrudan paketlemeden önce — çalıştır; kaynak `.blend` dosyalarının üzerine YAZMAZ!)*:
> ```python
> # tools/blender/export_game_ready_rovs.py (opsiyonel)
> import bpy, os
> REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
> OUT = os.path.join(REPO_ROOT, "tools", "blender", "out")
> DST = os.path.join(REPO_ROOT, "assets", "models", "rovs")
> TARGETS = [
>     ("kobra6_mitras_std", "KOBRA6_Root", 0.10),
>     ("anakonda8_mitras",  "ANAKONDA8_Root", 0.10),
>     ("golyat8_utras",     "GOLYAT8_Root", 0.12),
>     ("enginx_mitras",     "ENGINX_Root", 0.10),
> ]
> HEAVY_KEYS = ("on_burun", "arka_burun", "govde_05_05", "govde_04_03", "pervane", "Pervane")
> os.makedirs(DST, exist_ok=True)
> for stem, root_name, ratio in TARGETS:
>     bpy.ops.wm.open_mainfile(filepath=os.path.join(OUT, f"{stem}.blend"))
>     done_meshes = set()
>     for obj in bpy.data.objects:
>         if obj.type != "MESH" or not obj.data or obj.data.name in done_meshes:
>             continue
>         if any(k in obj.data.name for k in HEAVY_KEYS):
>             done_meshes.add(obj.data.name)
>             # Paylasilan (instanced) datablock'u tek gecici kopya uzerinde decimate et
>             users = [u for u in bpy.data.objects if u.data == obj.data]
>             tmp = bpy.data.objects.new("_dec_tmp", obj.data.copy())
>             bpy.context.collection.objects.link(tmp)
>             mod = tmp.modifiers.new("Dec", "DECIMATE")
>             mod.ratio = ratio
>             mod.use_collapse_triangulate = True
>             dg = bpy.context.evaluated_depsgraph_get()
>             new_me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
>             new_me.name = obj.data.name + "_LOD0"
>             for u in users:
>                 u.data = new_me
>             bpy.data.objects.remove(tmp, do_unlink=True)
>     # Yalnizca *_Root agacini sec ve .glb olarak kaydet
>     bpy.ops.object.select_all(action="DESELECT")
>     root = bpy.data.objects[root_name]
>     stack = [root]
>     while stack:
>         o = stack.pop(); o.select_set(True); stack.extend(o.children)
>     bpy.ops.export_scene.gltf(
>         filepath=os.path.join(DST, f"{stem}.glb"),
>         export_format="GLB", use_selection=True, export_yup=True,
>         export_apply=False, export_materials="EXPORT",
>     )
> ```
> *(Çalıştırırken `$env:OPTIX_CACHE_PATH = "<repo>\tools\blender\.optix_cache"` ayarla.)*

---

## 5. 5 ROV Kesin Geometri, Düğüm Hiyerarşisi ve Motor/Pivot Tabloları

Tüm koordinatlar ve eksenler **doğrudan Godot 4.3 (`.glb` ihraç sonrası) metre cinsindendir**.

### 5.1 Özet `AABB` Karşılaştırması (Stok `hull_size_hint` vs Gerçek `.glb`)

> **KRİTİK `CollisionShape3D` BULGUSU:** `rov_vehicle.gd:743` satırı `_collision_shape.shape = def_res["collision_shape"]` atar ama **`_collision_shape.position` değerini HİÇ ayarlamaz!** Ayrıca `GOLYAT-8`'in `.glb` yüksekliği `0.4502 m` (merkez `y = +0.0447 m`, üstteki LARS kaldırma kemeri yüzünden) ve `KOBRA-6`'nın `skid_y_bot = -0.136 m` iken merkezi `y = +0.0139 m`'dir. `_collision_shape.position = aabb.get_center()` yapılmazsa araç deniz tabanının **1.4–4.5 cm** içine gömülür veya üstünde yüzer!

| ROV | Stok `hull_size_hint` (m) | `.glb` `min` (m) | `.glb` `max` (m) | `.glb` `size` (m) | `.glb` `center` (m) | `skid_y_bot` | `subskid_y_bot` |
| :--- | :---: | :---: | :---: | :---: | :---: | :-: | :-: |
| **KOBRA-6** | `0.338 × 0.254 × 0.457` | `[-0.1966, -0.1378, -0.2569]` | `[+0.1966, +0.1655, +0.2460]` | `0.3932 × 0.3033 × 0.5029` | `[0.0, +0.0139, -0.0055]` | `-0.136` | **`-0.234`** |
| **ANAKONDA-8** | `0.420 × 0.254 × 0.457` | `[-0.2246, -0.1399, -0.2707]` | `[+0.2246, +0.1672, +0.2620]` | `0.4492 × 0.3071 × 0.5327` | `[0.0, +0.0137, -0.0043]` | `-0.138` | **`-0.236`** |
| **GOLYAT-8** | `0.560 × 0.340 × 0.680` | `[-0.3233, -0.1804, -0.4192]` | `[+0.3233, +0.2698, +0.4060]` | `0.6466 × 0.4502 × 0.8252` | `[0.0, +0.0447, -0.0066]` | `-0.178` | `-0.178` |
| **ENGİN-X** | `0.240 × 0.240 × 0.860` | `[-0.1975, -0.1300, -0.4280]` | `[+0.1975, +0.1382, +0.4760]` | `0.3950 × 0.2682 × 0.9040` | `[0.0, +0.0041, +0.0240]` | `-0.130` | `-0.130` |
| **MANTİS-4** | `0.240 × 0.220 × 0.260` | `[-0.1903, -0.1060, -0.1340]` | `[+0.1903, +0.1155, +0.1640]` | `0.3807 × 0.2215 × 0.2980` | `[0.0, +0.0048, +0.0150]` | `-0.106` | `-0.106` |

> **Önemli `hull_aabb` vs `hull_size_hint` Kuralı:** `rov_vehicle.gd:1234-1245` yüzey batıklığı (`submergence`) ve `rov_vehicle.gd:1109` altimetre başlangıcı `hull_aabb.size.y` kullanır; **`HydrostaticAssemblySolver.solve()` (`hydrostatic_assembly.gd:697`) ise `config.hull_size_hint` kullanır!** Bu yüzden Aşama 1'de `config.hull_size_hint` **DEĞİŞTİRİLMEMELİDİR** (değiştirilirse tüm `KOBRA-6` köpük/balast/sürükleme hesabı ölçeklenir!). `_collision_shape` ise `.glb`'nin gerçek `aabb` değerini (+ `center` ofsetini) kullanır.

### 5.2 Pervane Dönüş Ekseni ve CW/CCW Doğrulaması (32/32 Motor)

Tüm 32 iticide `*_Propeller` Empty düğümü, ebeveyni `Mount_M*` içinde **`[0, 0, 0]`** konumundadır. Altındaki `*_PropMesh` yerel boyutları:
- **Mitras:** `[0.0663, 0.0616, 0.0268]` m (ince eksen = **yerel Z**)
- **UTRAS:** `[0.0931, 0.0904, 0.0410]` m (ince eksen = **yerel Z**)
- **M100:** `[0.0388, 0.0339, 0.0110]` m (ince eksen = **yerel Z**)

Dolayısıyla `rov_vehicle.gd:1071`'deki **`prop.rotate_z(...)` çağrısı 32 motorun tamamında doğrudan doğru eksen etrafında döner!** Ayrıca tüm 32 pervanenin `.glb` içindeki CW/CCW mesh eşleşmesi `rov_config.gd`'deki `spin_dir` dizisiyle **%100 aynıdır** (`+1, -1, +1, -1, +1, -1` [KOBRA-6, ENGİN-X]; `+1, -1, +1, -1, +1, -1, -1, +1` [ANAKONDA-8, GOLYAT-8]; `+1, -1, +1, -1` [MANTİS-4]).

### 5.3 KOBRA-6 (`kobra6_mitras_std.glb` — `KOBRA6_Root`)

- **Motorlar (6× Mitras):**
  | İndeks | Mount Düğümü | Konum `[x, y, z]` | `Mount` Yerel `-Z` | Pervane Pivotu | `spin_dir` | Arıza Shroud Mesh Öneki |
  | :-: | :--- | :---: | :---: | :--- | :-: | :--- |
  | 0 | `Mount_M1_FR` | `[+0.144, -0.015, -0.170]` | `[-0.707, 0, -0.707]` | `M1_FR_Propeller` | `+1` (CW) | `M1_FR_Mitras_mitras_dıs_govde*` |
  | 1 | `Mount_M2_FL` | `[-0.144, -0.015, -0.170]` | `[+0.707, 0, -0.707]` | `M2_FL_Propeller` | `-1` (CCW) | `M2_FL_Mitras_mitras_dıs_govde*` |
  | 2 | `Mount_M3_RR` | `[+0.144, -0.015, +0.170]` | `[+0.707, 0, -0.707]` | `M3_RR_Propeller` | `+1` (CW) | `M3_RR_Mitras_mitras_dıs_govde*` |
  | 3 | `Mount_M4_RL` | `[-0.144, -0.015, +0.170]` | `[-0.707, 0, -0.707]` | `M4_RL_Propeller` | `-1` (CCW) | `M4_RL_Mitras_mitras_dıs_govde*` |
  | 4 | `Mount_M5_VR` | `[+0.107, +0.094, 0.000]` | `[0, +1, 0]` | `M5_VR_Propeller` | `+1` (CW) | `M5_VR_Mitras_mitras_dıs_govde*` |
  | 5 | `Mount_M6_VL` | `[-0.107, +0.094, 0.000]` | `[0, +1, 0]` | `M6_VL_Propeller` | `-1` (CCW) | `M6_VL_Mitras_mitras_dıs_govde*` |
- **Ana Düğümler:**
  - `CameraGimbal` (Empty): `[0.0, 0.022, -0.138]`, ilk eğim `-4°` X.
  - `TetherAnchor` (Empty): **`[0.0, 0.078, +0.222]`** (doğrudan `_tether_lug_local` için kullan!).
  - **Ön Kubbe & Tüpler:** `Tube4_FrontDome` (center `[0, 0.022, -0.1675]`, **`cast_shadow = OFF` yap!**), `Tube4_Acrylic` (`enclosure.material == "aluminum"` olunca `AnodizedAlu_Titanium` override et!), `Tube3_Acrylic` (alt 3" batarya tüpü).
  - **Dahili LED'ler (2×):** `Lumen_LED_L` (`[-0.088, 0.056, -0.224]`, emitter: `Lumen_LED_L_Emitter` @ `[-0.0908, 0.0537, -0.2463]`), `Lumen_LED_R` (`[+0.088, 0.056, -0.224]`, emitter: `Lumen_LED_R_Emitter` @ `[+0.0908, 0.0537, -0.2463]`). *(Not: `Lumen_LED_{L,R}_BarClamp`, `YokeArm_*`, `YokeTop` ve `Lumen_LED_{L,R}_Cable` kardeş düğümdür — fener söküldüğünde gizlemek istersen bu kardeşleri de gizle.)*
  - **Navigasyon/Durum LED'leri:** `NavLED_Port` (`LED_PortRed`), `NavLED_Stbd` (`LED_StbdGreen`), `StatusLED_Amber`, `StatusLED_Green`.
  - **Dahili Köpük (4 adet):** `Foam_FL`, `Foam_FR`, `Foam_AL`, `Foam_AR` (+ `FoamBoss_*`, `Bolt_Foam_*`).
  - **Dahili Balast (4 adet dekoratif):** `Ballast_FL`, `Ballast_FR`, `Ballast_AL`, `Ballast_AR` (+ `Bolt_Ballast_*`).
  - **Kör Tapa (Ping360):** `Ping360_BlankCap` (çocuk: `Ping360_CapDisc`) — `has_sonar == true` olunca **`visible = false` yap!**

### 5.4 ANAKONDA-8 (`anakonda8_mitras.glb` — `ANAKONDA8_Root`)

- **Motorlar (8× Mitras):**
  | İndeks | Mount Düğümü | Konum `[x, y, z]` | `Mount` Yerel `-Z` | Pervane Pivotu | `spin_dir` |
  | :-: | :--- | :---: | :---: | :--- | :-: |
  | 0 | `Mount_M1_FR` | `[+0.172, -0.015, -0.180]` | `[-0.707, 0, -0.707]` | `M1_FR_Propeller` | `+1` |
  | 1 | `Mount_M2_FL` | `[-0.172, -0.015, -0.180]` | `[+0.707, 0, -0.707]` | `M2_FL_Propeller` | `-1` |
  | 2 | `Mount_M3_RR` | `[+0.172, -0.015, +0.180]` | `[+0.707, 0, -0.707]` | `M3_RR_Propeller` | `+1` |
  | 3 | `Mount_M4_RL` | `[-0.172, -0.015, +0.180]` | `[-0.707, 0, -0.707]` | `M4_RL_Propeller` | `-1` |
  | 4 | `Mount_M5_VFR` | `[+0.130, +0.094, -0.082]` | `[0, +1, 0]` | `M5_VFR_Propeller` | `+1` |
  | 5 | `Mount_M6_VFL` | `[-0.130, +0.094, -0.082]` | `[0, +1, 0]` | `M6_VFL_Propeller` | `-1` |
  | 6 | `Mount_M7_VAR` | `[+0.130, +0.094, +0.082]` | `[0, +1, 0]` | `M7_VAR_Propeller` | **`-1`** |
  | 7 | `Mount_M8_VAL` | `[-0.130, +0.094, +0.082]` | `[0, +1, 0]` | `M8_VAL_Propeller` | **`+1`** |
- **Ana Düğümler:**
  - `CameraGimbal`: `[0.0, 0.022, -0.144]`, ilk eğim `-4°` X.
  - `TetherAnchor` (Empty): **`[0.0, 0.076, +0.236]`**.
  - **Ön Kubbe & Tüpler:** `Tube4_Dome` *(KOBRA-6'daki `Tube4_FrontDome`'dan farklı!)*, `Tube4_Acrylic`, `Tube3_Acrylic`.
  - **Dahili LED'ler (2×):** `Lumen_LED_L` (`[-0.105, 0.058, -0.238]`, emitter `Lumen_LED_L_Emitter`), `Lumen_LED_R` (`[+0.105, 0.058, -0.238]`, emitter `Lumen_LED_R_Emitter`). Kardeşler: `Lumen_LED_{L,R}_Clamp`, `YA_*`, `YT`.
  - **Dahili Köpük (6 adet):** `Foam_FL`, `Foam_FR`, `Foam_ML`, `Foam_MR`, `Foam_AL`, `Foam_AR` (+ `FoamAccent_ML/MR`, `FoamBoss_*`).
  - **Dahili Balast (4 adet):** `Ballast_FL`, `Ballast_FR`, `Ballast_AL`, `Ballast_AR`.
  - **Kör Tapa:** `Ping360_BlankCap`.

### 5.5 GOLYAT-8 (`golyat8_utras.glb` — `GOLYAT8_Root`)

- **Motorlar (8× UTRAS):**
  | İndeks | Mount Düğümü | Konum `[x, y, z]` | `Mount` Yerel `-Z` | Pervane Pivotu | `spin_dir` |
  | :-: | :--- | :---: | :---: | :--- | :-: |
  | 0 | `Mount_M1_FR` | `[+0.252, -0.022, -0.284]` | `[-0.707, 0, -0.707]` | `M1_FR_Propeller` | `+1` |
  | 1 | `Mount_M2_FL` | `[-0.252, -0.022, -0.284]` | `[+0.707, 0, -0.707]` | `M2_FL_Propeller` | `-1` |
  | 2 | `Mount_M3_RR` | `[+0.252, -0.022, +0.284]` | `[+0.707, 0, -0.707]` | `M3_RR_Propeller` | `+1` |
  | 3 | `Mount_M4_RL` | `[-0.252, -0.022, +0.284]` | `[-0.707, 0, -0.707]` | `M4_RL_Propeller` | `-1` |
  | 4 | `Mount_M5_VFR` | `[+0.208, +0.128, -0.130]` | `[0, +1, 0]` | `M5_VFR_Propeller` | `+1` |
  | 5 | `Mount_M6_VFL` | `[-0.208, +0.128, -0.130]` | `[0, +1, 0]` | `M6_VFL_Propeller` | `-1` |
  | 6 | `Mount_M7_VAR` | `[+0.208, +0.128, +0.130]` | `[0, +1, 0]` | `M7_VAR_Propeller` | **`-1`** |
  | 7 | `Mount_M8_VAL` | `[-0.208, +0.128, +0.130]` | `[0, +1, 0]` | `M8_VAL_Propeller` | **`+1`** |
- **Ana Düğümler:**
  - `CameraGimbal`: `[0.0, 0.026, -0.236]`, ilk eğim `-6°` X.
  - **Kablo Bağlantısı (`TetherAnchor` YOK!):** `TetherBoot` düğümünü kullan: **`[0.0, 0.104, +0.360]`** (veya sabit fallback `Vector3(0.0, 0.104, 0.360)`).
  - **Ön Kubbe & Tüpler:** `Main_Dome` (center `[0, 0.026, -0.260]`), `MainCanister_Alu5in` (varsayılan alüminyum 5"), `Batt_L_Tube`, `Batt_R_Tube`.
  - **Dahili LED'ler (2×):** `Flood_LED_L` (`[-0.165, 0.078, -0.378]`, emitter `Flood_LED_L_Emitter`), `Flood_LED_R` (`[+0.165, 0.078, -0.378]`, emitter `Flood_LED_R_Emitter`). Kardeşler: `Flood_LED_{L,R}_Clamp`, `YA_*`, `YT`.
  - **Dahili Köpük (6 adet):** `Pontoon_FL`, `Pontoon_FR`, `Pontoon_ML`, `Pontoon_MR`, `Pontoon_AL`, `Pontoon_AR` (+ `PBoss_*`).
  - **Dahili Balast:** **YOK** (sadece 4 boş ray `BallastRail_{Port,Stbd}_{0,1}` + `Slot_Ballast_{FL,FR,AL,AR}`).
  - **Kör Tapa & Yükseltici:** `Ping360_BlankCap` (`Ping360_RiserBase` + `Ping360_RiserCol` `+28 mm` yükseltici üzerinde).
  - **Özel Not:** `Slot_AuxLED_L/R` üzerine `acc_lumen_led.glb` takıldığında **`BarClamp_16` düğümünü GİZLE** (`hide_child: "BarClamp_16"`) ve `adp_lumen_bar23.glb` adaptörünü tak! `Slot_AuxBattery` sancak taraftadır (`x = +0.194 m`).

### 5.6 ENGİN-X (`enginx_mitras.glb` — `ENGINX_Root`, `variant_id = "torpedo_hybrid"`)

- **Motorlar (6× Mitras — 2 kanat + 4 gövde içi tünel):**
  | İndeks | Mount Düğümü | Konum `[x, y, z]` | `Mount` Yerel `-Z` | Stok `rov_config` `-Z` | Pervane Pivotu | `spin_dir` |
  | :-: | :--- | :---: | :---: | :---: | :--- | :-: |
  | 0 | `Mount_M1_SR` | `[+0.156, 0.000, +0.296]` | `[0, 0, -1]` | `[0, 0, -1]` | `M1_SR_Propeller` | `+1` |
  | 1 | `Mount_M2_SL` | `[-0.156, 0.000, +0.296]` | `[0, 0, -1]` | `[0, 0, -1]` | `M2_SL_Propeller` | `-1` |
  | 2 | `Mount_M3_FwdLat` | `[0.000, 0.000, -0.206]` | **`[-1, 0, 0]`** | **`[+1, 0, 0]`** | `M3_FwdLat_Propeller` | `+1` |
  | 3 | `Mount_M4_AftLat` | `[0.000, 0.000, +0.206]` | **`[-1, 0, 0]`** | **`[+1, 0, 0]`** | `M4_AftLat_Propeller` | `-1` |
  | 4 | `Mount_M5_FwdVert` | `[0.000, 0.000, -0.102]` | `[0, +1, 0]` | `[0, +1, 0]` | `M5_FwdVert_Propeller` | `+1` |
  | 5 | `Mount_M6_AftVert` | `[0.000, 0.000, +0.102]` | `[0, +1, 0]` | `[0, +1, 0]` | `M6_AftVert_Propeller` | `-1` |
  *(M3 ve M4'teki ters işaret için: Aşama 1'de `rov_config.gd`'ye dokunma, yalnızca `arrow`/`wash` alt düğümlerini `dot(mount_neg_z, cfg_dir) < 0` ise `180°` Y döndür!)*
- **Ana Düğümler:**
  - `CameraGimbal`: `[0.0, 0.0, -0.366]`, ilk eğim `-2°` X.
  - **Kablo Bağlantısı (`TetherAnchor` YOK!):** `Stern_TethBoot`: **`[0.0, 0.0, +0.446]`**.
  - **Ön Kubbe & Gövde:** `Nose_Dome` (center `[0, 0, -0.393]`), `Center_DryHull` (ana gövde), `Nose_Fairing` (ön kaporta).
  - **Dahili LED'ler (2×):** `Lumen_LED_Port` (`[-0.088, 0.032, -0.338]`, emitter `Lumen_LED_Port_Emitter`), `Lumen_LED_Stbd` (`[+0.088, 0.032, -0.338]`, emitter `Lumen_LED_Stbd_Emitter`).
  - **Dahili Balast (2 adet):** `KeelBallast_L`, `KeelBallast_R`.
  - **Kör Tapa:** Yok (`Ping360` `adp_enginx_ping360_saddle.glb` ile doğrudan `ClampRing_0` üzerine takılır).
  - **Uyumsuz Slotlar:** `Slot_HeavyArm`, `Slot_AuxBattery`, `Slot_AuxCam_Fwd`, `Slot_AuxLED_L/R` **yoktur** (9 slot).

### 5.7 MANTİS-4 (`mantis4_m100.glb` — `MANTIS4_Root`)

- **Motorlar (4× CNC M100):**
  | İndeks | Mount Düğümü | Konum `[x, y, z]` | `Mount` Yerel `-Z` | Pervane Pivotu | `spin_dir` | Arıza Shroud Mesh Öneki |
  | :-: | :--- | :---: | :---: | :--- | :-: | :--- |
  | 0 | `Mount_M1_SR` | `[+0.146, 0.000, +0.088]` | `[0, 0, -1]` | `M1_SR_Propeller` | `+1` | `M1_SR_M100_Shroud` |
  | 1 | `Mount_M2_SL` | `[-0.146, 0.000, +0.088]` | `[0, 0, -1]` | `M2_SL_Propeller` | `-1` | `M2_SL_M100_Shroud` |
  | 2 | `Mount_M3_VR` | `[+0.162, +0.012, -0.008]` | `[0, +1, 0]` | `M3_VR_Propeller` | `+1` | `M3_VR_M100_Shroud` |
  | 3 | `Mount_M4_VL` | `[-0.162, +0.012, -0.008]` | `[0, +1, 0]` | `M4_VL_Propeller` | `-1` | `M4_VL_M100_Shroud` |
- **Ana Düğümler:**
  - `CameraGimbal`: `[0.0, 0.004, -0.084]`, ilk eğim `-4°` X.
  - **Kablo Bağlantısı (`TetherAnchor` YOK!):** `Teth_Boot`: **`[0.0, 0.0, +0.136]`**.
  - **Ön Kubbe & Kabuk:** `Front_Dome` (center `[0, 0.004, -0.108]`), `Shell_UpperGreen` (**2 materyal yüzeyi vardır:** `SyntacticFoam_MantisGreen` [yüzey 0] ve `AnodizedAlu_Gunmetal` [yüzey 1] — bu yüzden `material_override` yerine **per-surface `set_surface_override_material(s_idx, mat)`** kullan!), `Shell_LowerCarbon`.
  - **Dahili LED'ler (2×):** `MicroLED_L` (`[-0.074, 0.036, -0.098]`, emitter `MicroLED_L_Emitter`), `MicroLED_R` (`[+0.074, 0.036, -0.098]`, emitter `MicroLED_R_Emitter`).
  - **Dahili Balast (2 adet):** `KeelW_L`, `KeelW_R`.
  - **Uyumlu Slotlar (yalnızca 5 adet):** `Slot_ScalingLasers`, `Slot_Ping1D`, `Slot_AuxCam_Rear`, `Slot_Ballast_L`, `Slot_Ballast_R`. *(Ön kol, ağır kol, Ping360, DVL, ek batarya, ek LED slotu **yoktur**!)*

---

## 6. 15 Aksesuar, 33 Adaptör ve `rov_mount_manifest.json` (62 Slot) Montaj Kuralları

### 6.1 15 Aksesuar `.glb` Kataloğu ve Gerçek Godot Düğüm İsimleri

Tüm aksesuar `.glb` dosyalarında kök düğüm **tam `[0, 0, 0]`** orijinindedir (doğrudan `Slot_*` düğümünün altına eklenip `transform = Transform3D.IDENTITY` yapılır).

| Dosya | Boyut | Üçgen | Kök Düğüm | Kritik Alt Düğümler (**Godot `.` → `_` sonrası!**) ve Kullanım |
| :--- | :-: | :-: | :--- | :--- |
| `acc_newton_gripper.glb` | 236.1 KB | 9.168 | `NewtonGripper` | `JawLeft` (`+Y` 24°→6°), `JawRight` (`-Y`), `GrabAnchor` (`[0,0,-0.178]`), `RailClamp` |
| `acc_heavy_arm_5dof.glb` | 376.0 KB | 14.484 | `HeavyArm5DoF` | `Joint1_BaseYaw`, `Joint2_ShoulderPitch` (ilk `+20°` X), `Joint3_ElbowPitch` (`-24°`), `Joint4_WristRoll`, `ToolQuickMount`, **`JawLeft_001`**, **`JawRight_001`**, **`GrabAnchor_001`** |
| `acc_rope_cutter.glb` | 176.8 KB | 7.244 | `RopeCutter` | `CutterBlade` (`+Y` 32° → -4° kesme darbesi), `CutAnchor` (`[0.002,0,-0.158]`), **`RailClamp_001`** |
| `acc_cleaning_brush.glb` | 413.6 KB | 14.236 | `CleaningBrush` | `BrushHead_Spin` (`rotate_z` fırçalama), **`RailClamp_002`** *(70 adet `CB_Tuft_*` mesh)* |
| `acc_thermal_probe.glb` | 156.5 KB | 6.412 | `ThermalProbe` | `ProbeTip` (`[0,0,-0.236]`), **`RailClamp_003`** |
| `acc_lift_bag_dispenser.glb` | 200.0 KB | 8.264 | `LiftBagDispenser` | `ReleaseLatch` (`+X` açılma), **`RailClamp_004`** |
| `acc_lift_bag_inflated.glb` | 237.3 KB | 9.288 | `LiftBagInflated` | `ShackleAnchor` (`[0,0,0]`). **ROV'a TAKILMAZ!** Yalnızca `hazards_manager.gd`'de ağır enkazda açılır (`y` yüksekliği `0.607 m`). |
| `acc_ping360_sonar.glb` | 91.4 KB | 3.620 | `Ping360Sonar` | `SonarHead` (`[0,+0.052,0]`, `_process` içinde `rotate_y(delta * 2.8)`) |
| `acc_ping1d_altimeter.glb` | 96.1 KB | 3.536 | `Ping1DAltimeter` | Aşağı (`-Y`) `0.047 m` sarkar. |
| `acc_dvl_a50.glb` | 98.8 KB | 3.788 | `DVLPod` | Aşağı (`-Y`) `0.028 m` sarkar. |
| `acc_scaling_lasers.glb` | 117.4 KB | 4.484 | `ScalingLasers` | `LaserLeft_Tip` (`[-0.05,0,-0.034]`), `LaserRight_Tip` (`[+0.05,0,-0.034]`) |
| `acc_aux_fixed_camera.glb` | 89.7 KB | 3.568 | `AuxFixedCameraPod` | `CamLens_Origin` (`[0,0,-0.033]`). **Önemli:** `Slot_AuxCam_Rear/Fwd` `Z=180°` terstir! |
| `acc_lumen_led.glb` | 138.4 KB | 5.156 | `LumenLightPod` | `BarClamp_16` (`GOLYAT-8`'de gizle!), `LightEmitter_Origin` (`[0,0,-0.03]`), **`LumenCore_Emitter`** (benzersiz `material_override`!) |
| `acc_aux_battery_tube.glb` | 369.2 KB | 15.668 | `AuxBatteryTube` | Üst kelepçeler `y = 0`, merkez `y = -0.046 m`, taban `y = -0.091 m`. |
| `acc_ballast_weight.glb` | 39.3 KB | 1.552 | `BallastWeight` | `33×20×57 mm` (merkez `y = 0`, taban `-0.009 m`). 200 g referans; kütle ölçeği `clampf(pow(mass_kg / 0.20, 1.0/3.0), 0.55, 1.85)`. |

### 6.2 Özel Montaj ve Oyun İçi Etkileşim Kuralları

1. **Adaptör Konumlandırma (`adapter_glb`):** `rov_mount_manifest.json` içinde bir slotta `adapter_glb != null` ise, adaptör **slota DEĞİL, doğrudan ROV kök düğümüne (`*_Root`)** `adapter_pos` ve `adapter_rot_deg` ile eklenir! *(Örn. `adp_subskid_kobra6.glb` için `adapter_pos = [0, 0, 0]`, `adp_dvl_bar16_kobra6.glb` için `[0, -0.12, 0.19]`.)*
2. **Aktif Ön Araç Değişimi (`ROVToolManager` ↔ `ROVVehicle`):**
   - `scripts/tools_rov/rov_tool_manager.gd:11-17` enum sırası: `0: GRIPPER`, `1: LIFT_BAG`, `2: ROPE_CUTTER`, `3: CLEANING_BRUSH`, `4: THERMAL_PROBE`.
   - `scripts/main.gd:721`'de `tool_mgr.set_tool(tool_id)` çağrıldığında ayrıca `rov.set_active_front_tool(tool_id)` çağır:
     - `gripper_type == "none"` ise: ön araç gösterme (yalnızca `GRIPPER` değil, tüm 5 araç için kullanıcı "Yok" seçmişse veya `Slot_FrontTool` yoksa gizle; ancak görev akışı `full_offshore_kit` veya `newton` açıkken çalışır).
     - `gripper_type == "newton"` ise: `Slot_FrontTool` üzerinde 5 `.glb` arasında geçiş yap (`RailClamp*` **GÖRÜNÜR**).
     - `gripper_type == "heavy_arm_5dof"` ise: `Slot_HeavyArm` üzerinde `acc_heavy_arm_5dof.glb` (+ `adp_heavy_arm_lbracket.glb`) sabit kalır. `tool_id == 0 (GRIPPER)` iken ağır kolun kendi `JawLeft_001` / `JawRight_001` çeneleri kullanılır; `tool_id ∈ {1,2,3,4}` iken `JawLeft_001` ve `JawRight_001` gizlenir, ilgili araç `.glb`'si **`ToolQuickMount`** altına eklenir ve **`RailClamp*` düğümü GİZLENİR**! *(Alternatif hızlı yol: `HeavyArm5DoF` çeneleri sabit kalıp sadece `tool_id ∈ {1..4}` için `ToolQuickMount` altına eklenebilir.)*
3. **Araç Animasyonları:**
   - `GRIPPER`: `JawLeft` / `JawRight` `rotation_degrees.y` `24.0` (açık) ↔ `6.0` (kapalı) — mevcut `rov_vehicle.gd:1057-1060` zaten yapıyor! *(Not: `HeavyArm5DoF` çeneleri başlangıçta `±22°`, `NewtonGripper` `±20°` — sorunsuz.)*
   - `ROPE_CUTTER`: Kesim anında `CutterBlade.rotation_degrees.y` `32.0 → -4.0 → 32.0` (0.18 s tween).
   - `CLEANING_BRUSH`: Fırçalama basılıyken (`action_progress` artarken) `BrushHead_Spin.rotate_z(delta * 28.0)`.
   - `LIFT_BAG`: Fırlatma anında `ReleaseLatch.rotation_degrees.x` `0.0 → 48.0`.
4. **Şişmiş Kaldırma Balonu (`scripts/world/hazards_manager.gd:385-405`):**
   - `SphereMesh` (`dome`) ve `CylinderMesh` (`strap`) yerine `acc_lift_bag_inflated.glb` örnekle.
   - `ShackleAnchor` orijini `(0, 0, 0)` olduğundan satır 386'yı **`bag_root.position = Vector3(0.0, sz.y * 0.5, 0.0)`** olarak güncelle (`+ 0.55` kaldırılır, yoksa balon enkazın 55 cm üstünde havada uçar!).
   - Şişme animasyonunda mevcut `bag_root.scale` (`0.25 → 1.0`) yerine `1.0` değerini koruyabilir veya ağır enkazda daha heybetli görünmesi için `0.25 → 1.45` (yaklaşık `0.88 m` boy, eski `SphereMesh` ile eşdeğer) kullanabilirsin.
5. **`AuxFixedCamera` Ters Görüntü Çözümü:**
   ```gdscript
   # Slot_AuxCam_Rear (rot=[0,180,180]) ve Slot_AuxCam_Fwd (rot=[0,18,180]) icin:
   var lens_node: Node3D = _find_node_prefix(aux_cam_inst, "CamLens_Origin")
   if lens_node != null:
       var lens_local: Vector3 = _visual_root.to_local(lens_node.global_position)
       var fwd_local: Vector3 = (_visual_root.global_transform.basis.inverse() * (-lens_node.global_transform.basis.z)).normalized()
       # Dikey (-Y) bakista gimbal-lock onlemek icin Vector3.FORWARD fallback'i kullan
       var up_hint: Vector3 = Vector3.FORWARD if absf(fwd_local.y) > 0.96 else Vector3.UP
       _aux_camera.position = lens_local + fwd_local * 0.008 # lens caminin 8 mm onunde
       _aux_camera.basis = Basis.looking_at(fwd_local, up_hint)
   ```
   *(Not: `aux_camera.preset` → slot eşleşmesi: `"downward"` → `Slot_AuxCam_Down`, `"rear_tether"` → `Slot_AuxCam_Rear`, `"gripper_close"` → `Slot_AuxCam_Fwd`. Eğer araçta ilgili slot yoksa — örn. `MANTİS-4`'te `downward` — `Slot_AuxCam_Rear`'a düş veya serbest `config.accessories.aux_camera.position` kullan.)*
6. **Ek LED'ler (`config.lights[2..5]`):**
   - `lights[0..1]` → ROV'un dahili 2 ön fenerine bağlanır (`Lumen_LED_L/R`, `Flood_LED_L/R`, `Lumen_LED_Port/Stbd`, `MicroLED_L/R`).
   - `lights[2..3]` → Eğer ROV'da `Slot_AuxLED_L/R` varsa (`KOBRA-6`, `ANAKONDA-8`, `GOLYAT-8`) **ve** kullanıcı ışığın konumunu varsayılan ön-yan konumdan elle sürüklemediyse (veya `full_offshore_kit` seçiliyse) `Slot_AuxLED_L/R` üzerine `acc_lumen_led.glb` tak (`GOLYAT-8`'de `BarClamp_16.visible = false` + `adp_lumen_bar23.glb`!).
   - `inspection_kit` alt-zemin ışıkları (`Alt-Sol/Alt-Sağ LED`, `-85°`) veya kullanıcı tarafından serbest eklenen `lights[4..5]` için `acc_lumen_led.glb` örneğini `lights[i].position` ve `rotation_deg` konumunda (`BarClamp_16.visible = false`) spawn et.
   - `SpotLight3D` ve volümetrik ışık konisini (`rov_vehicle.gd:819-841`) `LightEmitter_Origin` / `*_Emitter` düğümünün `1.2 cm` önüne yerleştir ki fener çerçevesi (`Bezel`) kendi `SpotLight3D`'sini gölgelemesin!
7. **`Slot_ScalingLasers` (`ENGİN-X` ve `MANTİS-4` `rot=[0, 0, 180]`):**
   - `Z = 180°` dönüşü `LaserLeft_Tip` ve `LaserRight_Tip` düğümlerinin X işaretini değiştirir ama her ikisi de `-Z` ileri bakar ve aralarındaki mesafe hâlâ tam `0.100 m`'dir. Işınları `tip.global_position` + `-tip.global_transform.basis.z` yönünde atarsan sorunsuz çalışır.
8. **`MANTİS-4` ve `ENGİN-X` Kit Uyumluluğu:**
   - `rov_config.gd:574-591`'deki `apply_equipment_kit("full_offshore_kit")`, `micro_observer` için bile `has_sonar = true, has_dvl = true` açar. `tests/run_tests.gd:1047` bu testi `bluerov2_std` üzerinde çalıştırır; yine de `ROVAssetLoader` içinde **slota sahip olmayan bir aksesuar açıksa** o aksesuarın görselini spawn etme (havada yüzmesin!) ve opsiyonel olarak `balance_studio_tab.gd` içinde uyumsuz checkbox'ları `disabled = true` yap (örn. `MANTİS-4`'te `Ping360`, `DVL`, `Ön Kol`, `Ek Batarya`; `ENGİN-X`'te `Ağır 5-DoF Kol`, `Ek Batarya`).

### 6.3 Tüm 62 Manifest Slotu (Tam Referans Tablosu)

<details>
<summary><b>KOBRA-6 (16 slot) — tıklayarak aç</b></summary>

| Slot | `pos` (m) | `rot_deg` | Tür | Adaptör `.glb` @ `adapter_pos` / `rot` | Uyumlu / Özel |
| :--- | :---: | :---: | :--- | :--- | :--- |
| `Slot_FrontTool` | `[0, -0.070, -0.154]` | `[0,0,0]` | permanent | — | 5 ön araç |
| `Slot_HeavyArm` | `[0, -0.058, -0.225]` | `[0,0,0]` | adapter | `adp_heavy_arm_lbracket.glb` @ `[0,-0.058,-0.225]` | `acc_heavy_arm_5dof` |
| `Slot_Ping360` | `[0, +0.101, -0.118]` | `[0,0,0]` | permanent | — | `acc_ping360_sonar` · **`blank: Ping360_BlankCap`** |
| `Slot_DVL` | `[0, -0.101, +0.232]` | `[0,180,0]` | adapter | `adp_dvl_bar16_kobra6.glb` @ `[0,-0.120,+0.190]` | `acc_dvl_a50` |
| `Slot_Ping1D` | `[-0.102, -0.083, -0.156]` | `[0,0,0]` | adapter | `adp_ping1d_bar16_fwd.glb` @ `[-0.102,-0.120,-0.190]` | `acc_ping1d_altimeter` |
| `Slot_ScalingLasers` | `[0, +0.056, -0.234]` | `[0,0,0]` | adapter | `adp_laser_bar15.glb` @ `[0,+0.085,-0.234]` | `acc_scaling_lasers` |
| `Slot_AuxCam_Rear` | `[0, +0.124, +0.194]` | `[0,180,180]` | adapter | `adp_auxcam_rear_kobra6.glb` @ `[0,+0.0915,+0.194]` | `acc_aux_fixed_camera` *(Z=180°!)* |
| `Slot_AuxCam_Down` | `[+0.102, -0.096, +0.156]` | `[-90,0,0]` | adapter | `adp_auxcam_bar16_aft.glb` @ `[+0.102,-0.120,+0.190]` | `acc_aux_fixed_camera` |
| `Slot_AuxCam_Fwd` | `[+0.102, -0.090, -0.168]` | `[0,18,180]` | adapter | `adp_auxcam_bar16_fwd.glb` @ `[+0.102,-0.120,-0.190]` | `acc_aux_fixed_camera` *(Z=180°!)* |
| `Slot_AuxLED_L` | `[-0.140, +0.037, -0.222]` | `[0,14,0]` | integrated | — | `acc_lumen_led` (`BarClamp_16` açık) |
| `Slot_AuxLED_R` | `[+0.140, +0.037, -0.222]` | `[0,-14,0]` | integrated | — | `acc_lumen_led` (`BarClamp_16` açık) |
| `Slot_AuxBattery` | `[0, -0.13025, +0.008]` | `[0,0,0]` | adapter | `adp_subskid_kobra6.glb` @ `[0,0,0]` | `acc_aux_battery_tube` *(alt `-0.234 m`!)* |
| `Slot_Ballast_FL/FR/AL/AR` | `[±0.144, -0.118, ∓0.128]` | `[0,0,0]` | permanent | — | `acc_ballast_weight` |

</details>

<details>
<summary><b>ANAKONDA-8 (16 slot) — tıklayarak aç</b></summary>

| Slot | `pos` (m) | `rot_deg` | Tür | Adaptör `.glb` @ `adapter_pos` / `rot` | Uyumlu / Özel |
| :--- | :---: | :---: | :--- | :--- | :--- |
| `Slot_FrontTool` | `[0, -0.0705, -0.168]` | `[0,0,0]` | permanent | — | 5 ön araç |
| `Slot_HeavyArm` | `[0, -0.0585, -0.239]` | `[0,0,0]` | adapter | `adp_heavy_arm_lbracket.glb` @ `[0,-0.0585,-0.239]` | `acc_heavy_arm_5dof` |
| `Slot_Ping360` | `[0, +0.101, -0.132]` | `[0,0,0]` | permanent | — | `acc_ping360_sonar` · **`blank: Ping360_BlankCap`** |
| `Slot_DVL` | `[0, -0.102, +0.248]` | `[0,180,0]` | adapter | `adp_dvl_bar17_anakonda8.glb` @ `[0,-0.121,+0.206]` | `acc_dvl_a50` |
| `Slot_Ping1D` | `[-0.118, -0.084, -0.172]` | `[0,0,0]` | adapter | `adp_ping1d_bar17_fwd.glb` @ `[-0.118,-0.121,-0.206]` | `acc_ping1d_altimeter` |
| `Slot_ScalingLasers` | `[0, +0.056, -0.248]` | `[0,0,0]` | adapter | `adp_laser_bar16.glb` @ `[0,+0.086,-0.248]` | `acc_scaling_lasers` |
| `Slot_AuxCam_Rear` | `[0, +0.1245, +0.202]` | `[0,180,180]` | adapter | `adp_auxcam_rear_anakonda8.glb` @ `[0,+0.092,+0.202]` | `acc_aux_fixed_camera` *(Z=180°!)* |
| `Slot_AuxCam_Down` | `[+0.118, -0.096, +0.172]` | `[-90,0,0]` | adapter | `adp_auxcam_bar17_aft.glb` @ `[+0.118,-0.121,+0.206]` | `acc_aux_fixed_camera` |
| `Slot_AuxCam_Fwd` | `[+0.118, -0.090, -0.184]` | `[0,18,180]` | adapter | `adp_auxcam_bar17_fwd.glb` @ `[+0.118,-0.121,-0.206]` | `acc_aux_fixed_camera` *(Z=180°!)* |
| `Slot_AuxLED_L` | `[-0.164, +0.0375, -0.2365]` | `[0,14,0]` | integrated | — | `acc_lumen_led` (`BarClamp_16` açık) |
| `Slot_AuxLED_R` | `[+0.164, +0.0375, -0.2365]` | `[0,-14,0]` | integrated | — | `acc_lumen_led` (`BarClamp_16` açık) |
| `Slot_AuxBattery` | `[0, -0.132, +0.008]` | `[0,0,0]` | adapter | `adp_subskid_anakonda8.glb` @ `[0,0,0]` | `acc_aux_battery_tube` *(alt `-0.236 m`!)* |
| `Slot_Ballast_FL/FR/AL/AR` | `[±0.172, -0.119, ∓0.156]` | `[0,0,0]` | permanent | — | `acc_ballast_weight` |

</details>

<details>
<summary><b>GOLYAT-8 (16 slot) — tıklayarak aç</b></summary>

| Slot | `pos` (m) | `rot_deg` | Tür | Adaptör `.glb` @ `adapter_pos` / `rot` | Uyumlu / Özel |
| :--- | :---: | :---: | :--- | :--- | :--- |
| `Slot_FrontTool` | `[0, -0.099, -0.288]` | `[0,0,0]` | permanent | — | 5 ön araç |
| `Slot_HeavyArm` | `[0, -0.087, -0.359]` | `[0,0,0]` | adapter | `adp_heavy_arm_lbracket.glb` @ `[0,-0.087,-0.359]` | `acc_heavy_arm_5dof` |
| `Slot_Ping360` | `[0, +0.157, -0.205]` | `[0,0,0]` | permanent | — | `acc_ping360_sonar` · **`blank: Ping360_BlankCap`** |
| `Slot_DVL` | `[0, -0.140, +0.372]` | `[0,180,0]` | adapter | `adp_dvl_bar24_golyat8.glb` @ `[0,-0.155,+0.326]` | `acc_dvl_a50` |
| `Slot_Ping1D` | `[-0.155, -0.118, -0.286]` | `[0,0,0]` | adapter | `adp_ping1d_bar24_fwd.glb` @ `[-0.155,-0.155,-0.326]` | `acc_ping1d_altimeter` |
| `Slot_ScalingLasers` | `[0, +0.080, -0.390]` | `[0,0,0]` | adapter | `adp_laser_bar23.glb` @ `[0,+0.114,-0.390]` | `acc_scaling_lasers` |
| `Slot_AuxCam_Rear` | `[0, +0.1595, +0.326]` | `[0,180,180]` | adapter | `adp_auxcam_rear_golyat8.glb` @ `[0,+0.123,+0.326]` | `acc_aux_fixed_camera` *(Z=180°!)* |
| `Slot_AuxCam_Down` | `[+0.155, -0.130, +0.288]` | `[-90,0,0]` | adapter | `adp_auxcam_bar24_aft.glb` @ `[+0.155,-0.155,+0.326]` | `acc_aux_fixed_camera` |
| `Slot_AuxCam_Fwd` | `[+0.155, -0.120, -0.298]` | `[0,18,180]` | adapter | `adp_auxcam_bar24_fwd.glb` @ `[+0.155,-0.155,-0.326]` | `acc_aux_fixed_camera` *(Z=180°!)* |
| `Slot_AuxLED_L` | `[-0.240, +0.065, -0.375]` | `[0,14,0]` | adapter | `adp_lumen_bar23.glb` @ `[-0.240,+0.102,-0.377]` r`[0,14,0]` | `acc_lumen_led` · **`hide_child: BarClamp_16`** |
| `Slot_AuxLED_R` | `[+0.240, +0.065, -0.375]` | `[0,-14,0]` | adapter | `adp_lumen_bar23.glb` @ `[+0.240,+0.102,-0.377]` r`[0,-14,0]` | `acc_lumen_led` · **`hide_child: BarClamp_16`** |
| `Slot_AuxBattery` | **`[+0.194, -0.022, +0.008]`** | `[0,0,0]` | adapter | `adp_battbay_golyat8.glb` @ `[0,0,0]` | `acc_aux_battery_tube` *(sancak!)* |
| `Slot_Ballast_FL/FR/AL/AR` | `[±0.264, -0.156, ∓0.120]` | `[0,0,0]` | permanent | — | `acc_ballast_weight` |

</details>

<details>
<summary><b>ENGİN-X (9 slot) ve MANTİS-4 (5 slot) — tıklayarak aç</b></summary>

**ENGİN-X (`enginx_mitras`, `skid_y_bot = -0.130`):**

| Slot | `pos` (m) | `rot_deg` | Tür | Adaptör `.glb` @ `adapter_pos` | Uyumlu |
| :--- | :---: | :---: | :--- | :--- | :--- |
| `Slot_FrontTool` | `[0, -0.091, -0.372]` | `[0,0,0]` | adapter | `adp_enginx_chin_tool.glb` @ `[0,0,0]` | 5 ön araç |
| `Slot_Ping360` | `[0, +0.118, -0.258]` | `[0,0,0]` | adapter | `adp_enginx_ping360_saddle.glb` @ `[0,+0.112,-0.258]` | `acc_ping360_sonar` |
| `Slot_DVL` | `[0, -0.098, +0.296]` | `[0,180,0]` | adapter | `adp_enginx_dvl_bridge.glb` @ `[0,0,0]` | `acc_dvl_a50` |
| `Slot_Ping1D` | `[-0.118, -0.078, 0.000]` | `[0,0,0]` | adapter | `adp_enginx_ping1d_cheek.glb` @ `[0,0,0]` | `acc_ping1d_altimeter` |
| `Slot_ScalingLasers` | `[0, +0.098, -0.332]` | `[0,0,180]` | adapter | `adp_enginx_laser_saddle.glb` @ `[0,0,0]` | `acc_scaling_lasers` |
| `Slot_AuxCam_Rear` | `[0, +0.145, +0.255]` | `[0,180,180]` | adapter | `adp_enginx_auxcam_rear.glb` @ `[0,+0.112,+0.255]` | `acc_aux_fixed_camera` *(Z=180°!)* |
| `Slot_AuxCam_Down` | `[+0.118, -0.094, 0.000]` | `[-90,0,0]` | adapter | `adp_enginx_auxcam_cheek.glb` @ `[0,0,0]` | `acc_aux_fixed_camera` |
| `Slot_Ballast_L/R` | `[±0.068, -0.112, -0.160]` | `[0,0,0]` | permanent | — | `acc_ballast_weight` |

**MANTİS-4 (`mantis4_m100`, `skid_y_bot = -0.106`):**

| Slot | `pos` (m) | `rot_deg` | Tür | Adaptör `.glb` @ `adapter_pos` | Uyumlu |
| :--- | :---: | :---: | :--- | :--- | :--- |
| `Slot_ScalingLasers` | `[0, +0.079, -0.080]` | `[0,0,180]` | adapter | `adp_mantis4_laser_saddle.glb` @ `[0,0,0]` | `acc_scaling_lasers` |
| `Slot_Ping1D` | `[-0.050, -0.022, +0.110]` | `[0,0,0]` | adapter | `adp_mantis4_ping1d_ring.glb` @ `[0,0,0]` | `acc_ping1d_altimeter` |
| `Slot_AuxCam_Rear` | `[0, +0.039, +0.121]` | `[0,180,180]` | adapter | `adp_mantis4_auxcam_rear.glb` @ `[0,+0.008,+0.121]` | `acc_aux_fixed_camera` *(Z=180°!)* |
| `Slot_Ballast_L/R` | `[±0.052, -0.090, -0.006]` | `[0,0,0]` | permanent | — | `acc_ballast_weight` |

</details>

---

## 7. Materyal ve Shader Eşleştirme Tablosu (Cycles → Godot 4.3 Forward+)

### 7.1 Neden Materyal Remap Zorunlu?

İkili `.glb` dosyaları doğrudan incelendiğinde (`tex=(False,False,False)`):
- `rov_common.py` içinde `ShaderNodeAmbientOcclusion → MixRGB → Base Color` ve `ShaderNodeTexNoise → MapRange → Roughness` kullanıldığı için **46 materyalin 40'ı `.glb`'ye saf beyaz `baseColorFactor = [1, 1, 1, 1]` ve `roughnessFactor = 1.0` olarak kaydedilmiştir.**
- `OpticalAcrylic_PMMA`, `Ping360_AcousticDome` ve `LED_*` dışındaki her şey remap yapılmazsa **alçı beyazı** görünür.
- `Ping360_AcousticDome` ise Cycles `LightPath + MixShader` yüzünden `.glb`'ye `alphaMode = "OPAQUE"` (`[0.08, 0.10, 0.12, 1.0]`) olarak düşmüştür — remap edilmezse **opak simsiyah** olur.
- `Godot 4.3` `Color(r, g, b)` kurucusu **sRGB** bekler (Blender `.blend` değerleri **linear** RGB'dir!). Aşağıdaki tabloda **sRGB'ye çevrilmiş** hazır `Color(...)` değerleri verilmiştir (lineer değerleri girersen araçlar çok karanlık çıkar!).
- **Çok Yüzeyli Mesh Kuralı:** `MANTİS-4`'teki `Shell_UpperGreen` 2 ayrı yüzeye sahiptir (`0: SyntacticFoam_MantisGreen`, `1: AnodizedAlu_Gunmetal`). Bu yüzden genel remap döngüsünde `mi.material_override` **yerine** mutlaka `mi.set_surface_override_material(s_idx, mat)` kullan! *(İstisna: `lamp_lenses` aşağıda.)*

### 7.2 46 Materyallik Tam Eşleştirme Tablosu (Stüdyo Zeminleri Hariç)

*(Not: `Acc_StudioFloor` ve `Studio_FloorMat` `.glb` dosyalarında yoktur. `KOBRA-6`'daki `Mitras_Polycarbonate_Black` ile diğerlerindeki `Mitras_Poly_Black` **aynı** materyaldir — ikisini de eşle!)*

| # | Blender / `.glb` Materyal Adı | Hedef `sRGB` `Color(r, g, b)` | Met. | Rough. | Coat | Godot 4.3 Yapım / `PBRMaterials` Eşleşmesi |
| :-: | :--- | :---: | :-: | :-: | :-: | :--- |
| 1 | `CarbonFiber_2x2` | `(0.15, 0.16, 0.18)` | `0.20` | `0.36` | `0.28` | `PBRMaterials.get_carbon_fiber(col, 6.0)` |
| 2 | `SyntacticFoam_Crimson` | `(0.584, 0.093, 0.128)` | `0.00` | `0.35` | `0.32` | `PBRMaterials.get_syntactic_foam(cfg.hull_color, 4.0)` *(varsayılan crimson; livery renk desteği!)* |
| 3 | `SyntacticFoam_StealthGraphite` | `(0.196, 0.221, 0.209)` | `0.00` | `0.38` | `0.22` | `PBRMaterials.get_syntactic_foam(col, 4.0)` |
| 4 | `SyntacticFoam_MantisGreen` | `(0.112, 0.506, 0.243)` | `0.00` | `0.30` | `0.40` | `PBRMaterials.get_syntactic_foam(col, 4.0)` |
| 5 | `AnodizedAlu_Gunmetal` | `(0.243, 0.262, 0.289)` | `0.90` | `0.29` | `0.06` | `PBRMaterials.get_brushed_metal(col, 0.90, 0.29, 5.0)` |
| 6 | `AnodizedAlu_Titanium` | `(0.410, 0.430, 0.455)` | `0.90` | `0.26` | `0.12` | `PBRMaterials.get_brushed_metal(col, 0.90, 0.26, 5.0)` |
| 7 | `AnodizedAlu_Red` | `(0.708, 0.143, 0.168)` | `0.88` | `0.22` | `0.00` | `PBRMaterials.get_brushed_metal(col, 0.88, 0.22, 5.0)` |
| 8 | `AnodizedAlu_CobaltBlue` | `(0.152, 0.410, 0.774)` | `0.88` | `0.22` | `0.14` | `PBRMaterials.get_brushed_metal(col, 0.88, 0.22, 5.0)` |
| 9 | `AnodizedAlu_Emerald` | `(0.143, 0.680, 0.381)` | `0.88` | `0.24` | `0.00` | `PBRMaterials.get_brushed_metal(col, 0.88, 0.24, 5.0)` |
| 10 | `AnodizedAlu_SafetyYellow` | `(0.916, 0.761, 0.112)` | `0.25` | `0.26` | `0.35` | `PBRMaterials.get_syntactic_foam(col, 4.5)` |
| 11 | `MachinedAlu_Silver` | `(0.722, 0.748, 0.774)` | `0.94` | `0.23` | `0.00` | `PBRMaterials.get_brushed_metal(col, 0.94, 0.23, 6.0)` |
| 12 | `StainlessSteel_316` | `(0.843, 0.860, 0.876)` | `0.96` | `0.18` | `0.00` | `StandardMaterial3D` *(metalik, temiz — vidalar/miller)* |
| 13 | `BladeSteel_Polished316` | `(0.906, 0.921, 0.936)` | `0.98` | `0.10` | `0.20` | `StandardMaterial3D` *(parlak kesici bıçak)* |
| 14 | `Ballast_Lead` | `(0.381, 0.396, 0.424)` | `0.74` | `0.52` | `0.00` | `PBRMaterials.get_brushed_metal(col, 0.74, 0.52, 4.0)` |
| 15 | `Copper_Heatsink` | `(0.906, 0.634, 0.485)` | `0.95` | `0.22` | `0.00` | `StandardMaterial3D` |
| 16 | `Gold_Contact` | `(0.931, 0.798, 0.437)` | `0.97` | `0.18` | `0.00` | `StandardMaterial3D` |
| 17 | `MarineBrass_C360` | `(0.896, 0.761, 0.410)` | `0.94` | `0.22` | `0.00` | `StandardMaterial3D` |
| 18 | `PiezoCeramic_Copper` | `(0.821, 0.618, 0.437)` | `0.68` | `0.26` | `0.32` | `StandardMaterial3D` |
| 19 | `Mitras_Poly_Black` | `(0.143, 0.156, 0.176)` | `0.04` | `0.29` | `0.34` | `StandardMaterial3D` *(clearcoat 0.34 — nozul)* |
| 20 | `Mitras_Polycarbonate_Black` | `(0.143, 0.156, 0.176)` | `0.04` | `0.29` | `0.34` | `#19` ile aynı (`KOBRA-6` alias'ı) |
| 21 | `Mitras_Cone_DarkGrey` | `(0.253, 0.262, 0.281)` | `0.18` | `0.30` | `0.22` | `StandardMaterial3D` |
| 22 | `Mitras_M1_Black` | `(0.112, 0.123, 0.143)` | `0.82` | `0.28` | `0.00` | `StandardMaterial3D` |
| 23 | `Mitras_Prop_Blue` | `(0.176, 0.243, 0.593)` | `0.02` | `0.22` | `0.46` | `StandardMaterial3D` *(Degz Mitras karakteristik mavi pervane!)* |
| 24 | `Utras_PA11_Charcoal` | `(0.209, 0.218, 0.232)` | `0.02` | `0.42` | `0.14` | `StandardMaterial3D` *(PA11 mat karbon-naylon)* |
| 25 | `Utras_M5_Gunmetal` | `(0.243, 0.253, 0.267)` | `0.90` | `0.26` | `0.00` | `StandardMaterial3D` |
| 26 | `Utras_AluArm_Red` | `(0.748, 0.206, 0.215)` | `0.88` | `0.28` | `0.00` | `StandardMaterial3D` |
| 27 | `Utras_Prop_Red` | `(0.722, 0.196, 0.143)` | `0.00` | `0.30` | `0.28` | `StandardMaterial3D` *(Degz UTRAS kırmızı pervane!)* |
| 28 | `HazardStripe_Crimson` | `(0.77, 0.23, 0.26)` / `(0.17, 0.18, 0.19)` | `0.12` | `0.44` | `0.15` | `PBRMaterials.get_hazard_stripe(c1, c2, 5.0)` |
| 29 | `HazardStripe_Yellow` | `(0.88, 0.74, 0.15)` / `(0.17, 0.18, 0.19)` | `0.12` | `0.44` | `0.15` | `PBRMaterials.get_hazard_stripe(c1, c2, 5.0)` |
| 30 | `Rubber_EPDM` | `(0.143, 0.152, 0.160)` | `0.00` | `0.72` | `0.00` | `StandardMaterial3D` *(kablo & conta)* |
| 31 | `NylonWebbing_Black` | `(0.133, 0.143, 0.160)` | `0.00` | `0.78` | `0.00` | `StandardMaterial3D` |
| 32 | `Nylon_Yellow` | `(0.916, 0.774, 0.152)` | `0.00` | `0.38` | `0.00` | `StandardMaterial3D` |
| 33 | `Viton_ORing` | `(0.896, 0.410, 0.152)` | `0.00` | `0.34` | `0.28` | `StandardMaterial3D` *(turuncu O-ring)* |
| 34 | `LiPo_Wrap` | `(0.566, 0.183, 0.209)` | `0.00` | `0.30` | `0.40` | `StandardMaterial3D` |
| 35 | `MarinePVC_RescueOrange` | `(0.936, 0.403, 0.086)` | `0.00` | `0.30` | `0.38` | `PBRMaterials.get_syntactic_foam(col, 3.0)` *(kaldırma balonu)* |
| 36 | `ReflectiveTape_SOLAS` | `(0.916, 0.936, 0.955)` | `0.55` | `0.20` | `0.45` | `StandardMaterial3D` *(hafif `rim = 0.6` eklenebilir)* |
| 37 | `PCB_DarkEmerald` | `(0.112, 0.366, 0.267)` | `0.08` | `0.36` | `0.35` | `PBRMaterials.get_carbon_fiber(col, 10.0)` |
| 38 | `OpticalLens_AR` | `(0.190, 0.461, 0.424)` | `0.28` | `0.03` | `1.00` | `StandardMaterial3D` *(yeşilimsi AR kamera lensi)* |
| 39 | **`OpticalAcrylic_PMMA`** | `(0.84, 0.92, 0.88, 0.22)` | `0.15` | `0.04` | `1.00` | **`PBRMaterials.get_acrylic_glass()`** (`TRANSPARENCY_ALPHA`, `DEPTH_DRAW_DISABLED`, `rim=0.55`) |
| 40 | **`Ping360_AcousticDome`** | `(0.20, 0.24, 0.28, 0.30)` | `0.05` | `0.08` | `0.65` | `StandardMaterial3D` (`TRANSPARENCY_ALPHA`, `DEPTH_DRAW_DISABLED`, `cull_mode = CULL_DISABLED`, `render_priority = 1`) — içteki dönen `SonarHead` görünsün! |
| 41 | `LED_LumenWhite` | `(0.978, 0.991, 1.0)` | `0.00` | `0.08` | `0.00` | **BENZERSİZ KOPYA** `PBRMaterials.get_emissive_led(col, 2.2).duplicate()` → **`lm.material_override`!** |
| 42 | `LED_PortRed` | `(0.931, 0.152, 0.152)` | `0.00` | `0.14` | `0.00` | `PBRMaterials.get_emissive_led(col, 1.5)` |
| 43 | `LED_StbdGreen` | `(0.152, 0.931, 0.547)` | `0.00` | `0.14` | `0.00` | `PBRMaterials.get_emissive_led(col, 1.5)` |
| 44 | `LED_Amber` | `(1.000, 0.680, 0.100)` | `0.00` | `0.14` | `0.00` | `PBRMaterials.get_emissive_led(col, 1.6)` |
| 45 | `LED_Laser532nm` | `(0.221, 1.000, 0.461)` | `0.00` | `0.08` | `0.00` | `PBRMaterials.get_emissive_led(col, 2.8)` |
| 46 | `LED_TelemetryCyan` | `(0.221, 0.955, 1.000)` | `0.00` | `0.10` | `0.00` | `PBRMaterials.get_emissive_led(col, 2.0)` |

> **Önemli `PBRMaterials.get_brushed_metal` Albedo Notu:** `scripts/visuals/pbr_materials.gd:109-111` `h_tex` (~0.55 ortalama) ile `albedo_color` değerini çarpar! Bu yüzden koyu metallerde (`AnodizedAlu_Gunmetal`, `Ballast_Lead`) `col` fazla karanlık görünürse `col * 1.25` (veya `clamp` ile) hafifçe açabilirsin. Ayrıca `get_emissive_led` için **Filmic** tonemapper (`run_tests.gd:1383`) altında Cycles `11.0` enerjisi aşırı patlama (bloom) yapar — tablodaki `1.5–2.8` değerleri `ROVLab` ortamıyla uyumludur.

### 7.3 Kritik Görsel & Kamera Ayarları

1. **`_lamp_lenses` Benzersiz `material_override` Zorunluluğu (`rov_vehicle.gd:470-476`):**
   - `_update_headlamp_outputs()` satır 472 **`if lm.material_override is StandardMaterial3D:`** kontrolü yapar. İçe aktarılan glTF `MeshInstance3D`'lerinde `material_override == null` olduğundan fenerlerin yanıp sönmesi ve hasar titremesi (flicker) **hiç çalışmaz**; ayrıca aynı materyal paylaşılırsa bir fenerin patlaması diğerlerini de söndürür!
   - **Kural:** Her `*_Emitter` (`Lumen_LED_L_Emitter`, `Flood_LED_R_Emitter`, `MicroLED_L_Emitter`, `LumenCore_Emitter` vb.) için **`lm.material_override = PBRMaterials.get_emissive_led(Color(0.96, 1.0, 0.95), 2.2).duplicate()`** ata ve `_lamp_lenses` dizisine `config.lights` indeks sırasıyla ekle.
2. **Ön Kubbe Gölge & `FPVCamera` Clipping Tuzağı:**
   - `OpticalAcrylic_PMMA` ve `Ping360_AcousticDome` taşıyan **tüm** `MeshInstance3D` düğümlerinde (özellikle `Tube4_FrontDome`, `Tube4_Dome`, `Main_Dome`, `Nose_Dome`, `Front_Dome`, `*_Glass`) **`cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF`** yap! Aksi halde ön kubbe içteki kamerayı karartır ve `SpotLight3D` gölge haritasında garip halkalar üretir.
   - `_fpv_camera.near = 0.04` (`rov_vehicle.gd:210`). `CameraGimbal` içindeki `CamLens_Glass` / `CameraGimbal_Ring` (ör. `KOBRA-6`'da `z = -0.168`, `CameraGimbal` `z = -0.138` → `30 mm < 40 mm` near plane) **veya** `Tube4_FrontDome` (önde `z = -0.193`, `55 mm` uzakta) FPV görüntüsünde görünmemelidir! **Kesin çözüm:** `_fpv_pivot` içindeki `_fpv_camera` konumunu `CameraGimbal` lensinin **`+1.5 cm` önüne** (kubbenin hemen dışına veya kubbe içi ise kubbeye `cull_mode = CULL_BACK` — içten görünmez! — ve `CamLens_*` mesh'lerine `layers = 2` verip `_fpv_camera.set_cull_mask_value(2, false)`) ayarla.
   - `KOBRA-6` (`z = -0.193`), `ANAKONDA-8` (`z = -0.199`), `GOLYAT-8` (`z = -0.290`), `ENGİN-X` (`z = -0.428`), `MANTİS-4` (`z = -0.134`) kubbe uçlarıdır; `OpticalAcrylic_PMMA` `cull_mode = BaseMaterial3D.CULL_BACK` olduğu için içten dışarı bakarken kubbe arka yüzü otomatik gizlenir.
3. **Basınç Tüpü Malzeme Geçişi (`config.enclosure["material"]`):**
   - `"aluminum"` ise `Tube4_Acrylic` (`KOBRA-6`, `ANAKONDA-8`) yüzeyine `AnodizedAlu_Titanium` uygula; `"acrylic"` ise `MainCanister_Alu5in` (`GOLYAT-8`) yüzeyine `OpticalAcrylic_PMMA` uygula.

---

## 8. KRİTİK BÖLÜM: Dengeleme, Hidrostatik ve Fizik Güvenliği (Sıfır Regresyon)

Aşağıdaki **tüm sayılar**, `scripts/physics/hydrostatic_assembly.gd` (`solve`), `scripts/core/rov_config.gd` (`analyze_hydrostatics`), `scripts/physics/thruster_mixer.gd` (`rebuild`, `lambda_sq = 0.0016`) ve `scripts/physics/rov_vehicle.gd` (`compute_wake_pairs`) denklemlerinin birebir çalıştırılmasıyla hesaplanmıştır.

### 8.1 Case A — Stok Taban Değerleri (`rov_config.gd` Mevcut `T200`/`T500`/`M100`)

> **Not:** `create_bluerov2_standard()` içinde yazan `cog_offset.y = -0.048` ve `dry_mass_kg = 11.5` değerleri, satır 216'daki `apply_equipment_kit("bare_2led") → sync_assembly_hydrostatics()` tarafından **gerçek parça toplamıyla ezilir!** Gerçek çalışma değerleri aşağıdadır:

| ROV | Kütle (kg) | Hacim (L) | `net₁₀₂₅` (kgf) | `net₁₀₀₀` (kgf) | `BG_y` (cm) | Pitch (°) | `CoG.y` (m) | `y_H - CoG.y` (m) | `I_dry` `(x, y, z)` | `authP / Y / R` | `noFoam BG_y` | `0gBal` (kgf) | `newton P` | `heavyArm P` | `wake` |
| :--- | :-: | :-: | :-: | :-: | :-: | :-: | :-: | :-: | :---: | :-: | :-: | :-: | :-: | :-: | :-: |
| **KOBRA-6** | `13.44` | `13.31` | `+0.200` | `-0.133` | `2.45` | `-0.16` | `+0.0085` | `+0.010` | `(0.263, 0.301, 0.239)` | `F / T / T` | `-0.92` | `+2.474` | `-7.16°` | `-31.32°` | `0` |
| **ANAKONDA-8** | `17.23` | `16.98` | `+0.174` | `-0.251` | `3.45` | `-0.05` | `+0.0061` | `-0.001` | `(0.336, 0.508, 0.413)` | `T / T / T` | `-0.04` | `+3.267` | `-4.01°` | `-20.53°` | `0` |
| **GOLYAT-8** | `41.92` | `41.09` | `+0.196` | `-0.832` | `4.22` | `+0.22` | `+0.0039` | `+0.001` | `(1.696, 2.477, 1.633)` | `T / T / T` | `-0.40` | `+5.017` | `-1.14°` | `-7.85°` | `0` |
| **ENGİN-X** | `15.19` | `14.98` | `+0.163` | `-0.211` | `3.52` | `+0.11` | `-0.0099` | `+0.010` | `(0.550, 0.510, 0.104)` | `T / T / F` | `+2.33` | `+2.892` | `-4.51°` | `-23.32°` | `0` |
| **MANTİS-4** | `5.80` | `5.78` | `+0.125` | `-0.020` | `2.50` | `+0.02` | `-0.0009` | `+0.025` | `(0.044, 0.040, 0.041)` | `F / T / T` | `+1.48` | `+0.853` | `-14.68°` | `-46.77°` | `2` |

> **Aşama 1 Güvencesi:** `rov_config.gd` ve `hydrostatic_assembly.gd`'ye dokunulmadığı sürece tüm araçlar **tam olarak Case A tablosunda** çalışır.

### 8.2 Case B — Motor Konumları Blender `Mount_M*`'ye Çekilirse (Aynı `T200`/`T500`/`M100`)

| ROV | `net₁₀₂₅` | `BG_y` (cm) | Pitch (°) | `CoG.y` (m) | **`y_H - CoG.y` (m)** | `authP / Y / R` | `haAuthP` | `wake` çiftleri | Risk / Durum |
| :--- | :-: | :-: | :-: | :-: | :-: | :-: | :-: | :-: | :--- |
| **KOBRA-6** | `+0.200` | `2.55` | `-0.15` | `+0.0063` | **`-0.021`** *(stok `+0.010`!)* | `F / T / T` | `F` | `0` | **UYARI #1 (aşağıya bak!)** |
| **ANAKONDA-8** | `+0.174` | `3.44` | `-0.05` | `+0.0063` | **`-0.021`** *(stok `-0.001`!)* | `T / T / T` | `T` | `0` | **UYARI #2:** `M5..M8` `z` kolu `±0.128 → ±0.082 m` (`-35.9%`!) |
| **GOLYAT-8** | `+0.196` | `4.19` | `+0.22` | `+0.0045` | **`-0.026`** *(stok `+0.001`!)* | `T / T / T` | `T` | `0` | `STABILIZE` telafi eder (`authP=T`) |
| **ENGİN-X** | `+0.163` | `3.54` | **`-0.69`** | `-0.0103` | `+0.010` | `T / T / F` | `T` | **`4`!** | **UYARI #3:** 4 sahte çapraz-eksen wake + `-0.69°` pitch |
| **MANTİS-4** | `+0.125` | `2.69` | **`-1.08`** | `-0.0051` | **`+0.005`** *(daha iyi!)* | `F / T / T` | `F` | `2` | `P` `0.02° → -1.08°` (hâlâ `< 3.5°` hover) |

**Case B'deki 3 Önemli Fiziksel Uyarı (Aşama 2'de Geçiş Yapılırsa):**

1. **KOBRA-6 İleri Gidişte Burun Kaldırma Torku (`y_H - CoG.y` İşaret Değişimi!):**
   - `KOBRA-6`'nın **pitch otoritesi yoktur** (`authP = False`, `self_gain = 0.012`, `trans_leak = 0.109`).
   - Stokta `M1..M4` `y = +0.018` (`y_H - CoG.y = +0.010 m`) olduğu için ileri itki (`-Z`) hafif burun-aşağı tork üretir ve bu tork üstteki `CoD` sürüklemesinin burun-yukarı torkunu **dengeler**.
   - Blender'da `M1..M4` `y = -0.015` (`y_H - CoG.y = -0.021 m`) olduğu için ileri itki **2.1× daha büyük ve ters yönde (burun-yukarı)** tork üretir (`50 N × 0.021 m = +1.05 N·m`, doğrultma sertliği `K_φ = 3.41 N·m/rad` → `CoD` ile birleşince `run_tests.gd:1364`'teki **`|P| < 8.5°` ileri sürüş testini aşma riski vardır!**).
   - **Çözüm:** Aşama 1'de `config.thrusters[i].position` **değiştirilmez** (kabarcık/ok yine `Mount_M*` noktasından çıkar — `33 mm` fark görsel olarak sıfır sorun!). Aşama 2'de `Mount_M*` konumlarına geçilirse `KOBRA-6` ileri sürüş testi mutlaka koşulmalı; gerekirse `bare_chassis` kütle merkezi `y` ekseninde `~1.5 cm` aşağı çekilerek `CoG.y ≈ -0.010` yapılmalıdır (ancak `noFoam BG_y <= 0` korunarak!).
2. **ANAKONDA-8 Dikey Pitch Kolu Azalması (`-35.9%`):**
   - `M5..M8` `z = ±0.128 m` → `±0.082 m` (`46 mm` içe). Simetrik ileri/geri maksimum pitch torku:
     - Stok `T200` (`5.25/4.10 kgf`): **`23.47 N·m`**
     - Blender `T200` (`5.25/4.10 kgf`): **`15.04 N·m`** (`-35.9%`)
     - Blender gerçekçi `MITRAS` (`3.30/2.60 kgf`): **`9.49 N·m`**
   - `heavy_arm_5dof` (`0.958 kgf` net batma) torku: stok `z = -0.28 m`'de **`2.63 N·m`**, gerçek slot `z = -0.409 m`'de **`3.84 N·m`**. Her ikisinde de `STABILIZE` hâlâ yeterlidir (`9.49 > 3.84`), ancak dikey tırmanış + pitch aynı anda istendiğinde `T6` (`|pitch| < 1.2°` ve tırmanış yavaşlaması `≥ %20`) tekrar doğrulanmalıdır.
3. **`compute_wake_pairs` Sahte Çapraz-Eksen Etkileşimi (`scripts/physics/rov_vehicle.gd:853-878`):**
   - Mevcut kod `src` iticisinin püskürtme yönüyle (`blow_i`) `dst` iticisine giden vektörün (`dir_ij`) açısına bakar ama **iki motorun aynı eksende olup olmadığını kontrol etmez!**
   - `ENGİN-X` Case B'de bu yüzden 4 sahte çift oluşur: `(M1→M5, 0.427 m)`, `(M2→M5, 0.427 m)`, `(M4→M1, 0.180 m)`, `(M4→M2, 0.180 m)` — yanal tünel `M4`, ana ileri iticiler `M1`/`M2`'yi gölgeliyormuş gibi görünür! (Aynı hata stok `MANTİS-4`'te de `(M1→M3)` ve `(M2→M4)` için zaten var.)
   - **Aşama 2'de 2 Satırlık Kesin Düzeltme (`rov_vehicle.gd:869` sonrası):**
     ```gdscript
     var dir_j: Vector3 = ROVConfig.get_thruster_force_dir_local(thrusters[j])
     if absf(blow_i.dot(dir_j)) < 0.50:
         continue # Dik eksenli motorlar (yatay vs dikey/yanal tunel) birbirini golgelemez
     ```

### 8.3 Stok vs Blender Motor Konum Farkları (`Δ mm`)

| ROV | Yatay Motorlar (`M1..M4` veya `M1..M2`) `Δ mm` | Dikey / Yanal Motorlar `Δ mm` | Yön Farkı |
| :--- | :--- | :--- | :--- |
| **KOBRA-6** | `|Δx|=-5, Δy=-33, |Δz|=-5` | `M5/M6: |Δx|=+12, Δy=+23, Δz=0` | Aynı |
| **ANAKONDA-8** | `|Δx|=-13, Δy=-20, |Δz|=-15` | `M5..M8: |Δx|=+4, Δy=+23, |Δz|=-46` | Aynı |
| **GOLYAT-8** | `|Δx|=+6, Δy=-27, |Δz|=-39` | `M5..M8: |Δx|=+40, Δy=+33, |Δz|=-60` | Aynı |
| **ENGİN-X** | `M1/M2: |Δx|=+41, Δy=0, Δz=-44` | `M3/M4: Δz=+34/-14`; `M5/M6: Δy=-10, Δz=+78/-58` | **`M3/M4` TERS (`[0,-90,0]` vs `[0,+90,0]`)!** |
| **MANTİS-4** | `M1/M2: |Δx|=+36, Δy=-24, Δz=-12` | `M3/M4: |Δx|=+76, Δy=-50, Δz=-8` | Aynı |

### 8.4 `MITRAS` / `UTRAS` `THRUSTER_LIBRARY` Tutarsızlığı (Case C1 vs C2)

`scripts/core/rov_config.gd:12-18` içindeki mevcut `THRUSTER_LIBRARY` ile gerçekçi referans Degz sınıfı değerlerin karşılaştırması:

| Profil | `model` | `fwd_kgf` | `rev_kgf` | `max_a` | `mass_kg` | `vol_l` | Suda Net (`1025`, kgf) |
| :--- | :--- | :-: | :-: | :-: | :-: | :-: | :-: |
| Stok | `T200` | `5.25` | `4.10` | `24` | `0.344` | `0.184` | `-0.155` |
| Stok | `T500` | `16.10` | `12.20` | `48` | `0.945` | `0.430` | `-0.504` |
| Stok | `M100` | `2.35` | `1.85` | `12` | `0.165` | `0.090` | `-0.073` |
| **Mevcut (Hatalı!)** | `MITRAS` (C1) | `6.20` | `4.80` | `28` | `0.540` | `0.235` | **`-0.299`** *(T200'den +0.144 kgf ağır!)* |
| **Mevcut (Hatalı!)** | `UTRAS` (C1) | `5.60` | `4.40` | `26` | `0.460` | `0.215` | **`-0.240`** *(T500'den -0.265 kgf hafif!)* |
| *Referans (Örnek C2)* | `MITRAS_REF` | `3.30` | `2.60` | `18` | `0.360` | `0.190` | `-0.165` |
| *Referans (Örnek C2)* | `UTRAS_REF` | `11.00` | `8.60` | `42` | `0.850` | `0.390` | `-0.450` |

> *(Not: `MITRAS_REF` ve `UTRAS_REF` resmi Degz sınıfı (`>3 kgf` ve `~11 kgf`) için açıklayıcı referans değerlerdir; Aşama 2'de kesin datasheet havadaki ağırlık + sudaki ağırlık değerleriyle `vol_l = (mass_air - mass_water) / 1.0` hesaplayıp girin.)*

**Sonuç Karşılaştırması (Case C1 = Mevcut `THRUSTER_LIBRARY` vs Case C2 = Referans Degz):**

| ROV | C1 Ham `net₁₀₂₅` | C1 `0gBal` | C1 Orantılı Balast Sonrası `P` | C1 Durum | C2 Ham `net₁₀₂₅` | C2 `0gBal` | C2 Hedef Kurşun `M_lead` @ `z_ort` (m) | C2 Tahmini `v_max` |
| :--- | :-: | :-: | :-: | :--- | :-: | :-: | :---: | :-: |
| **KOBRA-6** | **`-0.663`** | **`+1.611`** | **`-9.23°`** | **BATAR + T3/T5a/T8 FAIL!** | `+0.140` | `+2.414` | `2.478 kg` @ `+0.0473` *(stok 2.50)* | `~1.75 m/s` |
| **ANAKONDA-8** | **`-0.976`** | `+2.117` | **`-4.43°`** | **BATAR + T5/Hover FAIL!** | `+0.095` | `+3.188` | `3.307 kg` @ `+0.0304` *(stok 3.40)* | `~1.55 m/s` |
| **GOLYAT-8** | **`+2.313`** | `+7.134` | `+0.70°` | **YÜZEYE FIRLAR (+2.3 kgf)!** | `+0.628` | `+5.449` | `5.770 kg` @ `+0.0073` *(stok 5.30)* | `~2.17 m/s` |
| **ENGİN-X** | **`-0.699`** | `+2.030` | **`+10.96°`** | **BATAR + +11° PITCH!** | `+0.104` | `+2.833` | `2.938 kg` @ `-0.0096` *(stok 3.00)* | `~3.03 m/s` |
| **MANTİS-4** | `+0.125` | `+0.853` | `-1.04°` | Aynı (`M100`) | `+0.125` | `+0.853` | `0.805 kg` @ `+0.0300` *(stok 0.80)* | `~1.72 m/s` |

> **Özet Karar:** **ASLA** mevcut (C1) `MITRAS`/`UTRAS` girişlerine direkt geçme! `KOBRA-6`'nın `T8` testini (`sea_net > +0.05`, `lake_net < -0.04`) geçmesi için `net₁₀₂₅` **kesinlikle `+0.06 .. +0.29 kgf`** bandında kalmalıdır (`13.31 L × 0.025 = 0.333 kgf` tuzlu→tatlı su farkı). Ayrıca `T3` için `0g balast > +1.80 kgf` olmalıdır. **Kurşun balast net batma katsayısı (`ρ = 1025`):** `1 - 1.025 / 11.34 = 0.9096 kgf/kg`.

### 8.5 Case D — Aksesuar Fizik Konumları Gerçek Manifest `Slot_*`'larına Çekilirse

*(Stok `ACCESSORY_SPECS` tüm 5 ROV için sabit `KOBRA-6` boyutu kullanır. Aşağıda her aksesuarın tek başına takıldığında oluşturduğu statik Pitch/Roll değişimi verilmiştir — `slot` sütununda aksesuar ağırlık merkezi ofseti dahildir.)*

| ROV | Aksesuar | Eski `ACCESSORY_SPECS` `(P / R)` | Gerçek `Slot_*` CoM Konumu | Gerçek `Slot_*` `(P / R)` | Not |
| :--- | :--- | :-: | :---: | :-: | :--- |
| **KOBRA-6** | `newton_gripper` | `-7.16° / 0.00°` | `(0.000, -0.070, -0.249)` | `-7.45° / 0.00°` | Neredeyse aynı |
| **KOBRA-6** | `heavy_arm_5dof` | `-31.32° / 0.00°` | `(0.000, -0.038, -0.395)` | **`-43.30° / 0.00°`** | L-braket daha önde (`T5`/`T7` hâlâ geçer) |
| **KOBRA-6** | `extra_battery` | `+3.03° / 0.00°` | `(0.000, -0.176, +0.008)` | **`+0.20° / 0.00°`** | Alt kızakta tam merkezli (`BG_y` `2.99 cm` ↑!) |
| **KOBRA-6** | `dvl_a50` | `+4.51° / 0.00°` | `(0.000, -0.116, +0.232)` | `+7.90° / 0.00°` | Arkada |
| **KOBRA-6** | `ping1d_altimeter` | `-0.91° / 0.00°` | `(-0.102, -0.106, -0.156)` | `-2.91° / +1.76°` | İskele ofsetinden hafif roll |
| **ANAKONDA-8** | `heavy_arm_5dof` | `-20.53° / 0.00°` | `(0.000, -0.039, -0.409)` | **`-30.02° / 0.00°`** | `T6` tekrar kontrol edilmeli |
| **ANAKONDA-8** | `extra_battery` | `+1.93° / 0.00°` | `(0.000, -0.178, +0.008)` | `+0.20° / 0.00°` | `BG_y` `3.82 cm` ↑ |
| **GOLYAT-8** | `heavy_arm_5dof` | `-7.85° / 0.00°` | `(0.000, -0.067, -0.529)` | `-14.83° / 0.00°` | — |
| **GOLYAT-8** | **`extra_battery`** | `+0.97° / 0.00°` | **`(+0.194, -0.068, +0.008)`** | **`+0.33° / -3.94°`** | Sancak montaj! `5°` uyarısının altında; `auto_balance_config()` düzeltir |
| **ENGİN-X** | `newton_gripper` | `-4.51° / 0.00°` | `(0.000, -0.091, -0.467)` | `-8.54° / 0.00°` | — |
| **MANTİS-4** | `ping1d_altimeter` | `-1.67° / 0.00°` | `(-0.050, -0.045, +0.110)` | **`+4.09° / +1.94°`** | Arka montaj (burun-yukarı!) |

*Tam Offshore Kiti (`full_offshore_kit`) gerçek slotlarda:*
- `KOBRA-6`: `net = -0.811 kgf`, `BG_y = 2.36 cm`, `P = -10.15°`, `R = +1.57°`
- `ANAKONDA-8`: `net = -0.837 kgf`, `BG_y = 3.31 cm`, `P = -6.26°`, `R = +1.05°`
- `GOLYAT-8`: `net = -0.815 kgf`, `BG_y = 4.14 cm`, `P = -3.19°`, `R = +0.49°`
- `ENGİN-X`: `net = -0.701 kgf`, `BG_y = 3.30 cm`, `P = -7.54°`, `R = +1.20°`

### 8.6 `CollisionShape3D`, Sub-Skid ve Sensör Işın Başlangıçları

1. **Merkez Ofseti (`rov_vehicle.gd:742-743`):**
   ```gdscript
   var col_aabb: AABB = def_res.get("collision_aabb", hull_aabb) as AABB
   var box := BoxShape3D.new()
   box.size = col_aabb.size
   _collision_shape.shape = box
   _collision_shape.position = col_aabb.get_center()
   ```
   - `KOBRA-6` veya `ANAKONDA-8`'de `extra_battery == true` olduğunda `adp_subskid_*.glb` takılır! Bu durumda `col_aabb`'nin alt `y` sınırını manifest'teki `subskid_y_bot` değerine (`-0.234 m` / `-0.236 m`) uzat ki ek batarya tüpü deniz tabanının içine **gömülmesin**!
   - **Aynı düzeltmeyi `workshop_controller.gd:1959-1963` içindeki `box_col.position = hull_aabb.get_center()` satırına da uygula** (raycast tıklama yüzeyi doğru hizalansın).
2. **`_gripper_collision` ve `_grab_anchor_local` (`rov_vehicle.gd:755-760`):**
   - `config.cad_file_path` boş olduğu için `loaded_ok == false` kalır ve `_gripper_collision` aktif kalır.
   - `heavy_arm_5dof` ile `newton` farklı uzunluktadır! `_grab_anchor != null` olduğunda sabit formül yerine gerçek düğüm konumunu oku:
     ```gdscript
     if _grab_anchor != null and is_instance_valid(_grab_anchor):
         # def_node _hull_container altina eklendikten sonra yerel transformu hesapla
         _grab_anchor_local = _get_local_pos_in_root(_grab_anchor, _visual_root)
         var gbox := _gripper_collision.shape as BoxShape3D
         var is_heavy_arm: bool = (config.get_gripper_type() == "heavy_arm_5dof")
         gbox.size = Vector3(0.14, 0.10, 0.30) if is_heavy_arm else Vector3(0.09, 0.05, 0.14)
         _gripper_collision.position = _grab_anchor_local + Vector3(0.0, 0.0, 0.12 if is_heavy_arm else 0.06)
     ```
     *(Not: `rebuild_from_config()` sırasında henüz ağaca eklenmemiş/transform güncellenmemiş düğümlerde `global_position` sıfır olabilir — `_get_local_pos_in_root` için `while n != null and n != ancestor: xf = n.transform * xf; n = n.get_parent()` döngüsü kullan!)*
3. **`_tether_lug_local` (`rov_vehicle.gd:760`):**
   - `if def_res.has("tether_anchor_local"): _tether_lug_local = def_res["tether_anchor_local"] as Vector3`
   - Değerler: `KOBRA-6` `(0, 0.078, 0.222)`, `ANAKONDA-8` `(0, 0.076, 0.236)`, `GOLYAT-8` `(0, 0.104, 0.360)`, `ENGİN-X` `(0, 0, 0.446)`, `MANTİS-4` `(0, 0, 0.136)`.
4. **`ScalingLasers` (`rov_vehicle.gd:229-263, 1149-1175`):**
   - Mevcut kod ışınları `_fpv_pivot` altına bağlar (kamera eğildikçe lazer de eğilir). Blender'da `ScalingLasers` gövdeye sabittir (`LaserLeft_Tip` / `LaserRight_Tip`).
   - `_laser_tips` (2 `Node3D`) mevcutsa ışın ve nokta `MeshInstance3D`'lerini `_visual_root` altına alıp her fizik karesinde `tip.global_position` ve `-tip.global_transform.basis.z` ile raycast at (böylece yeşil lazerler tam diyot uçlarından çıkar, ön kubbeden geçmez!).
5. **Altimetre ve Sonar Işın Başlangıçları (`rov_vehicle.gd:1109, 1122`):**
   - `alt_origin` için `_altimeter_node` varsa `_altimeter_node.global_position + Vector3(0, -0.05, 0)` (veya `global_position + Vector3(0, col_aabb.position.y - 0.01, 0)` — sub-skid takılıyken kendi collider'ı zaten `excl = [get_rid()]` ile hariçtir ama taban mesafesi `skid_y_bot`'tan ölçülmelidir!).
   - `sonar_origin` için `_sonar_head` varsa `_sonar_head.global_position` kullan.

### 8.7 `Balance Studio` (`foam_blocks` ve `ballast_weights`) Görsel Senkronizasyonu

Blender `.glb` gövdeleri kendi şekillendirilmiş sentetik köpüklerini içerir; ancak `HydrostaticAssemblySolver.build_default_foam_blocks()` farklı sayıda dikdörtgen fizik bloğu üretir:

| ROV | Fizik `foam_blocks` Sayısı ve ID'leri | `.glb` Dahili Köpük Mesh'leri | Eşleştirme Kuralı |
| :--- | :--- | :--- | :--- |
| **KOBRA-6** | **6** (`foam_fl/fr/ml/mr/al/ar`) | **4** (`Foam_FL/FR/AL/AR`) | `fl`+`ml` ortalaması → `Foam_FL`, `al`+`ml` → `Foam_AL` (aynısı sağ taraf için) |
| **ANAKONDA-8** | **8** (`foam_fl/fr/ml/mr/al/ar/wl/wr`) | **6** (`Foam_FL/FR/ML/MR/AL/AR`) | 1:1 `fl..ar`; `wl/wr` sol/sağ kanat ortalamasına katılır |
| **GOLYAT-8** | **6** (`foam_fl/fr/ml/mr/al/ar`) | **6** (`Pontoon_FL/FR/ML/MR/AL/AR`) | Tam 1:1 |
| **ENGİN-X** | **4** (`foam_t0..t3`) | **1** (`Nose_Fairing` / gövde içi) | Tüm `t0..t3` ortalaması yalnızca renk/gizleme (gövdeyi yamultma!) |
| **MANTİS-4** | **4** (`foam_fl/fr/al/ar`) | **1** (`Shell_UpperGreen` yüzey 0) | Yalnızca `grade` renk değişimi / hepsi kapalıysa koyulaştırma (kabuğu gizleme!) |

- **Kural 1 (Çift Kutu Çizme!):** Varsayılan `id`'li (`foam_fl..ar`, `foam_wl/wr`, `foam_t0..t3`) köpük blokları için **prosedürel `ProceduralMeshes.build_beveled_fairing` KUTUSU OLUŞTURMA!** Yalnızca kullanıcının eklediği veya `auto_balance_config()`'in ürettiği **`foam_auto_*`** / özel `id`'li bloklar için prosedürel köpük bloğu spawn et.
- **Kural 2 (Kesme / Kapatma / Sınıf):** Eşleşen fizik bloklarının hepsi `enabled == false` ise (ör. `T2` köpüksüz test) ilgili `.glb` `Foam_*` / `Pontoon_*` düğümünü (ve `FoamBoss_*`/`Bolt_Foam_*` çocuklarını) gizle. `cut_scale_xyz` değiştiğinde `mesh.scale` uygula (`ENGİN-X` ve `MANTİS-4` hariç). `grade` değiştiğinde (`eps_30m`, `epoxy_100m`, `syntactic_300m`) `FOAM_GRADES[grade]["tint"]` rengini uygula.
- **Kural 3 (Balast Tuğlaları):** `.glb` içindeki dekoratif `Ballast_FL/FR/AL/AR`, `KeelBallast_L/R`, `KeelW_L/R` (ve `Bolt_Ballast_*`) **yalnızca `config.ballast_weights.is_empty()` iken gizlenir** (ör. `T3` 0g balast testi!) — veya daha temizi: tüm `.glb` dekoratif balastlarını her zaman gizleyip `config.ballast_weights` içindeki her eleman için `acc_ballast_weight.glb` örneğini önce `Slot_Ballast_*` yuvalarına (ilk 4/2 ağırlık, varsa), taşanları ise (`w_auto_*`, ekstra kullanıcı ağırlıkları) kendi `bw["position"]` konumuna `pow(mass_kg / 0.20, 1.0 / 3.0)` ölçeğiyle yerleştir! (`material == "steel"` ise `StainlessSteel_316`, `"lead"` ise `Ballast_Lead` uygula.)

---

## 9. Dosya Bazlı Adım Adım Kod Değişiklik Planı ve GDScript İskeletleri

### 9.1 Değişiklik Özeti

| # | Dosya | İşlem | Aşama 1 | Aşama 2 |
| :-: | :--- | :--- | :-: | :-: |
| 1 | `scripts/models/rov_asset_loader.gd` | **YENİ** (yükleyici, 46 materyal remap, manifest montaj, motor/slot bağlama) | Zorunlu | — |
| 2 | `scripts/models/bluerov2_model.gd` | `build_vehicle(cfg)` başına `ROVAssetLoader.build_builtin_rov(cfg)` kancası | Zorunlu | — |
| 3 | `scripts/physics/rov_vehicle.gd` | `is_builtin_glb` dalı, `_collision_shape.position`, `_spawn_thruster_visual`, `set_thruster_failed`, `_aux_camera` ters düzeltme, `_laser_tips`, `_tether_lug_local`, `_grab_anchor_local`, `set_active_front_tool()` | Zorunlu | `compute_wake_pairs` 2 satır |
| 4 | `scripts/workshop/workshop_controller.gd` | `_rebuild_preview()` `is_builtin_glb` motor/kamera/LED çift çizimini engelle, `box_col.position` | Zorunlu | — |
| 5 | `scripts/main.gd` | `tool_mgr.set_tool(tool_id)` yanına `rov.set_active_front_tool(tool_id)` + animasyon tetikleri | Zorunlu | — |
| 6 | `scripts/world/hazards_manager.gd` | Satır 385–405: `SphereMesh` → `ROVAssetLoader.build_inflated_lift_bag()`, `y = sz.y * 0.5` | Zorunlu | — |
| 7 | `scripts/workshop/balance_studio_tab.gd` | `MANTİS-4` / `ENGİN-X` için uyumsuz aksesuar checkbox/option'larını devre dışı bırak | Opsiyonel | Önerilen |
| 8 | `scripts/core/rov_config.gd` | Aşama 1'de **DOKUNMA!** | — | `THRUSTER_LIBRARY` + `Mount_M*` + `design_name` |
| 9 | `scripts/physics/hydrostatic_assembly.gd` | Aşama 1'de **DOKUNMA!** | — | Kalibre balast + per-ROV `Slot_*` |

### 9.2 `scripts/models/rov_asset_loader.gd` (YENİ — Çekirdek İskelet)

```gdscript
class_name ROVAssetLoader
extends RefCounted

const VARIANT_TO_STEM: Dictionary = {
	"bluerov2_std": "kobra6_mitras_std",
	"bluerov2_heavy": "anakonda8_mitras",
	"goliath_catamaran": "golyat8_utras",
	"torpedo_hybrid": "enginx_mitras",
	"micro_observer": "mantis4_m100",
}

const MOUNT_ORDER: Dictionary = {
	"bluerov2_std": ["Mount_M1_FR", "Mount_M2_FL", "Mount_M3_RR", "Mount_M4_RL", "Mount_M5_VR", "Mount_M6_VL"],
	"bluerov2_heavy": ["Mount_M1_FR", "Mount_M2_FL", "Mount_M3_RR", "Mount_M4_RL", "Mount_M5_VFR", "Mount_M6_VFL", "Mount_M7_VAR", "Mount_M8_VAL"],
	"goliath_catamaran": ["Mount_M1_FR", "Mount_M2_FL", "Mount_M3_RR", "Mount_M4_RL", "Mount_M5_VFR", "Mount_M6_VFL", "Mount_M7_VAR", "Mount_M8_VAL"],
	"torpedo_hybrid": ["Mount_M1_SR", "Mount_M2_SL", "Mount_M3_FwdLat", "Mount_M4_AftLat", "Mount_M5_FwdVert", "Mount_M6_AftVert"],
	"micro_observer": ["Mount_M1_SR", "Mount_M2_SL", "Mount_M3_VR", "Mount_M4_VL"],
}

const BUILTIN_LED_NAMES: Dictionary = {
	"bluerov2_std": [["Lumen_LED_L", "Lumen_LED_L_Emitter"], ["Lumen_LED_R", "Lumen_LED_R_Emitter"]],
	"bluerov2_heavy": [["Lumen_LED_L", "Lumen_LED_L_Emitter"], ["Lumen_LED_R", "Lumen_LED_R_Emitter"]],
	"goliath_catamaran": [["Flood_LED_L", "Flood_LED_L_Emitter"], ["Flood_LED_R", "Flood_LED_R_Emitter"]],
	"torpedo_hybrid": [["Lumen_LED_Port", "Lumen_LED_Port_Emitter"], ["Lumen_LED_Stbd", "Lumen_LED_Stbd_Emitter"]],
	"micro_observer": [["MicroLED_L", "MicroLED_L_Emitter"], ["MicroLED_R", "MicroLED_R_Emitter"]],
}

const TETHER_NODE_NAMES: Dictionary = {
	"bluerov2_std": "TetherAnchor",
	"bluerov2_heavy": "TetherAnchor",
	"goliath_catamaran": "TetherBoot",
	"torpedo_hybrid": "Stern_TethBoot",
	"micro_observer": "Teth_Boot",
}

const TOOL_GLBS: Array[String] = [
	"acc_newton_gripper.glb",      # 0: GRIPPER
	"acc_lift_bag_dispenser.glb",  # 1: LIFT_BAG
	"acc_rope_cutter.glb",         # 2: ROPE_CUTTER
	"acc_cleaning_brush.glb",      # 3: CLEANING_BRUSH
	"acc_thermal_probe.glb",       # 4: THERMAL_PROBE
]

const SHROUD_HINTS: PackedStringArray = ["dıs_govde", "govde_05_05", "govde_04_03", "M100_Shroud"]

static var _scene_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}
static var _manifest: Dictionary = {}


static func has_builtin_glb(variant_id: String) -> bool:
	if not VARIANT_TO_STEM.has(variant_id):
		return false
	var path: String = "res://assets/models/rovs/%s.glb" % VARIANT_TO_STEM[variant_id]
	return ResourceLoader.exists(path)


static func _load_scene(path: String) -> Node3D:
	if not _scene_cache.has(path):
		if not ResourceLoader.exists(path):
			return null
		_scene_cache[path] = load(path)
	var ps: PackedScene = _scene_cache[path] as PackedScene
	return ps.instantiate() as Node3D if ps != null else null


static func get_manifest() -> Dictionary:
	if _manifest.is_empty():
		var f := FileAccess.open("res://data/rov_mount_manifest.json", FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_manifest = parsed as Dictionary
	return _manifest


static func find_prefix(root: Node, prefix: String) -> Node3D:
	## Godot glTF importer '.' -> '_' donusumu yapar (RailClamp.001 -> RailClamp_001).
	if root == null:
		return null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var nm: String = String(n.name)
		if (nm == prefix or nm.begins_with(prefix + "_") or nm.begins_with(prefix + ".")) and n is Node3D:
			return n as Node3D
		for c in n.get_children():
			stack.append(c)
	return null


static func local_transform_in(node: Node3D, ancestor: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


static func remap_materials(root: Node, hull_color: Color = Color(0.584, 0.093, 0.128)) -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var mesh: Mesh = mi.mesh
			if mesh != null:
				for s_i in range(mesh.get_surface_count()):
					var orig: Material = mesh.surface_get_material(s_i)
					var mname: String = orig.resource_name if orig != null else ""
					if mname.is_empty():
						continue
					var repl: Material = _get_remapped_material(mname, hull_color)
					if repl != null:
						mi.set_surface_override_material(s_i, repl)
					if mname == "OpticalAcrylic_PMMA" or mname == "Ping360_AcousticDome":
						mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for c in n.get_children():
			stack.append(c)


static func _make_std(col: Color, met: float, rgh: float, coat: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = met
	m.roughness = rgh
	if coat > 0.01:
		m.clearcoat_enabled = true
		m.clearcoat = coat
		m.clearcoat_roughness = 0.12
	return m


static func _get_remapped_material(mname: String, hull_color: Color) -> Material:
	if mname == "SyntacticFoam_Crimson":
		return PBRMaterials.get_syntactic_foam(hull_color, 4.0)
	if mname == "LED_LumenWhite":
		return PBRMaterials.get_emissive_led(Color(0.96, 1.0, 0.95), 0.0) # emitter'lara ayrica duplicate override atanir
	if _mat_cache.has(mname):
		return _mat_cache[mname] as Material
	var m: Material = null
	match mname:
		"CarbonFiber_2x2": m = PBRMaterials.get_carbon_fiber(Color(0.15, 0.16, 0.18), 6.0)
		"SyntacticFoam_StealthGraphite": m = PBRMaterials.get_syntactic_foam(Color(0.196, 0.221, 0.209), 4.0)
		"SyntacticFoam_MantisGreen": m = PBRMaterials.get_syntactic_foam(Color(0.112, 0.506, 0.243), 4.0)
		"AnodizedAlu_Gunmetal": m = PBRMaterials.get_brushed_metal(Color(0.30, 0.32, 0.35), 0.90, 0.29, 5.0)
		"AnodizedAlu_Titanium": m = PBRMaterials.get_brushed_metal(Color(0.48, 0.50, 0.53), 0.90, 0.26, 5.0)
		"AnodizedAlu_Red": m = PBRMaterials.get_brushed_metal(Color(0.708, 0.143, 0.168), 0.88, 0.22, 5.0)
		"AnodizedAlu_CobaltBlue": m = PBRMaterials.get_brushed_metal(Color(0.152, 0.410, 0.774), 0.88, 0.22, 5.0)
		"AnodizedAlu_Emerald": m = PBRMaterials.get_brushed_metal(Color(0.143, 0.680, 0.381), 0.88, 0.24, 5.0)
		"AnodizedAlu_SafetyYellow": m = PBRMaterials.get_syntactic_foam(Color(0.916, 0.761, 0.112), 4.5)
		"MachinedAlu_Silver": m = PBRMaterials.get_brushed_metal(Color(0.78, 0.80, 0.83), 0.94, 0.23, 6.0)
		"StainlessSteel_316": m = _make_std(Color(0.843, 0.860, 0.876), 0.96, 0.18)
		"BladeSteel_Polished316": m = _make_std(Color(0.906, 0.921, 0.936), 0.98, 0.10, 0.20)
		"Ballast_Lead": m = PBRMaterials.get_brushed_metal(Color(0.42, 0.44, 0.47), 0.74, 0.52, 4.0)
		"Copper_Heatsink": m = _make_std(Color(0.906, 0.634, 0.485), 0.95, 0.22)
		"Gold_Contact": m = _make_std(Color(0.931, 0.798, 0.437), 0.97, 0.18)
		"MarineBrass_C360": m = _make_std(Color(0.896, 0.761, 0.410), 0.94, 0.22)
		"PiezoCeramic_Copper": m = _make_std(Color(0.821, 0.618, 0.437), 0.68, 0.26, 0.32)
		"Mitras_Poly_Black", "Mitras_Polycarbonate_Black": m = _make_std(Color(0.143, 0.156, 0.176), 0.04, 0.29, 0.34)
		"Mitras_Cone_DarkGrey": m = _make_std(Color(0.253, 0.262, 0.281), 0.18, 0.30, 0.22)
		"Mitras_M1_Black": m = _make_std(Color(0.112, 0.123, 0.143), 0.82, 0.28)
		"Mitras_Prop_Blue": m = _make_std(Color(0.176, 0.243, 0.593), 0.02, 0.22, 0.46)
		"Utras_PA11_Charcoal": m = _make_std(Color(0.209, 0.218, 0.232), 0.02, 0.42, 0.14)
		"Utras_M5_Gunmetal": m = _make_std(Color(0.243, 0.253, 0.267), 0.90, 0.26)
		"Utras_AluArm_Red": m = _make_std(Color(0.748, 0.206, 0.215), 0.88, 0.28)
		"Utras_Prop_Red": m = _make_std(Color(0.722, 0.196, 0.143), 0.00, 0.30, 0.28)
		"HazardStripe_Crimson": m = PBRMaterials.get_hazard_stripe(Color(0.77, 0.23, 0.26), Color(0.17, 0.18, 0.19), 5.0)
		"HazardStripe_Yellow": m = PBRMaterials.get_hazard_stripe(Color(0.88, 0.74, 0.15), Color(0.17, 0.18, 0.19), 5.0)
		"Rubber_EPDM": m = _make_std(Color(0.143, 0.152, 0.160), 0.00, 0.72)
		"NylonWebbing_Black": m = _make_std(Color(0.133, 0.143, 0.160), 0.00, 0.78)
		"Nylon_Yellow": m = _make_std(Color(0.916, 0.774, 0.152), 0.00, 0.38)
		"Viton_ORing": m = _make_std(Color(0.896, 0.410, 0.152), 0.00, 0.34, 0.28)
		"LiPo_Wrap": m = _make_std(Color(0.566, 0.183, 0.209), 0.00, 0.30, 0.40)
		"MarinePVC_RescueOrange": m = PBRMaterials.get_syntactic_foam(Color(0.936, 0.403, 0.086), 3.0)
		"ReflectiveTape_SOLAS": m = _make_std(Color(0.916, 0.936, 0.955), 0.55, 0.20, 0.45)
		"PCB_DarkEmerald": m = PBRMaterials.get_carbon_fiber(Color(0.112, 0.366, 0.267), 10.0)
		"OpticalLens_AR": m = _make_std(Color(0.190, 0.461, 0.424), 0.28, 0.03, 1.00)
		"OpticalAcrylic_PMMA": m = PBRMaterials.get_acrylic_glass()
		"Ping360_AcousticDome":
			var dm := _make_std(Color(0.20, 0.24, 0.28, 0.30), 0.05, 0.08, 0.65)
			dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			dm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			dm.cull_mode = BaseMaterial3D.CULL_DISABLED
			dm.render_priority = 1
			m = dm
		"LED_PortRed": m = PBRMaterials.get_emissive_led(Color(0.931, 0.152, 0.152), 1.5)
		"LED_StbdGreen": m = PBRMaterials.get_emissive_led(Color(0.152, 0.931, 0.547), 1.5)
		"LED_Amber": m = PBRMaterials.get_emissive_led(Color(1.000, 0.680, 0.100), 1.6)
		"LED_Laser532nm": m = PBRMaterials.get_emissive_led(Color(0.221, 1.000, 0.461), 2.8)
		"LED_TelemetryCyan": m = PBRMaterials.get_emissive_led(Color(0.221, 0.955, 1.000), 2.0)
	if m != null:
		_mat_cache[mname] = m
	return m


static func build_inflated_lift_bag() -> Node3D:
	var n: Node3D = _load_scene("res://assets/models/accessories/acc_lift_bag_inflated.glb")
	if n != null:
		remap_materials(n)
	return n
```

*(Not: `build_builtin_rov(cfg)` içinde şu adımları sırayla yürüt:)*
1. `root = _load_scene("res://assets/models/rovs/%s.glb" % stem)` + `remap_materials(root, cfg.hull_color)`.
2. `enclosure["material"]` için `Tube4_Acrylic` / `MainCanister_Alu5in` yüzeyini güncelle.
3. `MOUNT_ORDER[vid]` listesindeki her `Mount_M*` için `{ "mount": Node3D, "propeller": Node3D, "shroud": MeshInstance3D, "default_shroud_mat": Material }` topla (`propeller` = adında `"Propeller"` geçen çocuk; `shroud` = adında `SHROUD_HINTS` geçen `MeshInstance3D`).
4. `BUILTIN_LED_NAMES[vid]` için `lights[0..1]` görünürlük + her `*_Emitter` için **`.duplicate()`** `StandardMaterial3D` `material_override` ata ve `lamp_lenses`'a ekle.
5. `foam_blocks` (Bölüm 8.7) ve `ballast_weights` (`acc_ballast_weight.glb`) senkronize et.
6. Manifest `slots` üzerinden aksesuarları + `adapter_glb` adaptörlerini (`adapter_pos`/`adapter_rot_deg` ile doğrudan `root` altına!) tak; `blank_cap` (`Ping360_BlankCap`) ve `hide_child` (`BarClamp_16`) kurallarını uygula; her eklenen `.glb` için `remap_materials()` çağır.
7. `tool_rig` sözlüğü döndür (`slot_front`, `heavy_arm`, `quick_mount`, `gripper_type`, `active_tool_node`, `active_tool_id`) — `set_active_front_tool(tool_rig, tool_id)` bunu kullanır.
8. `aabb` değerini Bölüm 5.1 tablosundan (veya `MeshInstance3D` birleşiminden) al; `extra_battery == true` ve `subskid_y_bot < skid_y_bot` ise `collision_aabb`'nin alt `y`'sini `subskid_y_bot` yap.
9. `tether_anchor_local`, `camera_gimbal`, `sonar_head`, `jaw_left`, `jaw_right`, `grab_anchor`, `laser_tips`, `aux_cam_lens`, `lamp_origins` (`SpotLight3D` yerleşimi için), `embedded_thrusters`, `is_builtin_glb = true` döndür.

### 9.3 `scripts/models/bluerov2_model.gd` (`build_vehicle`, satır 20)

```gdscript
static func build_vehicle(cfg: ROVConfig) -> Dictionary:
	if cfg != null and cfg.cad_file_path.is_empty() and ROVAssetLoader.has_builtin_glb(cfg.variant_id):
		var glb_res: Dictionary = ROVAssetLoader.build_builtin_rov(cfg)
		if bool(glb_res.get("ok", false)):
			return glb_res
	match cfg.chassis_type:
		...
```

### 9.4 `scripts/physics/rov_vehicle.gd` (Kritik Satırlar)

- **Alan ekle:** `var _embedded_thrusters: Array[Dictionary] = []`, `var _tool_rig: Dictionary = {}`, `var _laser_tips: Array[Node3D] = []`, `var _is_builtin_glb: bool = false`.
- **`rebuild_from_config()` (satır 738–790):**
  - `_embedded_thrusters.clear()`, `_laser_tips.clear()`, `_tool_rig.clear()`, `_is_builtin_glb = false` temizle.
  - `if not loaded_ok:` bloğunda `def_res` alındıktan sonra:
    - `_collision_shape.position = col_aabb.get_center()` (**satır 743 düzeltmesi!**).
    - `_is_builtin_glb = bool(def_res.get("is_builtin_glb", false))`
    - `_embedded_thrusters = def_res.get("embedded_thrusters", [])`
    - `_tether_lug_local = def_res.get("tether_anchor_local", Vector3(0.0, 0.0, hull_aabb.position.z + hull_aabb.size.z))`
    - `_grab_anchor_local = ROVAssetLoader.local_transform_in(_grab_anchor, _visual_root).origin` (varsa).
    - `_aux_camera` için `aux_cam_lens` varsa Bölüm 6.2 `Basis.looking_at(fwd_local, up_hint)` kodu (Z=180° düzeltmesi!).
    - `for i in range(n_t): _spawn_thruster_visual(config.thrusters[i], i)` (indeks `i` geçir!).
- **`_spawn_thruster_visual(t: Dictionary, idx: int = -1)` (satır 929):**
  - Eğer `_is_builtin_glb` ve `idx >= 0 and idx < _embedded_thrusters.size()`:
    - `var em := _embedded_thrusters[idx]`
    - `var mount: Node3D = em["mount"]` (eğer kullanıcı Workshop'ta motoru stok konumdan `> 0.05 m` uzağa sürüklemediyse kullan; sürüklediyse `mount`'u gizleyip prosedürel pod'a düş).
    - `var mount_xf := ROVAssetLoader.local_transform_in(mount, _visual_root)`
    - `var cfg_dir := ROVConfig.get_thruster_force_dir_local(t)`
    - `var flip_sign: float = -1.0 if (-mount_xf.basis.z).dot(cfg_dir) < 0.0 else 1.0` *(ENGİN-X M3/M4 koruması!)*
    - `arrow_root` ve `wash` (`GPUParticles3D`) düğümlerini `mount` altına ekle; `flip_sign < 0` ise `arrow_root.rotation_degrees.y += 180.0` ve `wash.rotation_degrees.y = 180.0`!
    - `_thruster_nodes.append(mount)`, `_propeller_nodes.append(em["propeller"])`, `_vector_arrows.append(arrow_root)`, `_wash_particles.append(wash)`.
    - **Not (`_process` satır 1071):** `ENGİN-X` M3/M4 `flip_sign < 0` olsa bile `spin_s` ve `u` ile `rotate_z` aynı eksende döner (istersen `flip_sign` ile çarpıp dönüş yönünü de tersleyebilirsin).
- **`set_thruster_failed(idx, failed)` (satır 1006–1015):**
  - `_is_builtin_glb` ve `idx < _embedded_thrusters.size()` ise `var sh: MeshInstance3D = _embedded_thrusters[idx]["shroud"]` kullan; `sh.material_override = PBRMaterials.get_emissive_led(Color(0.95, 0.14, 0.16), 1.4) if failed else null` (`null` yapınca surface override'daki orijinal `Mitras_Poly_Black` / `Utras_PA11_Charcoal` otomatik geri gelir!).
- **`_update_headlamp_outputs` (satır 470–476):** Dokunma! Benzersiz `material_override` atandığı için doğrudan çalışır.
- **`set_active_front_tool(tool_id: int)`:** Yeni public metot ekle; `ROVAssetLoader.set_active_front_tool(_tool_rig, tool_id, _hull_container)` çağırıp `_jaw_left`, `_jaw_right`, `_grab_anchor`, `_cutter_blade`, `_brush_spinner`, `_release_latch` referanslarını güncelle.

### 9.5 `scripts/workshop/workshop_controller.gd` (satır 1952–2035)

1. `var is_builtin_glb: bool = false`, `var embedded_thrusters: Array = []` tanımla; `def_res` döndükten sonra oku.
2. Satır 1962 sonrası: **`box_col.position = hull_aabb.get_center()`**.
3. Satır 1971–2004 motor döngüsünde `elif is_builtin_glb and i < embedded_thrusters.size():` dalı ekle — yeni `build_t200_pod` **oluşturma**; `pod = Node3D.new()`, `pod.transform = ROVAssetLoader.local_transform_in(em["mount"], _preview_root)` (veya `em["mount"]` pozisyonu + `config.thrusters[i].rotation_deg`!), `prop_n = em["propeller"]`, `_attach_thruster_verification_visuals(pod, i + 1, is_sel)` ekle.
4. Satır 2006–2035 kamera ve ışık marker'larında `if is_builtin_glb:` iken `cam_m` ve `lm` kutularını **yalnızca seçiliyken (`is_cam_sel` / `is_l_sel`) görünür** yap (`cam_m.visible = is_cam_sel`), yoksa gerçek `CameraGimbal` ve `Lumen_LED` üzerine çirkin parlayan kutu biner!

### 9.6 `scripts/main.gd` ve `scripts/world/hazards_manager.gd`

- **`scripts/main.gd:721`:** `tool_mgr.set_tool(tool_id)` (ve `cycle_tool`) hemen ardından `if rov != null: rov.set_active_front_tool(tool_mgr.active_tool)`. Ayrıca fırçalama/kesme/fırlatma tetiklendiğinde `rov.trigger_tool_animation(tool_id, active_progress)` çağır.
- **`scripts/world/hazards_manager.gd:385-405`:**
  ```gdscript
  var bag_root := Node3D.new()
  bag_root.position = Vector3(0.0, sz.y * 0.5, 0.0) # ShackleAnchor (0,0,0)'da; +0.55 KALDIRILDI!
  bag_root.visible = false
  bag_root.scale = Vector3(0.25, 0.25, 0.25)
  var bag_glb: Node3D = ROVAssetLoader.build_inflated_lift_bag()
  if bag_glb != null:
      bag_glb.scale = Vector3(1.4, 1.4, 1.4) # ~0.85 m tam sismis boy
      bag_root.add_child(bag_glb)
  else:
      # Mevcut SphereMesh + CylinderMesh fallback
      ...
  ```

---

## 10. Zorunlu Doğrulama ve `tests/run_tests.gd` Kontrol Listesi

### 10.1 Çalıştırma Komutları (Windows PowerShell 5.1)

```powershell
# 1) .glb import onbellegini olustur (ilk kez veya .glb degistikten sonra):
.\tools\Godot_v4.3-stable_win64_console.exe --headless --import

# 2) Tum otomatik fizik, hidrostatik, mikser, CAD ve sahne testlerini calistir:
.\tools\Godot_v4.3-stable_win64_console.exe --headless --script tests/run_tests.gd
```
*(Beklenen çıktı: `=== ALL TESTS PASSED (0 failures) ===`, exit code `0`.)*

### 10.2 Kritik Otomatik Test Eşikleri (`tests/run_tests.gd`)

| Test / Satır | Araç / Senaryo | Zorunlu Eşik | En Sık Bozan Hata |
| :--- | :--- | :--- | :--- |
| `CADImporter` (`:35-57`) | STL/OBJ/MTL | Binary 404 tris, ASCII 164 tris, OBJ `≥ 3` yüzey | Yerleşik `.glb`'yi `CADImporter`'a sokmak |
| `Mixer` (`:60-110`) | `bluerov2_std` & `heavy` | `spin_balance == 0`, arıza `cmd[0]==0`, `heavy` pitch `tau.x > 0.05` | `Mount_M*` yönünü yanlışlıkla `spin_dir` ile değiştirmek |
| `DynoBench` (`:113-120`) | **Tüm 5 ROV** | `score > 40.0`, `top_speed_surge_mps > 0.8` | Aşama 2'de çok düşük itki veya bozuk `drag_quad` |
| **T1** (`:1084`) | `KOBRA-6` ortalanmış köpük | `BG < 2.5 cm`, `Ixx drop ≥ 35%`, `Izz < 0.72×`, `Roll > 2.2×` | `config.inertia_override` ezilmesi |
| **T2** (`:1104`) | `KOBRA-6` 0 köpük | `BG_y ≤ 0.0`, `max tilt > 75°` | `hull_size_hint` veya `enclosure` değişimi |
| **T3** (`:1122`) | `KOBRA-6` 0g balast | `net > +1.8 kgf`, `vent < 0.45`, `deepest_y > -1.5 m` | **C1 `MITRAS` (`+1.611 < 1.80`!)** |
| **T4** (`:1145`) | `KOBRA-6` +10.5 kg kurşun | `MANUAL vy < -0.35 m/s`, `DEPTH_HOLD load > 85%` | Aşırı yüksek dikey itki |
| **T5a** (`:1150`) | `KOBRA-6` çıplak | `\|static_pitch_deg\| < 0.5°` | **C1/C2 dengesiz balast silme!** |
| **T5** (`:1171`) | `KOBRA-6` + `newton` / `heavy_arm` | `newton < -4.0°`, `heavy_arm < -12.0°` | — |
| **T6** (`:1202`) | `ANAKONDA-8` + `heavy_arm` | `STABILIZE \|pitch\| < 1.2°`, tırmanış `≥ %20` yavaş | Aşama 2 `M5..M8` `z = ±0.082` kontrolü |
| **T7** (`:1209, 1217`) | `KOBRA-6` + `heavy_arm` | `not has_pitch_authority()`, `STABILIZE pitch < -3.5°` | Motor `y`/`z` ofsetiyle yanlış pitch otoritesi |
| **T8** (`:1230`) | `KOBRA-6` 1025 → 1000 kg/m³ | `sea_net > +0.05`, `lake_net < -0.04`, `lake_vy < -0.02` | `net₁₀₂₅` değerinin `+0.06..+0.29` dışına çıkması |
| **Hover** (`:1350`) | **Tüm 5 ROV** (1.5 s) | `\|y - (-2.2)\| < 0.35`, `\|P\| < 3.5°`, `\|R\| < 2.5°` | `.glb` içinde yanlışlıkla `StaticBody3D` import edilmesi! |
| **Drive** (`:1364`) | **Tüm 5 ROV** (2.5 s, `-Z`) | `fwd > 1.2 m`, `y < -1.3`, **`\|P\| < 8.5°`**, `\|R\| < 4.0°`, `snag=false` | **Aşama 2 `KOBRA-6` `y_H - CoG.y = -0.021 m` burun kaldırma!** |
| **Yaw** (`:1374`) | `KOBRA-6` Gain %100 | `45 < peak_yaw_dps < 120` | — |

### 10.3 Manuel Görsel ve Etkileşim QA Matrisi

- [ ] **Renk / Materyal:** Hiçbir ROV "alçı beyazı" değil; `Mitras` pervaneleri **mavi** (`Mitras_Prop_Blue`), `UTRAS` pervaneleri **kırmızı** (`Utras_Prop_Red`), `KOBRA-6`/`GOLYAT-8` köpükleri koyu kırmızı, `ANAKONDA-8`/`ENGİN-X` grafit, `MANTİS-4` üst kabuğu yeşil + alt halkası gunmetal.
- [ ] **Şeffaflık & FPV:** `Tube4_FrontDome` / `Tube4_Dome` / `Main_Dome` / `Nose_Dome` / `Front_Dome` şeffaf ve içteki `CameraGimbal` görünüyor; FPV kamerada kubbe/lens kenarı görüntüyü kesmiyor; `Ping360_AcousticDome` yarı saydam ve içteki `SonarHead` dönüyor.
- [ ] **Çift Parça Kontrolü:** Hem **Workshop** hem **Dive** modunda motorların üstünde fazladan prosedürel T200 nozul yok; köpük blokların üstünde dikdörtgen kutular yok; Workshop'ta kamera/LED üstünde seçili değilken parlayan kutu yok.
- [ ] **Pervane & Kabarcık & Arıza:** 5 ROV'da da tüm pervaneler kendi ekseninde (yalpalamadan) dönüyor; `ENGİN-X` `M3`/`M4` kabarcıkları ve itki okları doğru yöne püskürüyor; bir motor arızalandırıldığında (`set_thruster_failed`) dış gövdesi kırmızı parlıyor, onarıldığında eski rengine dönüyor.
- [ ] **Fenerler & `AuxFixedCamera`:** Fener kapatıp/kıstığında `*_Emitter` parlaklığı azalıyor; `GOLYAT-8` `full_offshore_kit` açıldığında `Slot_AuxLED_L/R` üstünde `adp_lumen_bar23.glb` var ve `BarClamp_16` gizli; `Slot_AuxCam_Rear` ve `Slot_AuxCam_Fwd` görüntüleri **düz** (baş aşağı değil!).
- [ ] **Araç Değişimi & Balon:** `1–5` tuşlarıyla 5 ön araç görseli canlı değişiyor; `HeavyArm5DoF` takılıyken `2–5` araçlarında `RailClamp_001..004` gizli; ağır enkazda şişen kaldırma balonu `acc_lift_bag_inflated.glb` olarak tam kanca hizasından (`sz.y * 0.5`) açılıyor.
- [ ] **Deniz Tabanı & Sub-Skid:** 5 ROV deniz tabanına indiğinde kızakları tam zemine oturuyor (gömülme/uçma yok); `KOBRA-6` ve `ANAKONDA-8`'de `Ek Batarya` açıldığında `adp_subskid_*` alt kızakları zemine oturuyor.
- [ ] **Balance Studio:** `KOBRA-6`'da `Ping360` açıldığında `Ping360_BlankCap` kayboluyor; 0g balastta tüm ağırlıklar gizleniyor; köpük kapatıldığında ilgili `Foam_*` kayboluyor; `acrylic` ↔ `aluminum` geçişinde `Tube4_Acrylic` rengi değişiyor.
