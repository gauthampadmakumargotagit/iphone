[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# Fixed test values requested.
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

New-Item -Path $destinationFolder -ItemType Directory -Force | Out-Null

$psScript = Join-Path $env:TEMP 'PhoneMediaTransferV3_IFileOp.ps1'
if (-not (Test-Path -LiteralPath $psScript -PathType Leaf)) {
    Write-Output "ERROR=Missing generated script: $psScript"
    Write-Output 'TIP=Run the HTA copy action once to generate the temp script.'
    exit 2
}

function Find-ChildFolder {
    param($folder, [string]$name)

    if (-not $folder) { return $null }
    $items = $folder.Items()
    for ($i = 0; $i -lt $items.Count; $i++) {
        $item = $items.Item($i)
        if ($item.IsFolder -and [string]$item.Name -eq $name) {
            return $item.GetFolder
        }
    }
    return $null
}

$sourceParts = $SOURCE_FOLDER -split '\\'
$relativeParts = $RELATIVE_PATH -split '\\'
$shell = New-Object -ComObject Shell.Application
$currentFolder = $shell.Namespace(17)

for ($i = 1; $i -lt $sourceParts.Length; $i++) {
    $currentFolder = Find-ChildFolder -folder $currentFolder -name $sourceParts[$i]
    if (-not $currentFolder) {
        Write-Output ('ERROR=Could not resolve source folder part: ' + $sourceParts[$i])
        Write-Output ('SOURCE_DISPLAY_PATH=' + $sourceDisplayPath)
        exit 3
    }
}

for ($i = 0; $i -lt ($relativeParts.Length - 1); $i++) {
    $currentFolder = Find-ChildFolder -folder $currentFolder -name $relativeParts[$i]
    if (-not $currentFolder) {
        Write-Output ('ERROR=Could not resolve relative folder part: ' + $relativeParts[$i])
        Write-Output ('SOURCE_DISPLAY_PATH=' + $sourceDisplayPath)
        exit 4
    }
}

$sourceItem = $currentFolder.ParseName($destinationName)
if (-not $sourceItem) {
    Write-Output ('ERROR=Could not resolve source file item: ' + $destinationName)
    Write-Output ('SOURCE_DISPLAY_PATH=' + $sourceDisplayPath)
    exit 5
}

$sourcePath = [string]$sourceItem.Path

$diagCode = @'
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

[ComImport, Guid("3AD05575-8857-4850-9277-11B85BDB8E09"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IFileOperation {
    [PreserveSig] int Advise(IntPtr sink, out uint cookie);
    [PreserveSig] int Unadvise(uint cookie);
    [PreserveSig] int SetOperationFlags(uint flags);
    [PreserveSig] int SetProgressMessage([MarshalAs(UnmanagedType.LPWStr)] string msg);
    [PreserveSig] int SetProgressDialog(IntPtr dialog);
    [PreserveSig] int SetProperties(IntPtr props);
    [PreserveSig] int SetOwnerWindow(IntPtr hwnd);
    [PreserveSig] int ApplyPropertiesToItem(IShellItem item);
    [PreserveSig] int ApplyPropertiesToItems(IntPtr items);
    [PreserveSig] int RenameItem(IShellItem item, [MarshalAs(UnmanagedType.LPWStr)] string name, IntPtr sink);
    [PreserveSig] int RenameItems(IntPtr items, [MarshalAs(UnmanagedType.LPWStr)] string name);
    [PreserveSig] int MoveItem(IShellItem item, IShellItem dest, [MarshalAs(UnmanagedType.LPWStr)] string name, IntPtr sink);
    [PreserveSig] int MoveItems(IntPtr items, IShellItem dest);
    [PreserveSig] int CopyItem(IShellItem item, IShellItem dest, [MarshalAs(UnmanagedType.LPWStr)] string name, IntPtr sink);
    [PreserveSig] int CopyItems(IntPtr items, IShellItem dest);
    [PreserveSig] int DeleteItem(IShellItem item, IntPtr sink);
    [PreserveSig] int DeleteItems(IntPtr items);
    [PreserveSig] int NewItem(IShellItem dest, uint attrs, [MarshalAs(UnmanagedType.LPWStr)] string name, [MarshalAs(UnmanagedType.LPWStr)] string template, IntPtr sink);
    [PreserveSig] int PerformOperations();
    [PreserveSig] int GetAnyOperationsAborted([MarshalAs(UnmanagedType.Bool)] out bool aborted);
}

static class Native {
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = true)]
    public static extern int SHCreateItemFromParsingName(string path, IntPtr bind, ref Guid iid, out IShellItem item);

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = true)]
    public static extern int SHParseDisplayName(string name, IntPtr bindCtx, out IntPtr pidl, uint sfgaoIn, out uint sfgaoOut);

    [DllImport("shell32.dll", PreserveSig = true)]
    public static extern int SHCreateItemFromIDList(IntPtr pidl, ref Guid iid, out IShellItem item);

    [DllImport("ole32.dll", PreserveSig = false)]
    public static extern void CoTaskMemFree(IntPtr pv);
}

