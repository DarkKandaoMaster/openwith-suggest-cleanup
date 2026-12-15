---
name: openwith-suggest-cleanup
description: 在 Windows 上把某个软件从"打开方式 / 选择一个应用以打开此文件"对话框的"建议的应用"里去掉：找出它往各扩展名的 OpenWithProgids / OpenWithList 里塞的登记，逐键导出 .reg 备份后删除（HKLM 自动弹 UAC 提权），可一键撤销；还在"选取应用"列表里时，再删 RegisteredApplications 登记和 SupportedTypes，并用系统接口复测。凡是用户说装了某软件（如 WorkBuddy、各种 AI 办公助手、网盘、阅读器）后很多文件的打开方式里都出现它、想把它从建议列表/右键"打开方式"里去掉、截图了"选择一个应用以打开此文件"窗口问怎么去掉，都应使用本技能。不用于修改文件的默认打开程序。
---

# 从"打开方式"建议列表里去掉某个软件

## 先说结论

"建议的应用"里的条目，主要来自注册表 `Software\Classes\.<扩展名>\OpenWithProgids` 里的值（值名是 ProgId，如 `WorkBuddy.md`）。很多软件安装时会给几十种扩展名都登记一遍，而且 HKCU、HKLM 各写一份。把这些值删掉就不会再被推荐；**不影响默认打开程序**，软件本身照常能用。

脚本还会顺带处理两个较少见的位置：`.<扩展名>\OpenWithList\<程序>.exe` 子键、`HKCU\...\Explorer\FileExts\.<扩展名>\OpenWithProgids`。

脚本不动的：软件自己的 ProgId 键（`WorkBuddy.md` 等）、`Applications\<程序>.exe`、`RegisteredApplications`。所以跑完脚本后，它在"选取应用"列表里**通常还在**——要彻底去掉，接着做下面"第二步"。

## 操作步骤

脚本：`scripts/openwith-cleanup.ps1`（兼容 Windows PowerShell 5.1，带 UTF-8 BOM）。`-App` 是正则，不分大小写，匹配 ProgId 或 exe 名。

1. **预览**（只读）：
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\openwith-cleanup.ps1 -App <软件名>
   ```
   列出所有登记；同时检查有没有扩展名的**默认程序**（`FileExts\...\UserChoice`）被设成了它。有的话告诉用户去"设置 → 应用 → 默认应用"自己改，脚本不碰 UserChoice（有哈希校验，乱改会被系统重置）。
2. **用户同意后执行**：加 `-Apply`。
   - 先把每个涉及的键 `reg export` 到备份目录（默认 `%USERPROFILE%\OpenWithBackup\<软件名>打开方式注册表备份_<时间>`，可用 `-BackupRoot` 改），任何一个导出失败就停下、不删。
   - 有 HKLM 条目且当前不是管理员：脚本自己用 `Start-Process -Verb RunAs` 提权重跑，**用户在 UAC 弹窗点"是"**；输出写到 `%TEMP%\openwith-cleanup-*.log` 并读回来显示。
   - 最后会复查，打印"剩余 0 条"即成功。
3. **生效**：关掉再重新打开"打开方式"窗口即可；还看到的话重启资源管理器。
4. **撤销**：`-Undo -BackupDir <备份目录>`，把备份里的 .reg 全部导回（有 HKLM 的会弹 UAC）。

## 第二步：从"选取应用"列表里彻底去掉

第一步做完（或 OpenWithProgids 里本来就没有登记）它还在列表里，来源是下面三处，脚本不处理，手动做：

| 位置 | 权限 |
|---|---|
| `HKLM\Software\RegisteredApplications` 里的 `<软件名>` 值（指向 `<软件名>.Capabilities\FileAssociations`，主因） | 管理员 |
| `HKLM\Software\Classes\Applications\<程序>.exe\SupportedTypes` | 管理员 |
| `HKCU\Software\Classes\Applications\<程序>.exe\SupportedTypes` | 普通 |

1. **先验证确实在列表里**（只读，直接问系统，比看右键菜单可靠）：
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\openwith-verify.ps1 -App <软件名>
   ```
   末行 `hits: N`，N>0 表示还在。
2. **备份**：`reg export` 导出 `HKLM\Software\RegisteredApplications`、`HKLM\Software\Classes\<软件名>.Capabilities`、HKLM 和 HKCU 的 `Classes\Applications\<程序>.exe`，放到用户能找到的固定目录。
3. **删 HKCU 的 SupportedTypes**：`Remove-Item -LiteralPath 'HKCU:\Software\Classes\Applications\<程序>.exe\SupportedTypes' -Recurse`。只删这一处不够。
4. **删 HKLM 两处**：把下面两句写成 .ps1（结果写到日志文件），用 `Start-Process powershell -Verb RunAs -Wait -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',<脚本>` 跑，用户点 UAC，再读日志。
   ```powershell
   Remove-ItemProperty -LiteralPath 'HKLM:\Software\RegisteredApplications' -Name '<软件名>'
   Remove-Item -LiteralPath 'HKLM:\Software\Classes\Applications\<程序>.exe\SupportedTypes' -Recurse
   ```
5. **复测**：`openwith-verify.ps1 -App <软件名> -Refresh`（`-Refresh` 先通知系统关联已变），`hits: 0` 即成功。
6. **撤销**：双击备份里的 .reg 导回。

`Applications\<程序>.exe` 上已有 `NoOpenWith` 值也照样会出现在列表里，别指望加它解决。`<软件名>.Capabilities` 键和各 ProgId 键留着不用删。

## 注意

- 全盘枚举 `HKLM\Software\Classes` 比较慢，一次扫描可能要几十秒到一两分钟，命令超时设长一点或放后台跑。
- 软件**升级或重装后多半会重新登记**，到时候再跑一次 `-Apply`。
- 不删除任何文件；只删注册表里的登记值，且删之前都有备份。

## 案例（WorkBuddy，2026-12-04）

WorkBuddy 给 34 种扩展名登记了 ProgId：`WorkBuddy.md / txt / html / pdf / doc / xls / ppt / image / audio / xmind`，覆盖 md、txt、html、pdf、doc(x/m)、dot(x/m)、wps、wpt、xls(x/m)、xlt(x/m)、csv、ppt(x/m)、pot(x/m)、jpg、jpeg、png、webp、mp3、wav、m4a、aac、xmind。HKCU 和 HKLM 各 34 条，共 68 条，全部在 `OpenWithProgids`；没有改任何默认程序。删除后"打开方式"不再推荐它。

2026-12-16 用户反馈"选取应用"列表里还是到处有它：此时 OpenWithProgids 里已是 0 条，`openwith-verify.ps1` 对 .md / .png / .pdf / .mp3 都报有 WorkBuddy。按第二步删掉 `RegisteredApplications\WorkBuddy` 和两处 `SupportedTypes` 后，8 种后缀复测全为 0。备份在 `D:\Programs\DevTools\WorkBuddy注册表备份_2026-12-16\`。
