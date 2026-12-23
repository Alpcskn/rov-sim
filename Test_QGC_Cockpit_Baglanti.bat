@echo off
cd /d "%~dp0"
echo === ROVLab QGC / BlueOS Cockpit MAVLink v2 Baglanti Testi ===
python tests\test_qgc_cockpit_link.py --spawn-sim
pause
