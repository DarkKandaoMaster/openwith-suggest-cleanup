# Lists the "Open with" handlers Windows itself reports for given extensions (SHAssocEnumHandlers),
# filtered by -App (regex). Read-only. Empty output under an extension = the app is gone from that list.
# Usage: powershell -ExecutionPolicy Bypass -File openwith-verify.ps1 -App WorkBuddy -Ext .md,.png,.pdf
param(
    [Parameter(Mandatory = $true)][string]$App,
    [string[]]$Ext = @('.md', '.txt', '.html', '.pdf', '.docx', '.xlsx', '.pptx', '.png', '.jpg', '.mp3'),
    [switch]$Refresh
)

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class AssocEnum {
    [ComImport, Guid("F04061AC-1659-4a3f-A954-775AA57FC083"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAssocHandler {
        [PreserveSig] int GetName([MarshalAs(UnmanagedType.LPWStr)] out string ppsz);
        [PreserveSig] int GetUIName([MarshalAs(UnmanagedType.LPWStr)] out string ppsz);
    }
    [ComImport, Guid("973810ae-9599-4b88-9e4d-6ee98c9552da"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IEnumAssocHandlers {
        [PreserveSig] int Next(uint celt, [MarshalAs(UnmanagedType.Interface)] out IAssocHandler rgelt, out uint pceltFetched);
    }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    static extern int SHAssocEnumHandlers(string pszExtra, int afFilter, out IEnumAssocHandlers ppEnumHandler);
    [DllImport("shell32.dll")]
    public static extern void SHChangeNotify(int wEventId, int uFlags, IntPtr a, IntPtr b);
    public static string[] List(string ext) {
        var r = new List<string>(); IEnumAssocHandlers e;
        if (SHAssocEnumHandlers(ext, 0, out e) != 0) return r.ToArray();
        IAssocHandler h; uint n;
        while (e.Next(1, out h, out n) == 0 && n == 1) { string ui, nm; h.GetUIName(out ui); h.GetName(out nm); r.Add(ui + "  [" + nm + "]"); }
        return r.ToArray();
    }
}
'@

# SHCNE_ASSOCCHANGED: tell the shell that associations changed
if ($Refresh) { [AssocEnum]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero) }

# "powershell -File ... -Ext .md,.png" arrives as one string, so split it here
$Ext = $Ext | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ }

$hits = 0
foreach ($e in $Ext) {
    "== $e"
    [AssocEnum]::List($e) | Where-Object { $_ -match $App } | ForEach-Object { $hits++; "   $_" }
}
"hits: $hits"
