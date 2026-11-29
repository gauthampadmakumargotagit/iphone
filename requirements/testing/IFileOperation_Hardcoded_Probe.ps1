[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

function Wait-ForClose {
    try {
        while ($Host.UI.RawUI.KeyAvailable) {
            $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
        }
    } catch {
    }
    Read-Host 'Press Enter to close...' | Out-Null
}

trap {
    Write-Output ('UNHANDLED_ERROR=' + $_.Exception.Message)
    Write-Output 'EXIT_CODE=1'
    Wait-ForClose
    break
}

# Hardcoded source and destination.
$SOURCE_FOLDER = 'This PC\Apple iPhone\Internal Storage'
$RELATIVE_FILE = '202604__\IMG_0082.MOV'
$DESTINATION_FOLDER = 'D:\Padmakumar\PhotosAndVideos\202604__'

$destinationName = Split-Path -Path $RELATIVE_FILE -Leaf
$destinationFile = Join-Path -Path $DESTINATION_FOLDER -ChildPath $destinationName
New-Item -Path $DESTINATION_FOLDER -ItemType Directory -Force | Out-Null

function Find-ChildFolder {
    param($Folder, [string]$Name)
    if (-not $Folder) { return $null }
    $items = $Folder.Items()
    for ($i = 0; $i -lt $items.Count; $i++) {
        $entry = $items.Item($i)
        $entryName = [string]$entry.Name
        if ($entry.IsFolder -and $entryName -eq $Name) {
            return $entry.GetFolder
        }
    }
    return $null
}

$shell = New-Object -ComObject Shell.Application
$sourceParts = $SOURCE_FOLDER -split '\\'
$relativeParts = $RELATIVE_FILE -split '\\'
$folder = $shell.Namespace(17)

for ($i = 1; $i -lt $sourceParts.Length; $i++) {
    $folder = Find-ChildFolder -Folder $folder -Name $sourceParts[$i]
}
for ($i = 0; $i -lt ($relativeParts.Length - 1); $i++) {
    $folder = Find-ChildFolder -Folder $folder -Name $relativeParts[$i]
}

$sourceItem = if ($folder) { $folder.ParseName($destinationName) } else { $null }
if (-not $sourceItem) {
    Write-Output 'RESULT=FAILED'
    Write-Output ('ERROR=Could not resolve source file from: ' + $SOURCE_FOLDER + '\\' + $RELATIVE_FILE)
    Write-Output 'EXIT_CODE=1'
    Wait-ForClose
    return
}

$code = @'
using System;
using System.Runtime.InteropServices;

[ComImport, Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ProbeIShellItem {
    [PreserveSig] int BindToHandler(IntPtr pbc, ref Guid bhid, ref Guid riid, out IntPtr ppv);
    [PreserveSig] int GetParent(out IntPtr ppsi);
    [PreserveSig] int GetDisplayName(uint sigdnName, out IntPtr ppszName);
    [PreserveSig] int GetAttributes(uint sfgaoMask, out uint psfgaoAttribs);
    [PreserveSig] int Compare(IntPtr psi, uint hint, out int piOrder);
}

[ComImport, Guid("04b0f1a7-9490-44bc-96e1-4296a31252e2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ProbeIFileOperationProgressSink {
}

[ComImport, Guid("947AAB5F-0A5C-4C13-B4D6-4BF7836FC9F8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ProbeIFileOperation {
    [PreserveSig] int Advise(ProbeIFileOperationProgressSink sink, out uint cookie);
    [PreserveSig] int Unadvise(uint cookie);
    [PreserveSig] int SetOperationFlags(uint flags);
    [PreserveSig] int SetProgressMessage([MarshalAs(UnmanagedType.LPWStr)] string msg);
    [PreserveSig] int SetProgressDialog(IntPtr dialog);
    [PreserveSig] int SetProperties(IntPtr props);
    [PreserveSig] int SetOwnerWindow(IntPtr hwnd);
    [PreserveSig] int ApplyPropertiesToItem(ProbeIShellItem item);
    [PreserveSig] int ApplyPropertiesToItems(IntPtr items);
    [PreserveSig] int RenameItem(ProbeIShellItem item, [MarshalAs(UnmanagedType.LPWStr)] string name, ProbeIFileOperationProgressSink sink);
    [PreserveSig] int RenameItems(IntPtr items, [MarshalAs(UnmanagedType.LPWStr)] string name);
    [PreserveSig] int MoveItem(ProbeIShellItem item, ProbeIShellItem dest, [MarshalAs(UnmanagedType.LPWStr)] string name, ProbeIFileOperationProgressSink sink);
    [PreserveSig] int MoveItems(IntPtr items, ProbeIShellItem dest);
    [PreserveSig] int CopyItem(ProbeIShellItem item, ProbeIShellItem dest, [MarshalAs(UnmanagedType.LPWStr)] string name, ProbeIFileOperationProgressSink sink);
    [PreserveSig] int CopyItems(IntPtr items, ProbeIShellItem dest);
    [PreserveSig] int DeleteItem(ProbeIShellItem item, ProbeIFileOperationProgressSink sink);
    [PreserveSig] int DeleteItems(IntPtr items);
    [PreserveSig] int NewItem(ProbeIShellItem dest, uint attrs, [MarshalAs(UnmanagedType.LPWStr)] string name, [MarshalAs(UnmanagedType.LPWStr)] string template, ProbeIFileOperationProgressSink sink);
    [PreserveSig] int PerformOperations();
    [PreserveSig] int GetAnyOperationsAborted([MarshalAs(UnmanagedType.Bool)] out bool aborted);
}

static class Native {
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = true)]
    public static extern int SHCreateItemFromParsingName(string path, IntPtr bind, ref Guid iid, out ProbeIShellItem item);

    [DllImport("shell32.dll", PreserveSig = true)]
    public static extern int SHGetIDListFromObject([MarshalAs(UnmanagedType.IUnknown)] object punk, out IntPtr ppidl);

    [DllImport("shell32.dll", PreserveSig = true)]
    public static extern int SHCreateItemFromIDList(IntPtr pidl, ref Guid iid, out ProbeIShellItem item);
}

public static class IFileOpSimpleV4 {
    public static int Copy(object sourceCom, string destinationFolder, out bool aborted) {
        aborted = false;
        if (sourceCom == null) return unchecked((int)0x80070057);
        Guid iid = new Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE");
        ProbeIShellItem src = null;
        ProbeIShellItem dst = null;
        ProbeIFileOperation op = null;
        IntPtr pidl = IntPtr.Zero;
        int hr;

        try {
            hr = Native.SHGetIDListFromObject(sourceCom, out pidl);
            if (hr != 0 || pidl == IntPtr.Zero) return hr != 0 ? hr : unchecked((int)0x80004003);
            hr = Native.SHCreateItemFromIDList(pidl, ref iid, out src);
            if (hr != 0 || src == null) return hr != 0 ? hr : unchecked((int)0x80004003);
        }
        finally {
            if (pidl != IntPtr.Zero) Marshal.FreeCoTaskMem(pidl);
        }

        hr = Native.SHCreateItemFromParsingName(destinationFolder, IntPtr.Zero, ref iid, out dst);
        if (hr != 0) {
            Marshal.ReleaseComObject(src);
            return hr;
        }
        try {
            op = (ProbeIFileOperation)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("3AD05575-8857-4850-9277-11B85BDB8E09")));
            op.SetOperationFlags(0x10 | 0x4 | 0x400 | 0x200);
            hr = op.CopyItem(src, dst, null, null);
            if (hr != 0) return hr;
            hr = op.PerformOperations();
            op.GetAnyOperationsAborted(out aborted);
            if (aborted && hr == 0) return unchecked((int)0x80004004);
            return hr;
        }
        finally {
            if (op != null) Marshal.ReleaseComObject(op);
            if (src != null) Marshal.ReleaseComObject(src);
            if (dst != null) Marshal.ReleaseComObject(dst);
        }
    }
}
'@

