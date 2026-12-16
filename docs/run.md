# MeetNote 本地运行指南

按顺序：启动后端 → 打开 iOS 模拟器 → 运行 Flutter App → 在设置里填服务地址。

仓库根目录指 `meetnote/`（含 `apps/`、`backend/`、`docs/`）。

---

## 0. 一次性环境准备

### Xcode 开发者路径

若 `xcode-select -p` 显示的是 Command Line Tools，需要切到完整 Xcode：

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -license accept
xcodebuild -runFirstLaunch
```

### 确认工具

```bash
flutter doctor
flutter devices
```

应能看到 iPhone 模拟器（例如 `iPhone 17`）。

> **Xcode 27 注意**：已没有独立的 `Simulator.app`。  
> `open -a Simulator` 会失败，请改用 **Device Hub**（见下文）。

---

## 1. 启动分析后端

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

MEETNOTE_ACCESS_TOKEN=dev-token \
  uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

- 健康检查：http://127.0.0.1:8000/v1/health  
- API 文档：http://127.0.0.1:8000/docs  
- 默认 ASR 引擎为 **Mock**（固定样例对话），便于联调  

令牌也可用环境变量固定；若不设，首次启动会写入 `backend/data/access_token`。

### 切换到真实 FunASR

```bash
brew install ffmpeg   # 若尚未安装
cd backend
source .venv/bin/activate
pip install -r requirements-funasr.txt

MEETNOTE_ACCESS_TOKEN=dev-token \
MEETNOTE_ASR_ENGINE=funasr \
MEETNOTE_DEVICE=cpu \
  uvicorn app.main:app --host 0.0.0.0 --port 8000
```

- 首次启动会下载模型到 `backend/data/models`（体积较大，需网络）  
- `/v1/health` 中 `asr_engine=funasr` 且 `model_ready=true` 后再在 App 里点「开始分析」  
- Apple Silicon 可试 `MEETNOTE_DEVICE=mps`；有 NVIDIA GPU 用 `cuda`  

**可选 Docker（FunASR 大镜像）：**

```bash
docker build -f deploy/Dockerfile.funasr -t meetnote/backend-funasr:latest backend
docker run --rm -p 8000:8000 -v "$PWD/backend/data:/data" \
  -e MEETNOTE_ACCESS_TOKEN=dev-token meetnote/backend-funasr:latest
```

更细的后端说明见 [backend/README.md](../backend/README.md)。

---

## 2. 打开 iOS 模拟器（Device Hub）

Xcode 27+ 使用 Device Hub，而不是旧的 Simulator：

```bash
open -a "Device Hub"
# 或
open /Applications/Xcode.app/Contents/Applications/DeviceHub.app
```

也可在 Xcode 菜单：**Xcode → Open Developer Tool → Device Hub**。

按需启动一台设备（示例）：

```bash
xcrun simctl boot "iPhone 17"
```

若已 Booted，再执行会提示当前状态已是 Booted，可忽略。

在 Components / Platforms 中确认已安装 **iOS** 运行时（本机为 iOS 27.2 即可）。

---

## 3. 运行 Flutter 移动端

**必须在 Flutter 项目根目录执行**（有 `pubspec.yaml` 的目录），不要在 `backend/` 下跑：

```bash
# 若当前在 backend/
cd ../apps/meetnote_app

# 若当前在仓库根 meetnote/
cd apps/meetnote_app

flutter pub get
flutter devices
flutter run -d "iPhone 17"
```

也可用设备 ID：

```bash
flutter run -d B52DE37F-89E3-45E1-AD6F-AD3357F5E6D1
```

常见错误：

| 现象 | 原因 | 处理 |
|------|------|------|
| `No pubspec.yaml file found` | 当前目录不是 Flutter 工程 | `cd` 到 `apps/meetnote_app` |
| `Unable to find application named 'Simulator'` | Xcode 27 已无 Simulator.app | 用 `open -a "Device Hub"` |
| `flutter devices` 没有 iPhone | `xcode-select` 仍指向 CLT，或未装 iOS 运行时 | 见第 0、2 节 |

---

## 4. 对接 Job API 与总结模型（App 内设置）

### 4.1 分析服务（转写 / 分人）

1. 打开 App → 右上角 **设置**
2. 填写：
   - **服务地址**（按运行环境选）：

     | 环境 | 地址 |
     |------|------|
     | iOS 模拟器 | `http://127.0.0.1:8000` |
     | Android 模拟器 | `http://10.0.2.2:8000` |
     | 真机 | `http://<电脑局域网IP>:8000` |

   - **访问令牌**：与后端一致，例如 `dev-token`
3. 点 **测试连接**，成功后再 **保存**
4. 回到会议详情 → **开始分析**  
   流程：上传音频 → 轮询 Job → 拉取说话人/片段 → 写入本地 → 删除远端临时任务

### 4.2 总结模型（云 API / 本地 LLM）

默认模式为 **云 API（BYOK）**。客户端直连你填写的地址，不经开发者服务器。

**云 API 示例（OpenAI 兼容）：**

| 字段 | 示例 |
|------|------|
| Base URL | `https://api.openai.com/v1` 或 DeepSeek / 通义兼容端点 |
| API Key | 你的 Key |
| 模型名 | `gpt-4o-mini` / `deepseek-chat` |

**本地 LLM 示例（Ollama）：**

```bash
ollama serve
ollama pull qwen2.5:7b
```

| 字段 | 示例 |
|------|------|
| Base URL | `http://127.0.0.1:11434/v1`（真机改为电脑局域网 IP） |
| 模型名 | `qwen2.5:7b` |
| API Key | 可留空 |

在会议详情 → **生成总结**。可重新生成、编辑 Markdown、复制导出。

---

## 5. Flutter Web（可选）

网页端不走本地 SQLite，直接读写自托管后端的会议 API；总结经 `/v1/llm/*` 转发。

```bash
# 构建静态资源
cd apps/meetnote_app
flutter build web --release

# 后端默认会挂载 ../apps/meetnote_app/build/web 到 /
cd ../../backend
source .venv/bin/activate
MEETNOTE_ACCESS_TOKEN=dev-token \
  uvicorn app.main:app --host 0.0.0.0 --port 8000
```

浏览器打开 http://127.0.0.1:8000/ ，在设置中填写同一后端地址与 Token，即可上传音频、分析与生成总结。

开发热重载也可用：

```bash
cd apps/meetnote_app
flutter run -d chrome --web-browser-flag "--disable-web-security"
```

（本地联调时 Chrome 需能访问 `http://127.0.0.1:8000`；正式部署由后端同域提供静态页，无 CORS 问题。）

---

## 6. 推荐终端布局

开两个终端窗口：

**终端 A — 后端**

```bash
cd backend
source .venv/bin/activate
MEETNOTE_ACCESS_TOKEN=dev-token uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

**终端 B — App**

```bash
cd apps/meetnote_app
flutter run -d "iPhone 17"
```

---

## 相关文档

- [进度总览与分期目标](./status.md)
- [架构设计](./architecture.md)
- [产品需求 PRD](./PRD.md)
- [后端 README](../backend/README.md)
- [移动端 README](../apps/meetnote_app/README.md)
