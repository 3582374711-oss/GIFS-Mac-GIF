# GIFS · Mac 录制 GIF

在 Mac 上框选一块屏幕，录成可以循环播放的 GIF。

Record a selected area of your Mac screen and save it as a looping GIF.

## 下载 / Download

需要 **macOS 14** 或更新系统。

1. 打开 [Releases](https://github.com/3582374711-oss/GIFS-Mac录制GIF/releases/latest)，下载 `GIFS-macOS.zip`。
2. 解压后把 `GIFS.app` 拖进「应用程序」。
3. 第一次打开如果系统提示无法验证开发者：在 Finder 里按住 Control 点 `GIFS.app`，选「打开」。

Requires **macOS 14** or later.

1. Open [Releases](https://github.com/3582374711-oss/GIFS-Mac录制GIF/releases/latest) and download `GIFS-macOS.zip`.
2. Unzip it and move `GIFS.app` into Applications.
3. If macOS says the developer cannot be verified, Control-click `GIFS.app` in Finder and choose Open.

## 使用 / How to use

控制条从左到右：

| 按钮 | 作用 |
| --- | --- |
| 取景框 | 屏幕变灰。按住鼠标拖出要录的范围，松开后绿框就套在那里。按 Esc 或右键取消。 |
| 录制 | 开始录。再点一次是暂停，可以挪框，接着录会接在后面。 |
| 停止 | 结束这一段。 |
| 数字 | 已经录了多少帧。 |
| 胶片 | 打开帧编辑：删除、改停留时间、加文字、预览。 |
| 下载箭头 | 保存成循环播放的 GIF。 |
| ··· | 截一帧、帧率、是否显示光标、是否高清。 |

The toolbar, from left to right:

| Button | What it does |
| --- | --- |
| Viewfinder | Dims the screen. Drag to choose the area, then release. Press Esc or right-click to cancel. |
| Record | Starts recording. Click again to pause. You can move the frame, then record more onto the same clip. |
| Stop | Ends the clip. |
| Number | How many frames you have. |
| Film | Opens the frame editor: delete frames, change how long each frame stays, add text, and preview. |
| Download | Saves a looping GIF. |
| ··· | Grab one frame, change the frame rate, show or hide the cursor, and turn high resolution on or off. |

绿框本身也可以直接拖：拖边缘移动，拖四个角改大小。框中间的点击会穿过去，可以直接操作后面的窗口。拖动时才会显示尺寸。录制中边线变红，这时不能拖框。

You can also drag the green frame itself. Drag an edge to move it, and drag a corner to resize it. Clicks in the middle pass through to the window behind it. The size is shown only while you drag. While recording, the border turns red and the frame stays put.

接了外接显示器时，每块屏幕各自变灰。在哪块屏幕上拖，就录哪块。默认绿框在这台 Mac 自己的屏幕上。

With an external display, each screen dims on its own. The screen you drag on is the one that gets recorded. The green frame starts on the Mac’s built-in screen.

第一次点「录制」时，系统会问屏幕录制权限，选允许。如果允许之后仍然录不上，退出 GIFS 再打开一次。

The first time you press Record, macOS asks for Screen Recording permission. Choose Allow. If recording still fails after you allow it, quit GIFS and open it again.

快捷键 / Shortcuts：

- `⌘U` 框选区域 / select an area
- `⌘R` 开始或暂停 / record or pause
- `⌘.` 停止 / stop
- `⌘T` 截一帧 / capture one frame
- `⌘E` 编辑帧 / edit frames
- `⌘S` 保存 GIF / save GIF

## 从源码构建 / Build from source

需要安装 Xcode 命令行工具。

Xcode Command Line Tools are required.

```bash
./build.sh
```

脚本会在桌面生成 `GIFS.app`。

The script writes `GIFS.app` to your Desktop.