public static class IFileOpDiag {
    public static string Run(string sourceParsingName, string destinationFolder, string destinationName) {
        Guid iid = new Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE");
        IShellItem src;
        IShellItem dst;
        int srcHr = Native.SHCreateItemFromParsingName(sourceParsingName, IntPtr.Zero, ref iid, out src);
        int dstHr = Native.SHCreateItemFromParsingName(destinationFolder, IntPtr.Zero, ref iid, out dst);
        int qHr = 0;
        int pHr = 0;
        bool aborted = false;
        int qNullHr = 0;
        int pNullHr = 0;
        bool abortedNull = false;

        if (srcHr == 0 && dstHr == 0) {
            IFileOperation op = null;
            try {
                op = (IFileOperation)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("3AD05575-8857-4850-9277-11B85BDB8E09")));
                op.SetOperationFlags(0x10 | 0x4 | 0x400 | 0x200);
                qHr = op.CopyItem(src, dst, destinationName, IntPtr.Zero);
                if (qHr == 0) {
                    pHr = op.PerformOperations();
                    op.GetAnyOperationsAborted(out aborted);
                }
            }
            finally {
                if (op != null) Marshal.ReleaseComObject(op);
            }

            IFileOperation opNull = null;
            try {
                opNull = (IFileOperation)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("3AD05575-8857-4850-9277-11B85BDB8E09")));
                opNull.SetOperationFlags(0x10 | 0x4 | 0x400 | 0x200);
                qNullHr = opNull.CopyItem(src, dst, null, IntPtr.Zero);
                if (qNullHr == 0) {
                    pNullHr = opNull.PerformOperations();
                    opNull.GetAnyOperationsAborted(out abortedNull);
                }
            }
            finally {
                if (opNull != null) Marshal.ReleaseComObject(opNull);
            }

            Marshal.ReleaseComObject(src);
            Marshal.ReleaseComObject(dst);
        }

        return "SRC_HR=" + srcHr + ";DST_HR=" + dstHr + ";COPY_Q_HR=" + qHr + ";PERFORM_HR=" + pHr + ";ABORTED=" + aborted + ";COPY_NULL_Q_HR=" + qNullHr + ";PERFORM_NULL_HR=" + pNullHr + ";ABORTED_NULL=" + abortedNull;
    }

    public static string RunWithDisplay(string sourceDisplayPath, string destinationFolder, string destinationName) {
        Guid iid = new Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE");
        IntPtr pidl;
        uint attrs;
        int parseHr = Native.SHParseDisplayName(sourceDisplayPath, IntPtr.Zero, out pidl, 0, out attrs);
        int srcHr = 0;
        int dstHr = 0;
        int qHr = 0;
        int pHr = 0;
        bool aborted = false;
        IShellItem src;
        IShellItem dst;

        if (parseHr != 0) {
            return "PARSE_HR=" + parseHr + ";SRC_HR=0;DST_HR=0;COPY_Q_HR=0;PERFORM_HR=0;ABORTED=False";
        }

        try {
            srcHr = Native.SHCreateItemFromIDList(pidl, ref iid, out src);
        }
        finally {
            Native.CoTaskMemFree(pidl);
        }

        dstHr = Native.SHCreateItemFromParsingName(destinationFolder, IntPtr.Zero, ref iid, out dst);

        if (srcHr == 0 && dstHr == 0) {
            IFileOperation op = null;
            try {
                op = (IFileOperation)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("3AD05575-8857-4850-9277-11B85BDB8E09")));
                op.SetOperationFlags(0x10 | 0x4 | 0x400 | 0x200);
                qHr = op.CopyItem(src, dst, destinationName, IntPtr.Zero);
                if (qHr == 0) {
                    pHr = op.PerformOperations();
                    op.GetAnyOperationsAborted(out aborted);
                }
            }
            finally {
                if (op != null) Marshal.ReleaseComObject(op);
                Marshal.ReleaseComObject(src);
                Marshal.ReleaseComObject(dst);
            }
        }

        return "PARSE_HR=" + parseHr + ";SRC_HR=" + srcHr + ";DST_HR=" + dstHr + ";COPY_Q_HR=" + qHr + ";PERFORM_HR=" + pHr + ";ABORTED=" + aborted;
    }
}
'@

if (-not ('IFileOpDiag' -as [type])) {
    Add-Type -TypeDefinition $diagCode -Language CSharp
}

$diag = [IFileOpDiag]::Run($sourcePath, $destinationFolder, $destinationName)
$diagDisplay = [IFileOpDiag]::RunWithDisplay($sourceDisplayPath, $destinationFolder, $destinationName)

Write-Output ('SOURCE_DISPLAY_PATH=' + $sourceDisplayPath)
Write-Output ('SOURCE_PATH=' + $sourcePath)
Write-Output ('DESTINATION_FOLDER=' + $destinationFolder)
Write-Output ('DESTINATION_NAME=' + $destinationName)
Write-Output ('DIAG=' + $diag)
Write-Output ('DIAG_DISPLAY=' + $diagDisplay)
Write-Output ('SCRIPT=' + $psScript)
Write-Output ('COMMAND=powershell -NoProfile -ExecutionPolicy Bypass -STA -File "' + $psScript + '" -SourcePath "' + $sourcePath + '" -SourceDisplayPath "' + $sourceDisplayPath + '" -DestinationFolder "' + $destinationFolder + '" -DestinationName "' + $destinationName + '"')

& powershell -NoProfile -ExecutionPolicy Bypass -STA -File $psScript -SourcePath $sourcePath -SourceDisplayPath $sourceDisplayPath -DestinationFolder $destinationFolder -DestinationName $destinationName
$exitCode = $LASTEXITCODE

Write-Output ('EXIT_CODE=' + $exitCode)
if ((Get-Process -Id (Get-CimInstance Win32_Process -Filter "ProcessId=$PID").ParentProcessId -ErrorAction SilentlyContinue).ProcessName -eq 'explorer') { Read-Host 'Press Enter to close' | Out-Null }
exit $exitCode
