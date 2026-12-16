# MeetNote Backend

自托管分析后端：接收音频 → 异步 Job → 返回说话人 + 对话片段（P0）；会议存储、整场同步、LLM 转发（P1）。

默认引擎是 **Mock**（固定样例对话）。真实转写/分人已接入 **FunASR**（`MEETNOTE_ASR_ENGINE=funasr`）。

端到端本地运行（后端 + iOS Device Hub + Flutter）见 **[docs/run.md](../docs/run.md)**。

## 和 Java 的大致对应

| Python / FastAPI | 类似 Java |
|------------------|-----------|
| `app/main.py` | `Application` + 启动钩子 |
| `app/api/*.py` | `@RestController` |
| `app/jobs/service.py` | Service 层 |
| `app/jobs/worker.py` | 后台 Worker / 消费者 |
| `app/pipeline/*` | 可替换的 ASR 适配器 |
| `app/models/*` | JPA Entity |
| `Depends` / `deps.py` | Spring 注入 + 拦截鉴权 |

## 本地启动（推荐，无需 Docker）

需要 Python 3.9+（当前仓库已按 3.9 兼容写法落地；有 3.11/3.12 更好）。  
联调时建议 `--host 0.0.0.0`，便于模拟器 / 真机访问。

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
MEETNOTE_ACCESS_TOKEN=dev-token \
  uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

启动日志里会打印访问令牌，例如：

```text
Access token (Authorization: Bearer <token>): xxxxx
```

令牌也会写入 `data/access_token`。也可用环境变量固定：

```bash
export MEETNOTE_ACCESS_TOKEN=dev-token
```

## 接口一览

均需请求头：`Authorization: Bearer <token>`（`/v1/health` 除外）。完整契约见 `packages/api-spec/openapi.yaml`。

| 方法 | 路径 | 说明 |
|------|------|------|
| GET | `/v1/health` | 健康检查 |
| POST | `/v1/jobs` | multipart 上传音频，返回 `job_id` |
| GET | `/v1/jobs/{id}` | 任务状态 |
| GET | `/v1/jobs/{id}/result` | `speakers[]` + `segments[]` |
| DELETE | `/v1/jobs/{id}` | 删除任务与临时音频 |
| GET / POST | `/v1/meetings` | 会议列表 / 上传新建 |
| GET / PATCH / DELETE | `/v1/meetings/{id}` | 详情 / 更新 / 软删除 |
| PUT | `/v1/meetings/{id}/summary` | 保存总结 |
| GET / PUT | `/v1/meetings/{id}/audio` | 音频下载 / 上传 |
| POST | `/v1/sync` | 整场会议推送 + 拉取 |
| POST | `/v1/llm/chat` | 网页端 LLM 转发 |
| POST | `/v1/llm/test` | LLM 连通性测试 |

交互文档：启动后打开 http://127.0.0.1:8000/docs

### 快速自测

```bash
TOKEN=$(cat data/access_token)

curl -s http://127.0.0.1:8000/v1/health | jq

curl -s -X POST http://127.0.0.1:8000/v1/jobs \
  -H "Authorization: Bearer $TOKEN" \
  -F "file=@/path/to/sample.m4a" \
  -F "language=zh" | jq

# 轮询状态，succeeded 后取结果
curl -s http://127.0.0.1:8000/v1/jobs/<job_id>/result \
  -H "Authorization: Bearer $TOKEN" | jq
```

## 启用真实 FunASR

依赖较重（PyTorch + 模型权重，首次下载数 GB），与 Mock 路径分开安装。

```bash
# 系统依赖：音频转码
brew install ffmpeg   # macOS；Linux 可用 apt install ffmpeg

cd backend
source .venv/bin/activate
pip install -r requirements.txt
pip install -r requirements-funasr.txt

MEETNOTE_ACCESS_TOKEN=dev-token \
MEETNOTE_ASR_ENGINE=funasr \
MEETNOTE_DEVICE=cpu \
  uvicorn app.main:app --host 0.0.0.0 --port 8000
```

说明：

| 项 | 说明 |
|----|------|
| 管线 | Paraformer-zh 转写 + FSMN-VAD + CT-Punc + CAM++ 说话人 |
| 缓存目录 | `./data/models`（可用 `MEETNOTE_MODEL_DIR` / 挂载卷） |
| 设备 | `cpu` / `cuda` / `mps`（Apple Silicon 可试 `mps`） |
| 健康检查 | `/v1/health` 的 `model_ready`；预热失败时 `status=degraded` |
| 中文优先 | 英文可用但质量弱于中文 |

有 GPU 时：

```bash
MEETNOTE_DEVICE=cuda MEETNOTE_ASR_ENGINE=funasr uvicorn app.main:app --host 0.0.0.0 --port 8000
```

切回 Mock：

```bash
MEETNOTE_ASR_ENGINE=mock uvicorn app.main:app --host 0.0.0.0 --port 8000
```

## Docker Compose

```bash
cd deploy
docker compose up --build
```

会启动 Postgres + API。数据卷挂载在 `backend/data/`。  
Compose 默认仍是 Mock；要在镜像里跑 FunASR，需自行把 `requirements-funasr.txt` 打进镜像并设置 `MEETNOTE_ASR_ENGINE=funasr`（镜像体积会显著增大）。

## 目录结构

```text
backend/
├── app/
│   ├── api/          # HTTP 路由
│   ├── jobs/         # 任务服务、进程内队列、Worker
│   ├── pipeline/     # ASR 适配（mock / funasr）
│   ├── models/       # SQLAlchemy 模型
│   ├── schemas/      # 请求/响应 DTO
│   ├── storage/      # 上传文件落盘
│   ├── config.py
│   ├── deps.py       # Bearer 鉴权
│   └── main.py
├── requirements.txt
├── requirements-funasr.txt
├── Dockerfile
└── .env.example
```

## 下一步

1. P1：会议存储、同步、LLM 转发  
2. FunASR Docker 专用镜像与 GPU compose 示例  

