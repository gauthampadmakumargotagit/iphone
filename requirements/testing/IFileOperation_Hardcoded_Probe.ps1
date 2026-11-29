[CmdletBinding()]
param()

$SOURCE_FOLDER = 'This PC\Apple iPhone\Internal Storage'
$RELATIVE_FILE = '202604__\IMG_0082.MOV'
$DESTINATION_FOLDER = 'D:\Padmakumar\PhotosAndVideos\202604__'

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
interface ProbeIFileOperationProgressSink {}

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

public static class IFileOpSimpleV5 {
    static void ThrowIfFailed(int hr) { if (hr != 0) Marshal.ThrowExceptionForHR(hr); }

    public static void Copy(object sourceCom, string destinationFolder) {
        Guid iid = new Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE");
        IntPtr pidl = IntPtr.Zero;
        ProbeIShellItem src = null;
        ProbeIShellItem dst = null;
        ProbeIFileOperation op = null;

        try {
            ThrowIfFailed(Native.SHGetIDListFromObject(sourceCom, out pidl));
            ThrowIfFailed(Native.SHCreateItemFromIDList(pidl, ref iid, out src));
            ThrowIfFailed(Native.SHCreateItemFromParsingName(destinationFolder, IntPtr.Zero, ref iid, out dst));
            op = (ProbeIFileOperation)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("3AD05575-8857-4850-9277-11B85BDB8E09")));
            ThrowIfFailed(op.SetOperationFlags(0x10 | 0x4 | 0x400 | 0x200));
            ThrowIfFailed(op.CopyItem(src, dst, null, null));
            ThrowIfFailed(op.PerformOperations());
            bool aborted;
            ThrowIfFailed(op.GetAnyOperationsAborted(out aborted));
            if (aborted) throw new OperationCanceledException("Operation aborted.");
        }
        finally {
            if (op != null) Marshal.ReleaseComObject(op);
            if (src != null) Marshal.ReleaseComObject(src);
            if (dst != null) Marshal.ReleaseComObject(dst);
            if (pidl != IntPtr.Zero) Marshal.FreeCoTaskMem(pidl);
        }
    }
}
'@

if (-not ('IFileOpSimpleV5' -as [type])) { Add-Type -TypeDefinition $code -Language CSharp }

try {
    New-Item -Path $DESTINATION_FOLDER -ItemType Directory -Force | Out-Null
    $name = Split-Path -Path $RELATIVE_FILE -Leaf
    $destFile = Join-Path -Path $DESTINATION_FOLDER -ChildPath $name
    $shell = New-Object -ComObject Shell.Application
    $folder = $shell.Namespace(17)
    foreach ($p in (($SOURCE_FOLDER -split '\\')[1..(($SOURCE_FOLDER -split '\\').Length - 1)] + ($RELATIVE_FILE -split '\\')[0..(($RELATIVE_FILE -split '\\').Length - 2)])) {
        $folder = ($folder.Items() | Where-Object { $_.IsFolder -and $_.Name -eq $p } | Select-Object -First 1).GetFolder()
    }
    [IFileOpSimpleV5]::Copy($folder.ParseName($name), $DESTINATION_FOLDER)
    Write-Output 'RESULT=SUCCESS'
    Write-Output ('DESTINATION_FILE=' + $destFile)
    Write-Output 'EXIT_CODE=0'
}
catch {
    Write-Output 'RESULT=ERRORED'
    Write-Output ('ERROR_DETAILS=' + $_.Exception.Message)
    Write-Output 'EXIT_CODE=1'
}
finally {
    Read-Host 'Press Enter to close...' | Out-Null
}
