# MeetNote App（Flutter · M1）

手机端 MVP 第一刀：按 OpenDesign 原型实现 **会议列表 / 录音 / 本地播放与删除**。

## 已实现

- 会议列表、搜索、空状态
- 录音（暂停 / 继续 / 结束确认）
- 本地 SQLite + m4a 音频文件
- 会议详情播放、改标题、删除（含本地音频）

## 尚未实现（后续里程碑）

- 对接分析后端 Job API / FunASR
- 对话列表与会议总结
- 云 API / 本地 LLM 设置页

## 运行

```bash
cd apps/meetnote_app
flutter pub get
flutter run
```

真机请允许麦克风权限。原型参考：`docs/design/mobile-prototype.html`。

## 配色

对齐原型 tokens：冷色底 `#F4F6FA`，主色 `#1F5CFF`，录音页深色 `#0A0E1A`。
