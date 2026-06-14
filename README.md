# Ableton 点阵字体包 · Pixel Font for Ableton Live

把 Ableton Live 的界面字体换成开源像素字体 [Fusion Pixel 12px](https://github.com/TakWolf/fusion-pixel-font),中文完整支持。适用 Live 11 / 12,macOS / Windows。

![上:原版字体;下:换成点阵之后](screenshots/before-after.png)

*上:原版。下:换好之后。*

## 下载

从 GitHub Releases 或分享链接下载 zip,解压。包里就三样:`fonts/` 里的 4 个字体、这份说明书、OFL.txt(开源许可证)。

懒得动手?把 repo 链接丢给你的 AI agent 就行。

## 安装(macOS)

1. 完全退出 Live(Cmd+Q)。
2. 访达打开「应用程序」,右键 `Ableton Live 12 Suite.app`(按你的版本)→「显示包内容」,进入 `Contents/App-Resources/Fonts/`。
3. 把这 4 个文件拷到别处存好——这就是备份,还原全靠它:

   ```
   AbletonSans-Light.ttf
   AbletonSansSmall-Bold.ttf
   AbletonSansSmall-Regular.ttf
   AbletonSansSmall-RegularItalic.ttf
   ```

4. 把本包 `fonts/` 里的 4 个同名文件拖进去,选「替换」(要输密码)。
5. 打开 Live。如果提示"已损坏/无法打开",终端跑这两条再开(路径按你的版本改):

   ```bash
   sudo xattr -cr "/Applications/Ableton Live 12 Suite.app"
   sudo codesign --force --deep --sign - "/Applications/Ableton Live 12 Suite.app"
   ```

   (重新签名:macOS 发现 app 被改过会拦一下,签完就放行。)

## 安装(Windows)

1. 退出 Live。
2. 打开 `C:\ProgramData\Ableton\Live 12 Suite\Resources\Fonts\`(按你的版本;老版本可能在 `C:\Program Files\Ableton\` 下)。
3. 备份同样那 4 个文件,然后用本包 `fonts/` 里的同名文件覆盖。
4. 重启 Live,完成。不需要签名。

## 还原 / 出问题

- **想换回去**:备份的 4 个文件拷回原位(macOS 再跑一遍上面两条命令)。
- **Live 更新后字体变回去了**:正常,更新覆盖了程序,重新替换一遍。
- **字体没变化**:确认替换时 Live 已完全退出;不行就重启电脑。
- **最坏情况(Live 打不开)**:重装 Live,完全恢复。设置、授权、工程都不在程序包里,不会丢。平时常备一份官方安装包最稳。

## 原理

Live 的界面字体就是那 4 个 TTF 文件,按文件名和内部名对应常规/小号/粗体/斜体(所以必须 4 个,合不成 1 个)。本包的文件内容是 Fusion Pixel,内部名已改成 Live 认的名字,覆盖即生效,不碰工程数据。换没换对一眼可辨:本包文件约 6.7 MB,原版只有约 64 KB。

## 字体来源与许可

- 字体:[Fusion Pixel Font](https://github.com/TakWolf/fusion-pixel-font),© TakWolf,[SIL OFL 1.1](./OFL.txt)。本包只改了内部字体名(OFL 要求修改版弃用保留名 "Fusion Pixel",已照办)。整包按 OFL 分发:可自由使用、修改、再分发,不得单独售卖字体文件,须保留 OFL.txt。
- 非官方修改,与 Ableton 无关;`AbletonSans` 名称仅为让 Live 识别所必需。包内不含任何 Ableton 原版字体数据。
- 字体生成过程:repo 里的 [BUILDING.md](./BUILDING.md)。同类项目:[madebycm/ableton-font-replacer](https://github.com/madebycm/ableton-font-replacer)(换无障碍字体)。

---

### English TL;DR

Swap Ableton Live's UI fonts for the open-source bitmap font [Fusion Pixel 12px](https://github.com/TakWolf/fusion-pixel-font) (OFL 1.1, CJK supported). The 4 TTFs in `fonts/` already carry Live's internal font names. Quit Live, back up the 4 same-named files, then overwrite them in `<Live .app>/Contents/App-Resources/Fonts/` (macOS; if Gatekeeper complains: `sudo xattr -cr "<app>"` then `sudo codesign --force --deep --sign - "<app>"`) or `C:\ProgramData\Ableton\<Live version>\Resources\Fonts\` (Windows). Worst case: reinstall Live; settings and projects live outside the app bundle and survive it. Lazy? Hand this repo to your AI assistant and ask it to follow this README (back up first).
