# MeetNote 架构设计

| 字段 | 内容 |
|------|------|
| 文档版本 | v0.3 |
| 状态 | Draft |
| 更新日期 | 2026-12-10 |
| 对应 PRD | [PRD v0.6](./PRD.md) |

---

## 1. 设计目标

1. **多端共后端**：移动端（P0）、网页端（P1）、电脑端（P2）调用同一个自托管分析后端，不按端拆分后端  
2. **开发者零触达数据**：不存在官方托管服务；音频、转写文本、API Key 只出现在用户设备、用户自托管后端、用户选择的模型服务商  
3. **重计算放后端**：说话人分离与转写在后端完成；客户端只做录音、存储、展示、编辑  
4. **模型可替换**：ASR、说话人分离、LLM 都通过适配层接入，可换实现  
5. **MVP 尽量简单**：无账号体系、无消息队列集群、单机 Docker 可部署  

---

## 2. 系统总览

```mermaid
flowchart LR
    subgraph clients [客户端]
        Mobile["移动端 App<br/>iOS / Android（P0）"]
        Web["网页端（P1）"]
        Desktop["电脑端（P2）<br/>Tauri 包装 Flutter Web"]
    end

    subgraph selfhost [用户自托管]
        API["分析后端 API"]
        Worker["分析 Worker<br/>FunASR 转写 + 分人"]
        Store[("会议存储 Postgres<br/>P1 起")]
        LocalLLM["本地 LLM<br/>Ollama 等（可选）"]
    end

    CloudLLM["云 LLM 服务商<br/>用户自备 Key"]

    Mobile -->|上传音频 / 拉取结果| API
    Web --> API
    Desktop --> API
    API --> Worker
    API --> Store

    Mobile -->|总结：直连| CloudLLM
    Mobile -->|总结：直连| LocalLLM
    Desktop -->|总结：直连| CloudLLM
    Desktop -->|总结：直连| LocalLLM
    API -->|网页端总结：转发| CloudLLM
    API -->|网页端总结：转发| LocalLLM
```

### 2.1 组件职责

| 组件 | 职责 | 由谁运行 |
|------|------|----------|
| 移动端 App | 录音、本地 SQLite + 音频、播放、对话列表、改名、总结编辑、模型配置、直连 LLM | 用户手机 |
| 网页端 | 上传音频、会议管理与编辑、模型配置；总结请求经后端转发 | 浏览器（静态资源由后端提供） |
| 电脑端 | Tauri 壳 + Flutter Web UI；长时间录音、系统音频、本地存储、直连 LLM | 用户电脑 |
| 分析后端 API | 鉴权、接收上传、任务管理、返回对话片段、会议存储（P1）、LLM 转发（P1） | 用户服务器 / NAS / 电脑 |
| 分析 Worker | 音频转码、FunASR 转写与说话人分离、片段合并 | 与 API 同机或同 Docker Compose |
| 本地 LLM | 会议总结（内网） | 用户自行部署（可选） |
| 云 LLM | 会议总结（云） | 用户选择的服务商 |

---

## 3. 关键数据流

### 3.1 移动端：录音 → 对话列表 → 总结（P0）

```mermaid
sequenceDiagram
    participant U as 用户
    participant M as 移动端
    participant A as 分析后端
    participant W as Worker
    participant L as LLM（云或本地）

    U->>M: 开始 / 结束录音
    M->>M: 保存音频 + 创建 Meeting(draft)
    U->>M: 开始分析
    M->>A: POST /v1/jobs（上传音频）
    A->>W: 入队
    A-->>M: job_id
    loop 轮询
        M->>A: GET /v1/jobs/{id}
        A-->>M: 状态 + 阶段
    end
    W-->>A: 片段 + 说话人
    M->>A: GET /v1/jobs/{id}/result
    A-->>M: segments[]
    M->>M: 写入本地 DB，展示对话列表
    M->>L: Chat Completions（转写文本 + 纪要 Prompt）
    L-->>M: 结构化总结
    M->>M: 保存总结
    M->>A: DELETE /v1/jobs/{id}（清除服务器副本）
```

