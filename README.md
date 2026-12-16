# MeetNote

开源、可自托管的会议录音与智能纪要工具（移动端优先）。

**隐私原则：** 无官方云托管；音频与文本只出现在你的设备、你的自托管后端、以及你选择的模型服务商。

## 文档入口

| 文档 | 说明 |
|------|------|
| [docs/status.md](./docs/status.md) | 进度总览：已完成 / 未完成 / 分期目标 |
| [docs/run.md](./docs/run.md) | 本地运行（后端 + iOS Device Hub + Flutter） |
| [docs/PRD.md](./docs/PRD.md) | 产品需求 |
| [docs/architecture.md](./docs/architecture.md) | 架构设计 |
| [backend/README.md](./backend/README.md) | 分析后端（Mock / FunASR） |
| [apps/meetnote_app/README.md](./apps/meetnote_app/README.md) | Flutter 移动端 |

## 当前阶段

P0 MVP 已闭环。P1 已提供会议存储、整场同步与网页端 LLM 转发 API；Flutter Web UI 仍待做。详见 [docs/status.md](./docs/status.md)。

公开仓库：https://github.com/wei63w/meetnote

## MVP 能力（P0）

- 手机录音、本地存储、播放与删除  
- 自托管分析后端：上传 → 转写 + 说话人分离（Mock 或 FunASR）  
- 对话列表、说话人改名、时间码跳播、复制  
- 会议总结：云 API（BYOK）或本地 LLM（如 Ollama），客户端直连  

## P1

- 会议存储 API、`POST /v1/sync`、`/v1/llm/chat|test`、会议分析  
- 移动端同步开关（设置中，默认关闭）  
- Flutter Web：`flutter build web` 后由后端挂载静态资源（见 [docs/run.md](./docs/run.md)） 

## 快速开始

```bash
# 1) 后端
cd backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
MEETNOTE_ACCESS_TOKEN=dev-token \
  uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload

# 2) 模拟器（Xcode 27+）
open -a "Device Hub"

# 3) App
cd ../apps/meetnote_app
flutter pub get
flutter run -d "iPhone 17"
```

完整步骤与联调地址见 [docs/run.md](./docs/run.md)。

## 许可证

[MIT](./LICENSE)
