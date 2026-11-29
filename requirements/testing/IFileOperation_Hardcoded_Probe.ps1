[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# Hardcoded test values.
$SOURCE_FOLDER = 'This PC\Apple iPhone\Internal Storage'
$DESTINATION_FOLDER = 'D:\Padmakumar\PhotosAndVideos'
$RELATIVE_PATH = '202604__\IMG_0082.MOV'

$sourceDisplayPath = $SOURCE_FOLDER.TrimEnd('\') + '\' + $RELATIVE_PATH
$destinationSubFolder = Split-Path -Path $RELATIVE_PATH -Parent
$destinationFolder = if ([string]::IsNullOrWhiteSpace($destinationSubFolder)) {
    $DESTINATION_FOLDER
} else {
    Join-Path -Path $DESTINATION_FOLDER -ChildPath $destinationSubFolder
}
$destinationName = Split-Path -Path $RELATIVE_PATH -Leaf
$destinationFile = Join-Path -Path $destinationFolder -ChildPath $destinationName

New-Item -Path $destinationFolder -ItemType Directory -Force | Out-Null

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
$relativeParts = $RELATIVE_PATH -split '\\'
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
    Write-Output ('ERROR=Could not resolve source file from: ' + $sourceDisplayPath)
    Write-Output 'EXIT_CODE=1'
    exit 1
}

$sourcePath = [string]$sourceItem.Path

$code = @'
using System;
using System.Runtime.InteropServices;

[ComImport, Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IShellItem {
    [PreserveSig] int BindToHandler(IntPtr pbc, ref Guid bhid, ref Guid riid, out IntPtr ppv);
    [PreserveSig] int GetParent(out IntPtr ppsi);
    [PreserveSig] int GetDisplayName(uint sigdnName, out IntPtr ppszName);
    [PreserveSig] int GetAttributes(uint sfgaoMask, out uint psfgaoAttribs);
    [PreserveSig] int Compare(IntPtr psi, uint hint, out int piOrder);
}

[ComImport, Guid("04b0f1a7-9490-44bc-96e1-4296a31252e2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IFileOperationProgressSink {
}

[ComImport, Guid("3AD05575-8857-4850-9277-11B85BDB8E09"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IFileOperation {
    [PreserveSig] int Advise(IFileOperationProgressSink sink, out uint cookie);
    [PreserveSig] int Unadvise(uint cookie);
    [PreserveSig] int SetOperationFlags(uint flags);
    [PreserveSig] int SetProgressMessage([MarshalAs(UnmanagedType.LPWStr)] string msg);
    [PreserveSig] int SetProgressDialog(IntPtr dialog);
    [PreserveSig] int SetProperties(IntPtr props);
    [PreserveSig] int SetOwnerWindow(IntPtr hwnd);
    [PreserveSig] int ApplyPropertiesToItem(IShellItem item);
    [PreserveSig] int ApplyPropertiesToItems(IntPtr items);
    [PreserveSig] int RenameItem(IShellItem item, [MarshalAs(UnmanagedType.LPWStr)] string name, IFileOperationProgressSink sink);
    [PreserveSig] int RenameItems(IntPtr items, [MarshalAs(UnmanagedType.LPWStr)] string name);
    [PreserveSig] int MoveItem(IShellItem item, IShellItem dest, [MarshalAs(UnmanagedType.LPWStr)] string name, IFileOperationProgressSink sink);
    [PreserveSig] int MoveItems(IntPtr items, IShellItem dest);
    [PreserveSig] int CopyItem(IShellItem item, IShellItem dest, [MarshalAs(UnmanagedType.LPWStr)] string name, IFileOperationProgressSink sink);
    [PreserveSig] int CopyItems(IntPtr items, IShellItem dest);
    [PreserveSig] int DeleteItem(IShellItem item, IFileOperationProgressSink sink);
    [PreserveSig] int DeleteItems(IntPtr items);
    [PreserveSig] int NewItem(IShellItem dest, uint attrs, [MarshalAs(UnmanagedType.LPWStr)] string name, [MarshalAs(UnmanagedType.LPWStr)] string template, IFileOperationProgressSink sink);
    [PreserveSig] int PerformOperations();
    [PreserveSig] int GetAnyOperationsAborted([MarshalAs(UnmanagedType.Bool)] out bool aborted);
}

static class Native {
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = true)]
    public static extern int SHCreateItemFromParsingName(string path, IntPtr bind, ref Guid iid, out IShellItem item);
}

public static class IFileOpCopy {
    public static int Copy(string sourcePath, string destinationFolder, string destinationName) {
        Guid iid = new Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE");
        IShellItem src = null;
        IShellItem dst = null;
        IFileOperation op = null;
        int hr = Native.SHCreateItemFromParsingName(sourcePath, IntPtr.Zero, ref iid, out src);
        if (hr != 0) return hr;
        hr = Native.SHCreateItemFromParsingName(destinationFolder, IntPtr.Zero, ref iid, out dst);
        if (hr != 0) {
            Marshal.ReleaseComObject(src);
            return hr;
        }
        try {
            op = (IFileOperation)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("3AD05575-8857-4850-9277-11B85BDB8E09")));
            op.SetOperationFlags(0x10 | 0x4 | 0x400 | 0x200);
            hr = op.CopyItem(src, dst, destinationName, null);
            if (hr != 0) return hr;
            hr = op.PerformOperations();
            bool aborted;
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

if (-not ('IFileOpCopy' -as [type])) {
    Add-Type -TypeDefinition $code -Language CSharp
}

if (Test-Path -LiteralPath $destinationFile -PathType Leaf) {
    Remove-Item -LiteralPath $destinationFile -Force
}

$hr = [IFileOpCopy]::Copy($sourcePath, $destinationFolder, $destinationName)
$hrHex = [Convert]::ToString(($hr -band 0xFFFFFFFFL), 16).PadLeft(8, '0').ToUpperInvariant()

if ($hr -eq 0 -and (Test-Path -LiteralPath $destinationFile -PathType Leaf)) {
    Write-Output 'RESULT=SUCCESS'
    Write-Output ('DESTINATION_FILE=' + $destinationFile)
    $exitCode = 0
} else {
    Write-Output 'RESULT=FAILED'
    Write-Output ('HRESULT=' + $hr + ' (0x' + $hrHex + ')')
    Write-Output ('SOURCE_PATH=' + $sourcePath)
    Write-Output ('DESTINATION_FOLDER=' + $destinationFolder)
    Write-Output ('DESTINATION_NAME=' + $destinationName)
    $exitCode = 1
}

Write-Output ('EXIT_CODE=' + $exitCode)
if ((Get-Process -Id (Get-CimInstance Win32_Process -Filter "ProcessId=$PID").ParentProcessId -ErrorAction SilentlyContinue).ProcessName -eq 'explorer') { Read-Host 'Press Enter to close' | Out-Null }
exit $exitCode