要点：

- 总结由**客户端直连** LLM，后端不经手转写文本与 Key  
- MVP 下后端不长期保存会议；结果取回后删除任务数据（可配置保留时长，默认取回即删）  

### 3.2 网页端：上传 → 分析 → 总结（P1）

```mermaid
sequenceDiagram
    participant B as 浏览器
    participant A as 分析后端
    participant W as Worker
    participant L as LLM（云或本地）

    B->>A: POST /v1/meetings（上传音频，令牌鉴权）
    A->>W: 入队分析
    W-->>A: 写入会议存储
    B->>A: GET /v1/meetings/{id}
    A-->>B: 对话片段
    B->>A: POST /v1/llm/chat（携带模型配置 + Key）
    A->>L: 原样转发
    L-->>A: 结果
    A-->>B: 结果
    B->>A: PUT /v1/meetings/{id}/summary
```

为什么网页端要经后端转发：

- 很多云 API 不允许浏览器跨域（CORS）直接调用  
- HTTPS 页面不能请求内网 `http://192.168.x.x` 的本地 LLM（混合内容限制）  
- 转发方是**用户自己的后端**，不违背「开发者零触达」原则  

转发约束：

- Key 由浏览器随请求携带，后端**不持久化、不写日志**  
- 请求与响应正文不写日志  
- 只转发 OpenAI 兼容的 `chat/completions` 与 `models` 接口，防止被当成通用代理  

### 3.3 多端同步（P1）

```mermaid
flowchart LR
    Mobile["移动端<br/>本地 SQLite"] -->|开启同步后：推送 / 拉取| API["分析后端"]
    API --> Store[("会议存储<br/>Postgres + 音频目录")]
    Web["网页端"] --> API
    Desktop["电脑端<br/>本地 SQLite"] -->|可选同步| API
```

- 移动端同步默认关闭；开启后按**整场会议**上传 Meeting、Speaker、Segment、Summary 与音频  
- 每场会议带 `version`（或 `updated_at` + 内容校验）；冲突时提示用户选择保留本地或服务器版本，不静默覆盖  
- 删除：整场会议软删除（`deleted_at`）后同步到各端，再清理本地数据  
- **同步粒度（已决议）**：整场会议，不做按片段 / 按字段的细粒度增量  

---

## 4. 数据模型

各端本地库与后端会议存储共用同一套字段定义。

```mermaid
erDiagram
    MEETING ||--o{ SPEAKER : has
    MEETING ||--o{ SEGMENT : has
    MEETING ||--o| SUMMARY : has
    MEETING ||--o{ JOB : has
    SPEAKER ||--o{ SEGMENT : speaks

    MEETING {
        string id "UUID"
        string title
        datetime started_at
        int duration_ms
        string status "draft/processing/ready/failed"
        string audio_path
        string language
        datetime updated_at
        datetime deleted_at
    }
    SPEAKER {
        string id
        string meeting_id
        string label "SPEAKER_00"
        string display_name "张三"
        string color
    }
    SEGMENT {
        string id
        string meeting_id
        string speaker_id
        int start_ms
        int end_ms
        string text
    }
    SUMMARY {
        string meeting_id
        string overview
        json topics
        json decisions
        json action_items
        json risks
        string markdown "用户编辑后的最终版本"
        string model "生成所用模型名"
        datetime generated_at
        datetime updated_at
    }
    JOB {
        string id
        string meeting_id
        string stage "uploading/diarizing/transcribing/aligning/done"
        string status "queued/running/succeeded/failed"
        string error_code
        string error_message
    }
```

LLM 配置（`LlmProviderConfig`）**只存在客户端**，不进入后端：