if (-not ('IFileOpSimpleV4' -as [type])) {
    Add-Type -TypeDefinition $code -Language CSharp
}

if (Test-Path -LiteralPath $destinationFile -PathType Leaf) {
    Remove-Item -LiteralPath $destinationFile -Force
}

$aborted = $false
$hr = [IFileOpSimpleV4]::Copy($sourceItem, $DESTINATION_FOLDER, [ref]$aborted)
$hrHex = [Convert]::ToString(($hr -band 0xFFFFFFFFL), 16).PadLeft(8, '0').ToUpperInvariant()

if ($hr -eq 0 -and -not $aborted -and (Test-Path -LiteralPath $destinationFile -PathType Leaf)) {
    Write-Output 'RESULT=SUCCESS'
    Write-Output ('DESTINATION_FILE=' + $destinationFile)
    $exitCode = 0
} else {
    Write-Output 'RESULT=FAILED'
    Write-Output ('HRESULT=' + $hr + ' (0x' + $hrHex + ')')
    Write-Output ('ABORTED=' + $aborted)
    Write-Output ('DESTINATION_FOLDER=' + $DESTINATION_FOLDER)
    Write-Output ('DESTINATION_NAME=' + $destinationName)
    $exitCode = 1
}

Write-Output ('EXIT_CODE=' + $exitCode)
Wait-ForClose
