# m4s 合并工具

把 B 站等网站下载得到的两个 `.m4s` 文件（一个视频流 + 一个音频流）**无损合成**成一个能直接双击播放的 `.mp4`。

Windows 图形界面小工具，**零安装**（用系统自带的 PowerShell + WinForms，不用装 Python、不用装 .NET SDK），不转码、几秒完成、画质音质零损失。

![界面截图](docs/screenshot.png)

## 为什么需要它

很多网站的高清视频是音视频分离的：

- `xxx_video.m4s` —— 只有画面，没有声音
- `xxx_audio.m4s` —— 只有声音，没有画面

单独打开任何一个都不完整。这个工具把它们按原始编码直接装进一个 mp4 容器里（`-c copy`，不重新编码），速度只取决于硬盘，画质音质一点不掉。

## 快速开始

1. 下载本仓库：右上角 **Code → Download ZIP**，解压到一个文件夹（**路径里最好别有中文以外的问题，放哪都行**）
2. 双击 **`M4sMerger.bat`**
3. 把两个 `.m4s` 文件（或直接拖一整个文件夹）拖进窗口
4. 点 **「开始合并」**，等状态变成绿色「完成」

mp4 就生成在 m4s 文件旁边，文件名自动去掉 `_video` / `_audio` 后缀。

> 也可以把小图标拖到桌面上当快捷方式用（右键 bat → 发送到 → 桌面快捷方式）。

## 依赖：ffmpeg

工具本身不含 ffmpeg，会按这个顺序自动找：

1. 工具同目录下的 `ffmpeg.exe`（或 `bin\ffmpeg.exe`）—— **最推荐，绿色便携**
2. 系统 `PATH` 里的 `ffmpeg.exe`
3. 常见安装位置（剪映 / MSST / MitaCore 里自带的 ffmpeg）

如果都找不到，窗口顶部会红字提示。下载一个 `ffmpeg.exe` 放到工具目录即可：

```powershell
winget install Gyan.FFmpeg
```

或者从 https://www.gyan.dev/ffmpeg/builds/ 下 `ffmpeg-release-essentials.zip`，解压出 `bin\ffmpeg.exe`。

## 功能

- **拖拽加入**：一次拖很多个文件、拖一整个文件夹都行
- **自动配对**：识别 `_video` / `_audio` 后缀（`_` `-` `.` 三种分隔符都认），同一目录下自动配成一对
- **没标记也能配**：文件名不含标记时，同目录按顺序两两配对
- **只下到音频也能处理**：单独一个流会直接转封装成 mp4，不会硬拼报错
- **批量排队**：一个个跑，状态用颜色区分（等待 / 处理中 / 完成 / 失败）
- **失败有原因**：直接把 ffmpeg 最后几行错误显示在运行记录里，不用自己猜
- **不覆盖旧文件**：目标同名时自动生成 `名字 (2).mp4`
- **不会静默崩**：万一界面出错会弹提示并把堆栈写进 `%TEMP%\m4s_merger_error.log`

## 命令行用法

不想开窗口的，可以走命令行版：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File m4s-merge.ps1 视频_video.m4s 音频_audio.m4s
```

或者把两个文件拖到 **`m4s-merge-cli.bat`** 上（会开黑窗口显示结果）。

## 文件说明

| 文件 | 作用 |
| --- | --- |
| `M4sMerger.bat` | **主入口**，双击开界面；拖文件到它身上 = 开界面并预加载这些文件 |
| `M4sMerger.ps1` | 图形界面本体（WinForms），不用单独双击它 |
| `m4s-merge.ps1` | 命令行版，输入两个文件路径 |
| `m4s-merge-cli.bat` | 命令行版的黑窗口入口 |
| `合并m4s.bat` | 旧名字的兼容入口（给之前做的桌面快捷方式留着），现在只是转发到界面版 |

`M4sMerger.ps1` 和 `m4s-merge.ps1` 必须和 bat 待在同一个文件夹里。

## 常见问题

**问：双击没反应？**
答：看窗口顶部是不是红字写着找不到 ffmpeg。另外 Windows 可能拦截了从网上下载的 zip —— 右键 zip → 属性 → 勾「解除锁定」后再解压。

**问：合并失败 / 卡住？**
答：最常见是这两个 m4s 不是同一个视频的（下载时混了），或者文件没下完整。把 ffmpeg 错误行发出来就能看出来。

**问：只下到音频能合吗？**
答：可以，会转封装成 mp4（里面只有音轨）。想要 m4a 的重命名为 `.m4a` 也能播。

**问：为什么不用 exe？**
答：PowerShell 脚本是明文的，你能一眼看清它只干了「调 ffmpeg 拼合」这一件事，不会偷偷做别的；也不用担心捆绑。想打包成 exe 可以用 [PS2EXE](https://github.com/MScholtes/PS2EXE)，但需要自己装。

**问：支持 macOS / Linux 吗？**
答：不支持，界面是 Windows 的 WinForms。命令行思路一样，改一行 ffmpeg 调用即可。

## 它是怎么工作的

核心就一行：

```
ffmpeg -i 视频.m4s -i 音频.m4s -c copy -movflags +faststart 输出.mp4
```

`-c copy` 表示流复制（不重新编码），`-movflags +faststart` 把索引挪到文件头，网页/手机播放时能边下边播。

## 许可

MIT，随便用、随便改，出问题别找我 😄