| 字段 | 云 API | 本地 LLM |
|------|--------|----------|
| `mode` | `cloud`（首次安装默认） | `local` |
| `base_url` | 必填 | 必填 |
| `api_key` | 必填，存安全存储 | 可空 |
| `model` | 必填 | 必填 |
| `prompt_template` | 内置默认 | 内置默认 |

两种模式的配置各存一份，切换模式不互相覆盖。

---

## 5. 分析后端设计

### 5.1 模块

```
backend/
├── api/            # HTTP 接口、鉴权、上传
├── jobs/           # 任务状态机、队列（状态写入 Postgres）
├── pipeline/
│   ├── audio.py        # 转码为 16kHz 单声道 wav（ffmpeg）
│   ├── funasr_runner.py # FunASR 转写 + 说话人分离（默认）
│   └── postprocess.py  # 片段合并、说话人标签规范化
├── storage/        # 会议存储（P1，Postgres）
├── llm_proxy/      # 网页端 LLM 转发（P1）
└── web/            # Flutter Web 构建产物（P1）
```

推荐实现：Python + FastAPI。FunASR 为 Python 生态，与后端同进程 / 同 Compose 部署最自然。

### 5.2 流水线

```
上传音频
  → 转码（ffmpeg → 16kHz mono wav）
  → FunASR 推理（转写 + 时间戳 + 说话人标签，一次产出）
  → 后处理（合并连续同说话人片段、规范化 SPEAKER_xx）
  → 输出 segments[]
```

- **默认方案：FunASR**（中文优先）  
  - 转写：Paraformer 系（如 `paraformer-zh`）  
  - 说话人：FunASR 自带说话人识别 / 分离能力（如 cam++ 相关管线）  
  - 标点与时间戳：使用 FunASR 官方推荐组合，减少自研对齐  
- 可通过环境变量指定模型名、设备（`cuda` / `cpu`）、语言、说话人数提示  
- 模型权重首次启动下载并缓存到挂载卷；之后可完全离线运行  
- 适配层保留替换接口：若英文或特殊场景需要，后续可插入 Whisper 等备选实现，但不作为默认路径  
- 英文会议：FunASR 可用，但预期弱于中文；产品文案标明「中文优先」  

### 5.3 任务与并发

- MVP：进程内队列 + **Postgres** 记录任务与会议状态，单 Worker 串行处理  
- 需要并发时再引入 Redis + 多 Worker，不在 MVP 引入  
- 任务阶段：`queued → uploading → transcribing → postprocessing → done / failed`（FunASR 一体推理，不再拆 diarizing / aligning 两段对外暴露；内部日志可细分）  
- 失败记录 `error_code`（如 `AUDIO_DECODE_FAILED`、`MODEL_LOAD_FAILED`、`OUT_OF_MEMORY`），客户端据此显示可读文案  

### 5.4 API（v1）

所有接口需 `Authorization: Bearer <访问令牌>`。

| 方法 | 路径 | 说明 | 阶段 |
|------|------|------|------|
| GET | `/v1/health` | 健康检查、模型就绪状态、后端版本 | P0 |
| POST | `/v1/jobs` | 上传音频，参数：语言、说话人数提示；返回 `job_id` | P0 |
| GET | `/v1/jobs/{id}` | 任务状态与当前阶段 | P0 |
| GET | `/v1/jobs/{id}/result` | 返回 `speakers[]` + `segments[]` | P0 |
| DELETE | `/v1/jobs/{id}` | 删除任务与临时音频 | P0 |
| GET / POST | `/v1/meetings` | 会议列表 / 上传音频新建会议 | P1 |
| GET / PATCH / DELETE | `/v1/meetings/{id}` | 会议详情 / 更新标题、说话人名 / 删除 | P1 |
| PUT | `/v1/meetings/{id}/summary` | 保存总结 | P1 |
| GET | `/v1/meetings/{id}/audio` | 音频流（支持 Range，用于拖动播放） | P1 |
| POST | `/v1/sync` | 按整场会议同步：推送本地变更会议、拉取服务器更新会议列表 | P1 |
| POST | `/v1/llm/chat` | LLM 转发（仅网页端使用） | P1 |
| POST | `/v1/llm/test` | 测试连接转发 | P1 |

