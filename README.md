# MeetNote

开源、可自托管的会议录音与智能纪要工具。

录音在手机或网页完成，说话人分离与转写跑在你自己的分析后端；会议总结对接你自备的云 API（BYOK）或本机 LLM（如 Ollama）。**没有官方云托管**——音频与文本只出现在你的设备、你的自托管服务，以及你主动选择的模型服务商。

| | |
|---|---|
| 仓库 | https://github.com/wei63w/meetnote |
| 许可证 | [MIT](./LICENSE) |
| 进度 | [docs/status.md](./docs/status.md) |
| 本地运行 | [docs/run.md](./docs/run.md) |

---

## 能做什么

### 移动端（P0）

- 会议录音（暂停 / 继续 / 结束）、本地 SQLite + 音频落盘  
- 导入已有音频（m4a / wav / mp3）  
- 上传到自托管后端：转写 + 说话人分离（默认 Mock，可选 FunASR）  
- 对话列表：改名、时间码跳播、复制单条 / 全文  
- 会议总结：云 API 或本地 LLM，客户端直连；可编辑、复制 Markdown  
- 可选「同步到我的服务器」（默认关闭）

### 网页端 + 多端（P1）

- Flutter Web：上传音频、会议列表 / 详情、播放、分析、总结  
- 后端会议存储、整场同步（`POST /v1/sync`）  
- 网页端总结经后端 `/v1/llm/*` 转发（规避浏览器 CORS）  
- `flutter build web` 产物可由后端挂载到同端口 `/`

### 尚未做（P2）

- 电脑端 Tauri 壳、系统音频捕获、本机 Ollama 一键探测  

---

## 架构一览

```text
手机 App / 网页  ──上传音频 / 拉结果──►  自托管分析后端（FastAPI）
       │                                      │
       │ 总结（移动：直连）                     ├─ Job Worker（Mock / FunASR）
       └─ 总结（网页：经后端转发）──────────────┤
                                              └─ 会议存储 + 同步（P1）
云 LLM / 本地 Ollama  ◄── 你配置的 Base URL + Key
```

详细设计见 [docs/architecture.md](./docs/architecture.md)，产品范围见 [docs/PRD.md](./docs/PRD.md)。

---

## 仓库结构

```text
meetnote/
├── apps/meetnote_app/     # Flutter：iOS / Android / Web
├── backend/               # FastAPI 分析后端 + 会议存储
├── packages/api-spec/     # OpenAPI 契约
├── deploy/                # Docker Compose / FunASR 镜像
└── docs/                  # PRD、架构、运行指南、进度
```

---

## 快速开始

需要：Python 3.9+、Flutter 3.x；iOS 联调还需 Xcode（含 Device Hub）。

### 1. 启动后端

```bash
cd backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
MEETNOTE_ACCESS_TOKEN=dev-token \
  uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

- 健康检查：http://127.0.0.1:8000/v1/health  
- 交互文档：http://127.0.0.1:8000/docs  
- 默认 ASR 为 **Mock**（无需模型）；真实转写见 [backend/README.md](./backend/README.md)  

### 2. 运行移动端

```bash
# Xcode 27+：用 Device Hub，不要 open -a Simulator
open -a "Device Hub"

cd apps/meetnote_app
flutter pub get
flutter run -d "iPhone 17"
```

App → 设置中填写：

| 项 | 示例 |
|----|------|
| 分析服务地址 | 模拟器 `http://127.0.0.1:8000`；真机用电脑局域网 IP |
| 访问令牌 | 与后端 `MEETNOTE_ACCESS_TOKEN` 一致（如 `dev-token`） |

### 3. 运行网页端（可选）

```bash
cd apps/meetnote_app
flutter build web --release

cd ../../backend
source .venv/bin/activate
MEETNOTE_ACCESS_TOKEN=dev-token \
  uvicorn app.main:app --host 0.0.0.0 --port 8000
```

浏览器打开 http://127.0.0.1:8000/ ，在设置中填同一后端地址与 Token，即可上传 → 分析 → 总结。

完整联调说明（真机、FunASR、Ollama、Docker）见 **[docs/run.md](./docs/run.md)**。

### 打包发布

| 产物 | 命令 |
|------|------|
| 后端 Docker 镜像 + wheel | `./scripts/build_backend_package.sh` |
| Android APK / iOS IPA | `./scripts/build_mobile_release.sh` |

细节与签名前提见 **[docs/packaging.md](./docs/packaging.md)**。

---

## 主要 API（节选）

均需 `Authorization: Bearer <token>`（`/v1/health` 除外）。完整契约：[packages/api-spec/openapi.yaml](./packages/api-spec/openapi.yaml)

| 方法 | 路径 | 说明 |
|------|------|------|
| GET | `/v1/health` | 健康检查 |
| POST | `/v1/jobs` | 上传音频创建分析任务 |
| GET | `/v1/jobs/{id}/result` | 说话人 + 对话片段 |
| GET / POST | `/v1/meetings` | 会议列表 / 上传新建 |
| POST | `/v1/meetings/{id}/analyze` | 对已存音频排队转写 |
| POST | `/v1/sync` | 整场会议推送 + 拉取 |
| POST | `/v1/llm/chat` | 网页端 LLM 转发 |

---

## 隐私原则

1. **无官方托管**：开发者不运营公共会议云，也不中转你的音频 / 转写 / API Key。  
2. **数据去向透明**：本地存储、自托管后端、以及你填写的模型服务商——仅此三处。  
3. **同步默认关闭**：开启前会明确告知「音频与文本将保存在你配置的服务器上」。  
4. **网页端 Key**：默认只存在当前浏览器；经后端转发时，后端不应把 Key / 正文写入日志。

---

## 文档

| 文档 | 说明 |
|------|------|
| [docs/status.md](./docs/status.md) | 已完成 / 未完成 / 分期目标 |
| [docs/run.md](./docs/run.md) | 本地运行与联调 |
| [docs/packaging.md](./docs/packaging.md) | 手机 release / 后端 Docker·wheel 打包 |
| [docs/PRD.md](./docs/PRD.md) | 产品需求 |
| [docs/architecture.md](./docs/architecture.md) | 架构设计 |
| [backend/README.md](./backend/README.md) | 后端、FunASR、Docker |
| [apps/meetnote_app/README.md](./apps/meetnote_app/README.md) | Flutter 客户端 |

---

## 路线图

| 阶段 | 内容 | 状态 |
|------|------|------|
| P0 | 手机录音 → 分析 → 对话 → 总结 | ✅ |
| P1 | 会议存储、同步、Flutter Web | ✅ 骨架可用 |
| P2 | Tauri 电脑端、系统音频 | ⬜ |
| 远期 | 多 Worker、实时转写、更多 ASR | ⬜ |

---

## 贡献与许可

欢迎 Issue / PR。提交前请先对照 [docs/status.md](./docs/status.md) 与现有架构，避免引入官方云依赖或把用户数据发往第三方「默认托管」。

本项目以 [MIT License](./LICENSE) 发布。
