# MeetNote App（Flutter）

客户端覆盖 **iOS / Android（P0）** 与 **Web（P1）**：录音或上传 → 分析对话 → 生成会议总结。

## 已实现

**移动端**

- 会议列表、搜索、空状态  
- 录音（暂停 / 继续 / 结束确认）  
- 本地 SQLite + m4a；详情播放、拖动进度、删会议、导入音频  
- Job API：设置地址 / Token、上传轮询、对话列表、说话人改名  
- 时间码跳播、复制单条 / 全文  
- 总结：云 API BYOK + 本地 LLM；生成 / 重生成 / 编辑 / 复制 Markdown  
- 转写语言、隐私说明、可选「同步到我的服务器」

**网页端**

- 远程会议仓库（读写自托管后端）  
- 上传音频为主路径（浏览器录音不作为主路径）  
- 总结经后端 `/v1/llm/*` 转发  

## 运行

完整步骤见 **[docs/run.md](../../docs/run.md)**。

```bash
cd apps/meetnote_app
flutter pub get

# 移动端（Xcode 27+ 请用 Device Hub，不要 open -a Simulator）
flutter run -d "iPhone 17"

# 网页（开发）
flutter run -d chrome

# 网页（随后端静态部署）
flutter build web --release
```

> 不要在 `backend/` 下执行 `flutter run`。

## 配色

冷色底 `#F4F6FA`，主色 `#1F5CFF`，录音页深色 `#0A0E1A`。
