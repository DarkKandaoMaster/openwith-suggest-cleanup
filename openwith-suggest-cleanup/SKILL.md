---
name: openwith-suggest-cleanup
description: 在 Windows 上把某个软件从"打开方式 / 选择一个应用以打开此文件"对话框的"建议的应用"里去掉：找出它往各扩展名的 OpenWithProgids / OpenWithList 里塞的登记，逐键导出 .reg 备份后删除（HKLM 自动弹 UAC 提权），可一键撤销。凡是用户说装了某软件（如 WorkBuddy、各种 AI 办公助手、网盘、阅读器）后很多文件的打开方式里都出现它、想把它从建议列表/右键"打开方式"里去掉、截图了"选择一个应用以打开此文件"窗口问怎么去掉，都应使用本技能。不用于修改文件的默认打开程序。
---

# 从"打开方式"建议列表里去掉某个软件

## 先说结论

"建议的应用"里的条目，主要来自注册表 `Software\Classes\.<扩展名>\OpenWithProgids` 里的值（值名是 ProgId，如 `WorkBuddy.md`）。很多软件安装时会给几十种扩展名都登记一遍，而且 HKCU、HKLM 各写一份。把这些值删掉就不会再被推荐；**不影响默认打开程序**，软件本身照常能用。

脚本还会顺带处理两个较少见的位置：`.<扩展名>\OpenWithList\<程序>.exe` 子键、`HKCU\...\Explorer\FileExts\.<扩展名>\OpenWithProgids`。

保留不动的：软件自己的 ProgId 键（`WorkBuddy.md` 等）、`Applications\<程序>.exe`、`RegisteredApplications`。所以它在"选取应用 / 更多选项"的完整列表里可能还会出现，但不会再排在"建议的应用"里。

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

## 注意

- 全盘枚举 `HKLM\Software\Classes` 比较慢，一次扫描可能要几十秒到一两分钟，命令超时设长一点或放后台跑。
- 软件**升级或重装后多半会重新登记**，到时候再跑一次 `-Apply`。
- 不删除任何文件；只删注册表里的登记值，且删之前都有备份。

## 案例（WorkBuddy，2026-12-04）

WorkBuddy 给 34 种扩展名登记了 ProgId：`WorkBuddy.md / txt / html / pdf / doc / xls / ppt / image / audio / xmind`，覆盖 md、txt、html、pdf、doc(x/m)、dot(x/m)、wps、wpt、xls(x/m)、xlt(x/m)、csv、ppt(x/m)、pot(x/m)、jpg、jpeg、png、webp、mp3、wav、m4a、aac、xmind。HKCU 和 HKLM 各 34 条，共 68 条，全部在 `OpenWithProgids`；没有改任何默认程序。删除后"打开方式"不再推荐它。
