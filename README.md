# Ableton 点阵字体包 · Pixel Font for Ableton Live

把 Ableton Live 的界面字体换成开源像素字体 [Fusion Pixel 12px](https://github.com/TakWolf/fusion-pixel-font),中文完整支持。适用 Live 11 / 12,macOS / Windows。

![上:原版字体;下:换成点阵之后](screenshots/before-after.png)

*上:原版。下:换好之后。*

## 下载

从 GitHub Releases 或分享链接下载 zip 并完整解压。不要直接在 zip 预览窗口里运行安装器。

懒得动手?把 repo 链接丢给你的 AI agent 就行。

## 一键安装

先完全退出所有 Live 版本。

- **macOS**:双击 `install-macos.command`。若系统阻止首次打开,右键该文件→「打开」。
- **Windows**:双击 `install-windows.cmd`,在弹出的 UAC 窗口允许管理员权限。

不做一个“万能脚本”:macOS 用系统自带的 Bash (`.command`),Windows 用系统自带的 PowerShell (`.ps1`),`.cmd` 只负责提供可双击入口。因为两边的 App 结构、管理员提权、文件权限和 macOS 签名处理都不同,分开后更容易看懂和验证,也不需要额外安装 Python/Node。

安装器会:

- 校验包内四个字体是否完整;
- 查找 Live 11 / 12 的 Suite、Standard、Intro、Lite、Trial;
- 多个正式版并存时让你选择,默认不碰 Beta;
- 在 Live 程序目录外备份安装前的四个字体;
- 安装后重新核对四个文件,失败自动回滚。

再次运行同一个安装器并选择 `Restore` 可还原安装前的字体。

命令行用法:

```bash
# macOS:指定一个被改名或装在别处的 Live
./install-macos.command --app "/path/to/Ableton Live 12 Suite.app"

# macOS:所有检测到的正式版
./install-macos.command --all
```

```powershell
# Windows:指定自定义安装目录
.\install-windows.ps1 -Path "D:\Apps\Ableton\Live 12 Suite"

# Windows:所有检测到的正式版
.\install-windows.ps1 -All
```

要明确包含 Beta,macOS 加 `--include-beta`,Windows 加 `-IncludeBeta`。

## 实际安装目录

- macOS 默认把 Live 放在 `/Applications`;字体位于 `<Live.app>/Contents/App-Resources/Fonts/`。
- Windows 上,Live 的官方默认安装根目录是 `C:\ProgramData\Ableton\`;字体位于 `<Live 安装目录>\Resources\Fonts\`。例如 `C:\ProgramData\Ableton\Live 12 Suite\Resources\Fonts\`。
- `Program Files` 不是官方默认目录;只有用户安装时手动改路径才可能在那里。安装器支持用 `-Path` 指定。

Ableton 官方资料证明默认安装根目录和多版本可改名/改路径:[安装说明](https://help.ableton.com/hc/en-us/articles/209773565-Installing-Ableton-Live)、[Windows 程序目录说明](https://help.ableton.com/hc/en-us/articles/4405013414674-Live-does-not-appear-under-installed-programs-Windows)、[多版本安装说明](https://help.ableton.com/hc/en-us/articles/209775945-Installing-Multiple-Versions-of-Live)、[Beta FAQ](https://help.ableton.com/hc/en-us/articles/115001663870-Live-Beta-FAQ)。内部字体子目录不是 Ableton 的公开接口;这里的路径由实际 Live 11/12 安装结构交叉核对,也可见第三方工具的 [macOS 路径](https://github.com/madebycm/ableton-font-replacer/blob/main/ableton-font-replace.sh#L44-L52) 和 [Windows 路径](https://github.com/shibco/ableton-linux/blob/64d0a1e05f2b94de2af3c6e438dd694520672a1b/scripts/ableton-live#L824-L827)。安装器最终会检查真实程序、字体目录和四个文件,不会只猜文件夹名。

## 手动安装

如果不想运行脚本:

1. 完全退出 Live。
2. 进入上面的字体目录。
3. 把下面四个原文件备份到 Live App / 安装目录之外,再用本包 `fonts/` 中的同名文件覆盖:

   ```text
   AbletonSans-Light.ttf
   AbletonSansSmall-Bold.ttf
   AbletonSansSmall-Regular.ttf
   AbletonSansSmall-RegularItalic.ttf
   ```

4. Windows 直接重新打开 Live。macOS 修改 App 后会破坏 Ableton 原有签名,推荐使用本包安装器完成本机临时签名。若坚持手动操作,覆盖后运行下面两行(路径按版本改),不要使用旧式的 `xattr -cr` 或 `codesign --deep`:前者会递归删除所有扩展属性,后者会扩大重签范围。

   ```bash
   sudo codesign --force --sign - --preserve-metadata=identifier,entitlements,flags,runtime "/Applications/Ableton Live 12 Suite.app"
   codesign --verify --deep --strict --verbose=2 "/Applications/Ableton Live 12 Suite.app"
   ```

## 还原 / 出问题

- **想换回去**:再次运行安装器并选择 `Restore`,或手动把备份的四个字体拷回原位。
- **Live 更新后字体变回去了**:正常,更新覆盖了程序,重新替换一遍。
- **字体没变化**:确认替换时 Live 已完全退出;不行就重启电脑。
- **最坏情况(Live 打不开)**:重装 Live,完全恢复。设置、授权、工程都不在程序包里,不会丢。平时常备一份官方安装包最稳。
- **macOS 签名说明**:换字体必然使 Ableton 的 Developer ID 签名失效。安装器只给 App 做最小范围的 ad-hoc(本机临时)签名,不会深度重签内部组件。`Restore` 能还原字体,但不能恢复 Ableton 官方签名;要完全恢复官方签名,请通过官方更新或重装 Live。

## 原理

Live 的界面字体就是那 4 个 TTF 文件,按文件名和内部名对应常规/小号/粗体/斜体(所以必须 4 个,合不成 1 个)。本包的文件内容是 Fusion Pixel,内部名已改成 Live 认的名字,覆盖即生效,不碰工程数据。换没换对一眼可辨:本包文件约 6.7 MB,原版只有约 64 KB。

## 字体来源与许可

- 字体:[Fusion Pixel Font](https://github.com/TakWolf/fusion-pixel-font),© TakWolf,[SIL OFL 1.1](./OFL.txt)。本包只改了内部字体名(OFL 要求修改版弃用保留名 "Fusion Pixel",已照办)。整包按 OFL 分发:可自由使用、修改、再分发,不得单独售卖字体文件,须保留 OFL.txt。
- 非官方修改,与 Ableton 无关;`AbletonSans` 名称仅为让 Live 识别所必需。包内不含任何 Ableton 原版字体数据。
- 字体生成过程:repo 里的 [BUILDING.md](./BUILDING.md)。同类项目:[madebycm/ableton-font-replacer](https://github.com/madebycm/ableton-font-replacer)(换无障碍字体)。

---

### English TL;DR

Swap Ableton Live's UI fonts for the open-source bitmap font [Fusion Pixel 12px](https://github.com/TakWolf/fusion-pixel-font) (OFL 1.1, CJK supported). Quit Live, fully extract the release, then double-click `install-macos.command` or `install-windows.cmd`. The installers validate the four fonts, let you choose among detected stable Live versions, skip Beta by default, keep an external pre-install backup, verify the result, and support restore. Manual font locations are `<Live.app>/Contents/App-Resources/Fonts/` on macOS and `<Live install>\Resources\Fonts\` on Windows; Windows defaults to `C:\ProgramData\Ableton\`. Modifying a macOS app invalidates Ableton's Developer ID signature; restoring fonts does not restore that official signature, so use an official update/reinstall for a complete signature reset.