API 定义以 OpenAPI 文件维护，各端客户端代码由其生成，保证多端一致。

### 5.5 鉴权

- 首次启动生成随机访问令牌，打印在日志并写入数据卷；可通过环境变量覆盖  
- 不做用户注册登录；一套部署视为一个用户 / 团队的数据空间  
- 建议通过反向代理（Caddy / Nginx）提供 HTTPS；局域网使用时允许 HTTP，但客户端要提示风险  

---

## 6. 客户端设计

### 6.1 技术选型与复用（已决议）

| 端 | 技术 | 说明 |
|----|------|------|
| 移动端 | **Flutter**（iOS / Android） | P0 主客户端 |
| 网页端 | **Flutter Web** | 与移动端共用 Dart UI / 领域层；随后端静态资源部署 |
| 电脑端 | **Tauri + Flutter Web** | Tauri 提供桌面壳、系统音频、本地文件与进程能力；界面复用 Flutter Web 构建产物 |

为何不用 Flutter Desktop 而用 Tauri：

- 用户明确要求电脑端用 Tauri（包体积小、便于系统音频与本机进程集成）  
- Flutter UI 通过 Web 构建嵌入 Tauri WebView，避免再维护一套 Flutter Desktop 原生壳  
- 系统音频、本机 Ollama 探测、可选内置后端启动，放在 Tauri（Rust）插件中，经 JS Bridge / 自定义协议与 Flutter Web 通信  

风险与对策：

- Flutter Web 首屏体积偏大 → 代码分割、延迟加载非录音路径；电脑端可预加载本地资源  
- WebView 与 Flutter 插件能力差异 → 电脑端录音不走浏览器 API，走 Tauri 原生插件  
- 调试链路更长（Dart → Web → Tauri）→ P2 再投入电脑端，P0/P1 先稳移动与网页  

### 6.2 分层

```
UI 层            Flutter 页面与组件（移动 / Web 共用；电脑端复用 Web 构建）
状态层           会议列表、详情、设置、录音状态
领域层           Meeting / Speaker / Segment / Summary 及规则（Dart 包）
服务层
  ├── RecorderService    录音（移动：Flutter 插件；电脑：Tauri 原生；网页：非主路径）
  ├── StorageService     本地 SQLite + 文件（网页端改为调用后端）
  ├── AnalysisClient     调用分析后端（由 OpenAPI 生成 Dart 客户端）
  ├── LlmClient          OpenAI 兼容调用；直连或经后端转发两种实现
  ├── SecretStore        API Key 安全存储（flutter_secure_storage / Tauri 钥匙串）
  └── SyncService        多端同步（P1）
```

### 6.3 各端差异

| 能力 | 移动端 | 网页端 | 电脑端 |
|------|--------|--------|--------|
| 技术 | Flutter | Flutter Web | Tauri 壳 + Flutter Web |
| 录音 | 麦克风；后台录音（iOS 音频后台模式，Android 前台服务） | 不作为主路径 | Tauri 原生：麦克风 + 系统音频 |
| 本地存储 | SQLite + 文件 | 无（数据在后端） | SQLite + 文件（经 Tauri） |
| Key 存储 | Keychain / EncryptedSharedPreferences | 浏览器本地存储或仅会话内 | 系统钥匙串（Tauri 插件） |
| LLM 调用 | 直连 | 经后端转发 | 直连 |
| 离线浏览 | 支持 | 不支持 | 支持 |

### 6.4 录音细节

- 格式：AAC（m4a），单声道 16–32 kHz，1 小时约 15–30 MB，兼顾体积与 FunASR 转写质量  
- 分段写盘：每隔若干分钟落一个分片，崩溃后可恢复已录部分；结束时合并  
- 电脑端系统音频：在 **Tauri Rust 插件**中实现——macOS 使用 ScreenCaptureKit；Windows 使用 WASAPI loopback；麦克风与系统音频混音为一路后再分析  

