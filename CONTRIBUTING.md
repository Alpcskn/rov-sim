# ROVLab Katkı Rehberi

Katkıda bulunmak istediğin için teşekkürler! Hata düzeltme, fizik/arayüz iyileştirmeleri, yeni görev/harita önerileri ve dokümantasyon katkılarının tamamı memnuniyetle karşılanır.

---

## 1. Hızlı Başlangıç

1. Depoyu **fork** et ve kendi bilgisayarına klonla:
   ```bash
   git clone https://github.com/<senin-kullanici-adin>/rov-sim.git
   cd rov-sim
   ```
2. **Godot 4.3 (Standard)** ile `project.godot` dosyasını aç. (İlk açılışta `.godot/` import önbelleği otomatik oluşturulur.)
3. Opsiyonel olarak **Python 3.10+** kuruluysa `.step` CAD dönüştürücü, ArduSub doğrulama betikleri ve QGC/BlueOS bağlantı testleri de çalışır.

Başlamadan önce açık hatalara göz atmak için [`OYUN_TEST_VE_HATA_RAPORU.md`](OYUN_TEST_VE_HATA_RAPORU.md) dosyasına bakabilirsin.

---

## 2. Testleri Çalıştırma

Değişikliklerini göndermeden önce headless doğrulama testlerini çalıştırman önerilir:

```bash
godot --headless --path . -s tests/run_tests.gd
```

QGC / BlueOS Cockpit MAVLink v2 bağlantı testi (Python gerektirir):

```bash
python tests/test_qgc_cockpit_link.py --spawn-sim
```

---

## 3. Branch & Pull Request Akışı

1. Güncel ana daldan anlamlı isimli bir branch aç:
   * Hata düzeltmesi: `fix/kisa-aciklama`
   * Yeni özellik: `feat/kisa-aciklama`
   * Dokümantasyon: `docs/kisa-aciklama`
2. Değişikliklerini mümkün olduğunca küçük ve odaklı tut.
3. PR açarken:
   * Neyi ve neden değiştirdiğini kısaca yaz.
   * Görsel/UI değişikliği varsa ekran görüntüsü ekle.
   * Hangi testleri çalıştırdığını belirt.

---

## 4. Commit Edilmemesi Gereken Dosyalar

`.gitignore` çoğu gereksiz dosyayı zaten engeller; yine de şunları commit etmediğinden emin ol:

* `.godot/` önbelleği ve `*.db` GPU önbellekleri
* Derlenmiş ikili dosyalar (`*.exe`, `*.pck`, `*.apk`, vb.)
* Ham Blender dosyaları (`*.blend`, `*.blend1`) ve geçici export çıktıları (`tools/blender/out/`)
* `__pycache__/`, `*.pyc`, `*.log`, `*.tmp`
* Kişisel bilgisayar yolları (`C:\Users\...`), `.env` dosyaları, API anahtarları veya token'lar

---

## 5. 3D Model ve Blender Betikleri

* Model ve ortam üreten Python betikleri [`tools/blender/`](tools/blender/) klasöründedir.
* Oyun içinde kullanılan optimize `.glb` çıktıları [`assets/models/`](assets/models/) altındadır ve ilgili `.import` dosyalarıyla birlikte commit edilir.
* Yeni bir `.glb`, doku veya CAD dosyası eklerken **açık kaynak paylaşımına uygun lisansa/izne sahip olduğundan** emin ol. Özel/ticari ham `.step` dosyalarını izin olmadan depoya ekleme.
* Dosya boyutlarını makul tut (GitHub tek dosya sınırı 100 MB, önerilen sınır <50 MB).

---

## 6. Sürüm Yayınlama (Bakımcılar İçin)

1. Godot 4.3 içinden `Project → Export → Windows Desktop` ile `rovlab.exe` dosyasını dışa aktar (`export_presets.cfg` içinde `embed_pck=true` ayarlı olduğundan `.pck` verisi doğrudan `.exe` içine gömülür; export çıktıları git'e eklenmez).
2. `rovlab.exe` ve varsa `rovlab.console.exe` dosyalarını tek bir `.zip` paketinde topla.
3. GitHub'da yeni bir tag (ör. `v0.2.0`) ve **Release** oluşturup `.zip` paketini oraya yükle.
