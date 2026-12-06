<#
.SYNOPSIS
    Заменяет PE-иконки Chromium напрямую через Win32 API (BeginUpdateResourceW / UpdateResourceW):
      - Для cat.exe (-TargetType ChromiumExe): именованные группы 'IDR_MAINFRAME' и др.
      - Для chrome.dll (-TargetType ChromiumDll): числовые группы 101, 102, 104, 105
        (именно ID 101 в chrome.dll отвечает за иконку окна в Windows Taskbar и Alt+Tab!).
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$BinaryPath,

    [Parameter(Mandatory = $true)]
    [string]$IcoPath,

    [ValidateSet("ChromiumExe", "ChromiumDll")]
    [string]$TargetType = "ChromiumExe"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if (-not (Test-Path $BinaryPath)) { throw "Файл не найден: $BinaryPath" }
if (-not (Test-Path $IcoPath))    { throw "Иконка не найдена: $IcoPath" }

$code = @"
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;

public static class CatIconPatcher
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr BeginUpdateResourceW(string pFileName, bool bDeleteExistingResources);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool UpdateResourceW(
        IntPtr hUpdate,
        IntPtr lpType,
        IntPtr lpName,
        ushort wLanguage,
        byte[] lpData,
        uint cbData);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool UpdateResourceW(
        IntPtr hUpdate,
        IntPtr lpType,
        string lpName,
        ushort wLanguage,
        byte[] lpData,
        uint cbData);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool EndUpdateResourceW(IntPtr hUpdate, bool fDiscard);

    [DllImport("shell32.dll")]
    private static extern void SHChangeNotify(int wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);

    public static void ReplaceIcons(string binaryPath, string icoPath, string[] namedGroups, ushort[] idGroups, ushort baseIconId)
    {
        byte[] ico = File.ReadAllBytes(icoPath);
        if (ico.Length < 22)
            throw new InvalidOperationException("Некорректный файл .ico");

        ushort reserved = BitConverter.ToUInt16(ico, 0);
        ushort type     = BitConverter.ToUInt16(ico, 2);
        ushort count    = BitConverter.ToUInt16(ico, 4);

        if (reserved != 0 || type != 1 || count == 0)
            throw new InvalidOperationException("Файл не является валидным Windows ICO");

        List<byte[]> frames = new List<byte[]>();
        using (MemoryStream grpStream = new MemoryStream())
        using (BinaryWriter bw = new BinaryWriter(grpStream))
        {
            bw.Write((ushort)0);
            bw.Write((ushort)1);
            bw.Write(count);

            for (int i = 0; i < count; i++)
            {
                int entryOff = 6 + i * 16;
                uint bytesInRes = BitConverter.ToUInt32(ico, entryOff + 8);
                uint imgOffset  = BitConverter.ToUInt32(ico, entryOff + 12);

                byte[] frame = new byte[bytesInRes];
                Buffer.BlockCopy(ico, (int)imgOffset, frame, 0, (int)bytesInRes);
                frames.Add(frame);

                bw.Write(ico, entryOff, 12);
                bw.Write((ushort)(baseIconId + i));
            }

            byte[] grpBytes = grpStream.ToArray();

            IntPtr hUpdate = BeginUpdateResourceW(binaryPath, false);
            if (hUpdate == IntPtr.Zero)
                throw new InvalidOperationException("BeginUpdateResourceW failed: " + Marshal.GetLastWin32Error());

            bool committed = false;
            try
            {
                IntPtr RT_ICON       = new IntPtr(3);
                IntPtr RT_GROUP_ICON = new IntPtr(14);
                ushort LANG_EN_US    = 1033;

                for (int i = 0; i < frames.Count; i++)
                {
                    if (!UpdateResourceW(hUpdate, RT_ICON, new IntPtr(baseIconId + i), LANG_EN_US, frames[i], (uint)frames[i].Length))
                        throw new InvalidOperationException("UpdateResourceW(RT_ICON) failed: " + Marshal.GetLastWin32Error());
                }

                if (namedGroups != null)
                {
                    foreach (string grpName in namedGroups)
                    {
                        if (!UpdateResourceW(hUpdate, RT_GROUP_ICON, grpName, LANG_EN_US, grpBytes, (uint)grpBytes.Length))
                            throw new InvalidOperationException("UpdateResourceW(" + grpName + ") failed: " + Marshal.GetLastWin32Error());
                    }
                }

                if (idGroups != null)
                {
                    foreach (ushort gid in idGroups)
                    {
                        if (!UpdateResourceW(hUpdate, RT_GROUP_ICON, new IntPtr(gid), LANG_EN_US, grpBytes, (uint)grpBytes.Length))
                            throw new InvalidOperationException("UpdateResourceW(ID " + gid + ") failed: " + Marshal.GetLastWin32Error());
                    }
                }

                if (!EndUpdateResourceW(hUpdate, false))
                    throw new InvalidOperationException("EndUpdateResourceW failed: " + Marshal.GetLastWin32Error());

                committed = true;
            }
            finally
            {
                if (!committed)
                    EndUpdateResourceW(hUpdate, true);
            }
        }
    }

    public static void NotifyShellIconChange()
    {
        SHChangeNotify(0x08000000, 0x0000, IntPtr.Zero, IntPtr.Zero);
    }
}
"@

if (-not ("CatIconPatcher" -as [type])) {
    Add-Type -TypeDefinition $code -Language CSharp
}

if ($TargetType -eq "ChromiumExe") {
    $named = @(
        "IDR_MAINFRAME",
        "IDR_X001_APP_LIST",
        "IDR_X006_HTML_DOC",
        "IDR_X007_PDF_DOC",
        "IDR_X008_ISOLATED",
        "IDR_X009_OMNIBOX_EVERYWHERE"
    )
    [CatIconPatcher]::ReplaceIcons($BinaryPath, $IcoPath, $named, $null, 9001)
    Write-Host "  -> [ICON] IDR_MAINFRAME обновлён в $(Split-Path -Leaf $BinaryPath)" -ForegroundColor Green
} else {
    # В chrome.dll ID 101 = главная иконка окна в Windows Taskbar и Alt+Tab
    $ids = [uint16[]]@(101, 102, 104, 105)
    [CatIconPatcher]::ReplaceIcons($BinaryPath, $IcoPath, $null, $ids, 9101)
    Write-Host "  -> [ICON] Taskbar-иконки (101/102/104/105) обновлены в $(Split-Path -Leaf $BinaryPath)" -ForegroundColor Green
}

[CatIconPatcher]::NotifyShellIconChange()
