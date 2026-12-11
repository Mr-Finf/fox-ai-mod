# CLAUDE.md

## Boi canh du an

Mod Minecraft Fabric, mod id `foxai`, package `com.mrfinf.foxai`.
Moi truong phat trien: Windows 10, Windows PowerShell 5.1.

## Phien ban da dong bang

- Minecraft: 26.3
- Fabric Loader: 0.20.1
- Fabric API: 0.169.0+26.3
- Fabric Loom: 1.19.7
- Gradle: 9.8.2 (dung qua gradlew.bat)
- JDK: Temurin 25

Khong tu y nang hoac ha cac phien ban nay.

## Quy uoc src/main va src/client

- `src/main`: logic chung, chay ca server lan client. Khong import class client.
- `src/client`: render, GUI, phim bam, mixin phia client.
- Mixin chung khai bao trong `foxai.mixins.json`, mixin client trong `foxai.client.mixins.json`.

## Lenh build va chay

- Build: `.\gradlew.bat build` (hoac `Foxbuild`)
- Chay client: `.\gradlew.bat runClient` (hoac `Foxrun`)
- Sinh ma nguon Minecraft: `.\gradlew.bat genSources` (hoac `Foxsrc`)
- Danh sach lenh tien ich: `Foxhelp` (dinh nghia trong `tools/foxsc.ps1`)

## Dieu cam

- Khong doi phien ban trong gradle.properties, build.gradle, gradle wrapper khi chua duoc yeu cau.
- Khong commit, khong push khi chua duoc yeu cau.
- Khong sua hay xoa du lieu trong run/ (world, config) khi chua duoc yeu cau.
- Khong commit ma nguon Minecraft da decompile.
