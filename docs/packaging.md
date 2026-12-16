# MeetNote 打包发布

| 产物 | 推荐方式 | 本机脚本 |
|------|----------|----------|
| 后端可运行包 | Docker 镜像（首选）+ 可选 Python wheel | `scripts/build_backend_package.sh` |
| Android 可安装包 | release APK / AAB | `scripts/build_mobile_release.sh android` |
| iOS 可安装包 | 签名后的 IPA | `scripts/build_mobile_release.sh ios` |

产物默认输出到仓库根目录 `dist/`（已 gitignore）。

---

## 后端 package

### Docker（推荐自托管）

```bash
./scripts/build_backend_package.sh
# 或手动：
docker build -t meetnote-backend:0.2.0 backend
docker run --rm -p 8000:8000 \
  -e MEETNOTE_ACCESS_TOKEN=dev-token \
  -v "$PWD/backend/data:/data" \
  meetnote-backend:0.2.0
```

也可用 Compose：

```bash
cd deploy && docker compose up --build
```

脚本还会导出 `dist/backend/meetnote-backend-0.2.0.tar`，便于拷到别的机器：

```bash
docker load -i dist/backend/meetnote-backend-0.2.0.tar
```

### Python wheel

```bash
./scripts/build_backend_package.sh
pip install dist/backend/meetnote_backend-0.2.0-py3-none-any.whl
meetnote-backend   # 等价于 uvicorn app.main:app --host 0.0.0.0 --port 8000
```

仍需本机有 `ffmpeg`（Docker 镜像已内置）。FunASR 另装：`pip install -r backend/requirements-funasr.txt`。

---

## 手机端 release

### Android APK（可直接安装）

前提：已安装 Android SDK（Android Studio 或 command-line tools）。

```bash
./scripts/build_mobile_release.sh android
# 产物：dist/mobile/meetnote-*-release.apk
adb install -r dist/mobile/meetnote-*-release.apk
```

说明：当前 `android/app/build.gradle.kts` 的 release 暂用 **debug 签名**，方便内测侧载；上架 Play 需换成你自己的 keystore。

### iOS IPA（需 Apple 开发者账号）

前提：

1. macOS + Xcode  
2. Xcode → Settings → Accounts 登录 Apple ID，并有 Team  
3. 至少一条有效的 Code Signing Identity（`security find-identity -v -p codesigning` 能看到）

```bash
./scripts/build_mobile_release.sh ios
# 或：
cd apps/meetnote_app && flutter build ipa --release
```

无签名时脚本只会打出 **unsigned .app zip**，不能装到真机；装机请用：

- 开发者证书 + 真机信任，或  
- TestFlight / Ad Hoc / Enterprise 分发  

Bundle ID：`com.meetnote.meetnote`。

### 当前仓库开发机检查清单

| 项 | 状态含义 |
|----|----------|
| Android SDK | 未装则无法出 APK |
| Apple 签名证书 | 无证书则无法出可安装 IPA |

---

## 版本号

| 组件 | 位置 |
|------|------|
| 后端 | `backend/pyproject.toml` / `MEETNOTE_VERSION` 环境变量 |
| App | `apps/meetnote_app/pubspec.yaml` 的 `version:`（如 `1.0.0+1`） |
