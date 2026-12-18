# SmartMeasure Pro (Android, iOS & Windows 10)

แอปพลิเคชันวัดระยะและพื้นที่ด้วยกล้อง AR แบบเรียลไทม์ (Live Rubber-band Line 60 FPS) พร้อมโหมดวัดบนรูปถ่ายสำหรับ Windows 10, ระบบปรับแก้ค่าวัด, คำนวณวัสดุ BOQ, ส่งออกไฟล์ CAD (`.DXF`) / `.CSV`, เชื่อมต่อเครื่องวัดเลเซอร์ Bluetooth และออกใบเสนอราคา PDF พร้อมลายเซ็นลูกค้า

## วิธีสร้างไฟล์ติดตั้ง `.apk`, `.exe` (Windows 10) และ `.ipa` อัตโนมัติผ่าน GitHub Actions (ฟรี ไม่ต้องมี Mac)

โปรเจกต์นี้ใส่สคริปต์ Cloud Build ไว้ให้เรียบร้อยแล้วที่ `.github/workflows/build_all.yml` ทำตาม 4 ขั้นตอนนี้ได้เลย:

1. **สร้าง Repository ใหม่บน GitHub** (ตั้งเป็น Private หรือ Public ก็ได้)
2. **อัปโหลดไฟล์ทั้งหมดในโฟลเดอร์ `smart_measure_pro` ขึ้น GitHub** (ตรวจสอบให้แน่ใจว่ามีโฟลเดอร์ `.github/workflows/build_all.yml` ขึ้นไปด้วย)
   - *(แนะนำ)* วางไฟล์ฟอนต์ไทย `Sarabun-Regular.ttf` และ `Sarabun-Bold.ttf` ใน `assets/fonts/` ก่อนอัปโหลดเพื่อให้ PDF แสดงภาษาไทยสมบูรณ์
3. **เปิดแท็บ `Actions` บน GitHub** → เลือก Workflow ชื่อ **`Build Android APK, Windows 10 EXE & iOS IPA`** → กดปุ่ม **`Run workflow`**
4. รอประมาณ 5–8 นาที เมื่อเครื่องหมายถูกสีเขียวขึ้นครบทั้ง 3 งาน ให้เลื่อนลงมาด้านล่างที่หัวข้อ **Artifacts** แล้วกดดาวน์โหลด:
   - **`SmartMeasurePro-Android-APK`**: แตกไฟล์ได้ `app-release.apk` ส่งเข้ามือถือ Android แล้วกดติดตั้งได้เลย
   - **`SmartMeasurePro-Windows10-EXE`**: แตกไฟล์ `SmartMeasurePro-Windows10-x64.zip` บน Windows 10 แล้วดับเบิลคลิก `smart_measure_pro.exe` ใช้งานได้ทันที
   - **`SmartMeasurePro-iOS-IPA`**: ได้ไฟล์ `SmartMeasurePro-iOS-Unsigned.ipa` (สามารถเซ็นชื่อลง iPhone ด้วย Sideloadly / AltStore หรือใส่ Apple Signing Certificate ใน Xcode เพื่อส่งขึ้น App Store)

## ความแตกต่างของแต่ละแพลตฟอร์ม

- **iOS (iPhone/iPad):** รองรับกล้อง ARKit + LiDAR + เส้นวิ่งตามกล้อง 60 FPS + Bluetooth เลเซอร์ + BOQ + PDF + DXF
- **Android:** รองรับกล้อง ARCore + Depth API + เส้นวิ่งตามกล้อง 60 FPS + Bluetooth เลเซอร์ + BOQ + PDF + DXF
- **Windows 10:** ใช้ SQLite Desktop (`sqflite_common_ffi`) พร้อมโหมด **เลือกรูปหน้างานแล้วลากเส้นวัดบนภาพ**, แก้ไขตัวเลข, คำนวณ BOQ, ส่งออก `.DXF`/`.CSV` และพิมพ์ใบเสนอราคา PDF