### 6.5 会议总结生成

- 输入：按时间排列的 `说话人显示名: 文本` 列表  
- 长会议超出模型上下文时：先按时间分块生成块摘要，再汇总为整场总结  
- 输出要求模型返回 JSON（概述、议题、决议、待办、风险），客户端校验后渲染；解析失败时退回纯 Markdown 展示  
- 用户编辑后保存为 `markdown` 字段；重新生成会覆盖，需二次确认  

---

## 7. 部署

### 7.1 单机 Docker Compose（推荐）

```yaml
services:
  db:
    image: postgres:16
    environment:
      POSTGRES_USER: meetnote
      POSTGRES_PASSWORD: meetnote
      POSTGRES_DB: meetnote
    volumes:
      - ./pgdata:/var/lib/postgresql/data

  meetnote:
    image: meetnote/backend:latest
    ports:
      - "8000:8000"
    depends_on:
      - db
    volumes:
      - ./data:/data          # 音频、访问令牌
      - ./models:/models      # FunASR 模型权重缓存
    environment:
      - DATABASE_URL=postgresql://meetnote:meetnote@db:5432/meetnote
      - MEETNOTE_DEVICE=cuda  # 或 cpu
      - MEETNOTE_ASR_ENGINE=funasr
      - MEETNOTE_ASR_MODEL=paraformer-zh
    # 有 NVIDIA GPU 时启用
    # deploy:
    #   resources:
    #     reservations:
    #       devices: [{ capabilities: [gpu] }]

  # 可选：本地 LLM
  ollama:
    image: ollama/ollama
    ports:
      - "11434:11434"
    volumes:
      - ./ollama:/root/.ollama
```

### 7.2 典型部署形态

| 形态 | 适用 | 说明 |
|------|------|------|
| 家用电脑 / Mac | 个人 | 局域网内手机访问；Apple Silicon 可用 CPU 或 MPS |
| NAS / 小主机 | 家庭 / 小团队 | 常开；无 GPU 时用较小 ASR 模型 |
| 云服务器（用户自购） | 外出也要用 | 必须配置 HTTPS；数据在用户自己的云主机 |
| 电脑端内置（P2） | 单机全离线 | 电脑端一键启动本机后端 |

---

## 8. 安全与隐私

| 风险 | 措施 |
|------|------|
| 开发者成为数据中转方 | 不提供官方托管后端与官方 LLM 代理 |
| API Key 泄露 | 客户端安全存储；后端转发不持久化、不写日志；日志脱敏 |
| 会议正文出现在日志 | 后端与客户端日志禁止记录片段文本与总结正文 |
| 后端被公网扫描访问 | 默认需访问令牌；文档推荐 HTTPS + 反向代理 |
| LLM 转发被滥用 | 仅放行 `chat/completions` 与 `models`；需访问令牌；可配置目标地址白名单 |
| 服务器残留音频 | MVP 取回结果即删除任务数据；同步开启前明确告知 |

---

## 9. 仓库结构（建议 Monorepo）

```
meetnote/
├── apps/
│   ├── flutter_app/    # Flutter：iOS / Android / Web（P0/P1）
│   └── desktop/        # Tauri 壳：加载 Flutter Web 构建 + 原生插件（P2）
├── backend/            # FastAPI + FunASR Worker + Postgres
├── packages/
│   └── api-spec/       # OpenAPI 定义（生成 Dart / Python 客户端）
├── deploy/             # docker-compose（含 Postgres）、反向代理示例
└── docs/
    ├── PRD.md
    └── architecture.md
```

---

## 10. 分阶段演进

