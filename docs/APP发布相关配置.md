# APP 发布相关配置

> 私有备忘：本文件拟随 `docs/` 放入**私有仓库**，勿推进公开源码仓。  
> 更新日期：2026-11-30  
> 产品名：**海狸猫文件** · 版本口径以各仓 `pubspec.yaml` 为准（当前多为 `2.0.0+1`）

**本文不写密钥库密码明文。** 密码只存在本机 `android/key.properties` 与你的密码本/备份中。

---

## 一、产品与包身份

| 项 | 值 |
|----|-----|
| 中文产品名 | 海狸猫文件（不带 Beta） |
| Dart 包名 `pubspec.name` | `hailimaofiles` |
| **Android applicationId** | **`com.hailimaofiles`** |
| Android `namespace` / Kotlin 包 | `com.hailimaofiles` |
| MethodChannel 前缀 | `com.hailimaofiles/…` |
| 默认共享目录（双端） | `Download/HaiLiMaoFiles`（常量名 `HaiLiMaoFiles`） |
| 版本字段 | `pubspec.yaml` → `version: x.y.z+build`（`versionName` / `versionCode`） |
| 工程目录（本机） | Android：`D:\tmp\DiuBangWenJian`；Windows：`D:\tmp\DiuBangWenJian_Windows` |

与旧包 `com.diubangwenjian` / 目录 `diubangfiles`：**不兼容、不迁移**（测试断代）。

---

## 二、Android Release 签名（正式）

### 2.1 密钥库文件（本机绝对路径）

| 项 | 值 |
|----|-----|
| **密钥库目录** | `C:\Users\yao\keystores\` |
| **密钥库文件** | `C:\Users\yao\keystores\hailimaofiles-release.jks` |
| 类型 | JKS |
| **keyAlias** | `hailimaofiles` |
| 证书 DN（已用于打过的 release APK） | `CN=yao, OU=Unknown, O=Unknown, L=Unknown, ST=Unknown, C=Unknown` |
| 证书 SHA-256（核对用） | `3a865a56b1914173184dfeac782aaf2a156bef9d7faf980a8610176a57d24192` |
| 证书 SHA-1（核对用） | `edaee5e96aeda87b8ff4f84940e548c59f5a8803` |

### 2.2 Gradle 如何读到签名

| 项 | 值 |
|----|-----|
| 配置文件（**gitignore，勿提交**） | `D:\tmp\DiuBangWenJian\android\key.properties` |
| 模板（可提交） | `android/key.properties.example` |
| 读取逻辑 | `android/app/build.gradle.kts`：存在 `key.properties` → `signingConfig release`；否则回退 **debug** |
| `key.properties` 内应有字段 | `storePassword` / `keyPassword` / `keyAlias` / `storeFile` |
| `storeFile` 当前值 | `C:\\Users\\yao\\keystores\\hailimaofiles-release.jks` |

`storePassword` / `keyPassword`：**只写在本机 `key.properties`，本文不记录。** 务必另地备份。

### 2.3 构建与产物

```bat
cd /d D:\tmp\DiuBangWenJian
flutter build apk --release
```

| 项 | 值 |
|----|-----|
| 常见 APK 路径 | `build\app\outputs\flutter-apk\app-release.apk` |
| 核对是否用了本 jks | 见下文「签名自检」 |

其它分发形态（按需）：

```bat
flutter build appbundle --release
```

AAB 路径通常：`build\app\outputs\bundle\release\app-release.aab`（上架用；当前策略可不做商店）。

### 2.4 签名自检（推荐）

对比 APK 与 jks 的 SHA-256 是否一致：

```bat
D:\AndroidSDK\build-tools\36.1.0\apksigner.bat verify --print-certs D:\tmp\DiuBangWenJian\build\app\outputs\flutter-apk\app-release.apk

keytool -list -v -keystore C:\Users\yao\keystores\hailimaofiles-release.jks -alias hailimaofiles
```

- DN 若为 `CN=Android Debug` → 仍是 debug 签（多半缺少或未读到 `key.properties`）。  
- 两边 SHA-256 一致 → 即本配置中的正式库。

### 2.5 相关工具路径（本机）

| 工具 | 路径 |
|------|------|
| Android SDK | `D:\AndroidSDK`（见 `android/local.properties` 的 `sdk.dir`） |
| apksigner 示例 | `D:\AndroidSDK\build-tools\36.1.0\apksigner.bat` |
| keytool 示例 | 系统 JDK 或 Android Studio JBR 自带 |

---

## 三、Windows Release / 安装包分发

Windows **没有** Android 式 applicationId；安装身份靠 Inno `AppId` + 产品名/目录。

| 项 | 值 |
|----|-----|
| 产品显示名 | 海狸猫文件 |
| 快捷方式名 | 海狸猫文件 |
| **安装目录名（英文）** | `HaiLiMaoFiles`（如 `C:\Program Files\HaiLiMaoFiles`） |
| 可执行文件 | `hailimaofiles.exe`（`windows/CMakeLists.txt` → `BINARY_NAME`） |
| Inno 脚本 | `packaging\windows\hailimaofiles.iss` |
| Inno **AppId（GUID）** | `{A1C8E3F2-7B4D-4A91-8E6C-2D5F9B0A4E18}`（与旧铥棒安装包断开） |
| 打包脚本 | `packaging\windows\build_installer.ps1` |
| 产物命名 | `HaiLiMaoFiles-Setup-<version>.exe` |
| 产物目录 | `packaging\windows\output\` |
| 图标 | `windows\runner\resources\app_icon.ico` |
| 品牌源图 | `assets\branding\` |
| 自带 ffmpeg | `assets\ffmpeg.exe`（构建不联网下载；分发需注意 LGPL/声明） |

一键打包（仓库根目录 PowerShell）：

```powershell
.\packaging\windows\build_installer.ps1
```

**代码签名证书**：当前未强制；小范围分发可不管。若以后要对 Setup.exe 做 Authenticode，证书与密码单独保管，**不要**写入公开仓。

---

## 四、分发时注意（双端）

1. **勿提交**：`android/key.properties`、`*.jks`、`*.keystore`、真实密码、本机绝对路径类私密（本私有 docs 除外）。  
2. **公开源码仓**：不要带本文件全文中的本机路径亦可再脱敏；至少去掉密码。  
3. **卸载旧测试包**：旧 id `com.diubangwenjian` 与现包可并存，测新包前建议卸旧，避免装错。  
4. **用户数据目录**：新包默认写 `Download/HaiLiMaoFiles`，不会自动搬旧 `diubangfiles`。  
5. **版本**：发一版就同步改双仓 `pubspec.yaml` 的 `version`，安装包文件名随版本变。  
6. **商店上架**：当前不做；若以后上架，需按 `com.hailimaofiles` 新建应用条目，与本 jks 绑定。

---

## 五、快速核对清单（发版前）

- [ ] `key.properties` 存在且 `storeFile` 指向 `C:\Users\yao\keystores\hailimaofiles-release.jks`  
- [ ] jks / 密码已备份到安全位置（非仅本机一份）  
- [ ] `flutter build apk --release` 成功  
- [ ] `apksigner verify --print-certs` 的 SHA-256 与 jks 一致  
- [ ] 安装后桌面名为「海狸猫文件」、applicationId 为 `com.hailimaofiles`  
- [ ] （Windows）需要时打出 `HaiLiMaoFiles-Setup-*.exe` 并试装  

---

## 六、关联文档

- `docs/品牌与包名字典.md` — 包名/目录名定案与密钥待办总表  
- Android：`android/key.properties.example`  
- Windows：`packaging/windows/README.md`  
