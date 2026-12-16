# MeetNote App（Flutter · 移动端）

手机端 MVP：录音 → 分析对话 → 生成会议总结。

## 已实现（P0）

- 会议列表、搜索、空状态  
- 录音（暂停 / 继续 / 结束确认）  
- 本地 SQLite + m4a；详情播放、拖动进度、删会议、**导入音频**  
- 设置：转写语言（中文 / English / 自动）  

- Job API：设置地址/Token、上传轮询、对话列表、说话人改名  
- 时间码跳播、复制单条/全文  
- 总结：云 API BYOK + 本地 LLM；生成 / 重生成 / 编辑 / 复制 Markdown  
- 设置页隐私说明  

## 尚未实现（P1+）

- 多端同步、网页端、文件导入音频  

## 运行

完整步骤见 **[docs/run.md](../../docs/run.md)**。

```bash
cd apps/meetnote_app
flutter pub get
flutter run -d "iPhone 17"
```

> 不要在 `backend/` 下执行 `flutter run`。  
> Xcode 27 请用 **Device Hub**，不要用 `open -a Simulator`。

## 配色

冷色底 `#F4F6FA`，主色 `#1F5CFF`，录音页深色 `#0A0E1A`。