| 阶段 | 架构变化 |
|------|----------|
| P0 | 移动端 + 后端 `/v1/jobs`；总结客户端直连；后端不长期存数据 |
| P1 | 后端增加会议存储、同步接口、LLM 转发、提供网页端静态资源 |
| P2 | 电脑端（Tauri + Flutter Web + 系统音频 + 本地存储）；可选内置后端实现单机离线 |
| 远期 | Redis 多 Worker 并发；实时转写（WebSocket 流式）；端侧小模型；Whisper 等 ASR 备选适配 |

---

## 11. 技术决策

### 11.1 已决议

| # | 决策 | 决议 | 说明 |
|---|------|------|------|
| 1 | 客户端框架 | **Flutter** | 移动端 + Flutter Web；一套 Dart UI |
| 2 | 电脑端壳 | **Tauri** | 包装 Flutter Web；系统音频与本机能力用 Rust 插件 |
| 3 | 后端会议存储 | **Postgres** | 任务状态与会议数据统一用 Postgres；Docker Compose 默认带 `db` 服务 |
| 4 | 转写 / 分人 | **FunASR** | 中文优先；转写与说话人一体管线；适配层可换备选引擎 |
| 5 | 同步粒度 | **整场会议** | 一场会整体推送 / 拉取；冲突提示用户选择，不按字段增量合并 |

### 11.2 决议附注

- **Flutter + Tauri**：不以 Flutter Desktop 为主路径，避免与 Tauri 双壳并存  
- **Postgres**：相对 SQLite 多一个容器，换取并发写入与后续团队场景扩展；本地开发可用 Compose 一键启动  
- **FunASR**：部署文档需写明模型下载源、磁盘占用与 GPU/CPU 推荐配置；英文场景质量需在 README 中诚实说明  
- **整场会议同步**：音频本就不增量变化；元数据体积小，整场同步实现简单、冲突语义清晰  

### 11.3 推荐开发顺序

见下方第 12 节。

---

## 12. 推荐开发顺序

**结论：先打通后端分析契约与假数据，再做移动端主路径；不要先堆完整 FunASR，也不要先做网页 / 电脑端。**

| 顺序 | 做什么 | 为什么 |
|------|--------|--------|
| 1 | 后端骨架：`/v1/health`、`/v1/jobs`、**Mock 结果**（固定样例对话列表） | 前端可以立刻联调，不堵在模型下载与 GPU 上 |
| 2 | 移动端 M1：录音、列表、播放、删除、本地 SQLite | 验证产品最核心的「能录」；不依赖真实 ASR |
| 3 | 移动端对接 Job API：上传 → 轮询 → 展示 Mock 对话列表 | 端到端主路径先通，UI 与状态机成型 |
| 4 | 后端接入 **FunASR 真推理**，替换 Mock | 此时接口已稳定，只换 Worker 实现 |
| 5 | 移动端总结：云 API BYOK + 本地 LLM（直连） | 不依赖后端转发；可与 FunASR 并行 |
| 6 | P1：Postgres 会议存储、整场同步、Flutter Web | 主路径已可用后再做多端 |
| 7 | P2：Tauri 壳、系统音频 | 最后做 |

原则：

1. **契约先行**：先定 OpenAPI，后端先 Mock，前端不空等模型  
2. **垂直切片**：每次交付一条可演示链路（录 → 出对话 → 出总结），而不是「前端全做完再开后端」  
3. **重模型后置**：FunASR 环境重，放在接口与 UI 跑通之后  
4. **多端后置**：网页 / 桌面依赖同步与稳定 API，放在移动端 MVP 之后  

---

## 修订记录

| 版本 | 日期 | 说明 |
|------|------|------|
| v0.1 | 2026-12-10 | 初稿：多端架构、数据流、后端 API、部署与安全 |
| v0.2 | 2026-12-10 | 决议：Flutter、Tauri、Postgres、FunASR；更新流水线、Compose、仓库结构与第 11 节 |
| v0.3 | 2026-12-10 | 同步粒度定为整场会议；新增第 12 节推荐开发顺序 |
