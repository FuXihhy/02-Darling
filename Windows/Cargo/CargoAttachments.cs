using System.Runtime.InteropServices;
using System.Text;
using OleTypes = System.Runtime.InteropServices.ComTypes;

namespace Darling;

internal static partial class Cargo
{
    [DllImport("ole32.dll")] private static extern void ReleaseStgMedium(ref OleTypes.STGMEDIUM medium);

    // Explorer and mail clients can provide virtual files instead of CF_HDROP paths.
    // FILEGROUPDESCRIPTORW has a 4-byte count followed by ordered FILEDESCRIPTORW records.
    private static List<Input> ReadAttachments(IDataObject data)
    {
        const int record = 592, offset = 72;
        const string failure = "来源应用没有提供完整的附件，可先保存到本机再拖入。";
        var names = Bytes(data.GetData("FileGroupDescriptorW", false));
        if (names == null || names.Length < 4) throw new IOException(failure);
        int count = BitConverter.ToInt32(names);
        if (count is < 1 or > 1024 || names.Length < 4 + count * record) throw new IOException(failure);
        List<Input> files = [];
        int remaining = 128 * 1024 * 1024;
        for (int index = 0; index < count; index++)
        {
            var name = Encoding.Unicode.GetString(names, 4 + record * index + offset, 520).Split('\0')[0];
            if (!ValidName(name)) throw new IOException("虚拟附件文件名无效，请先保存后拖入。");
            byte[]? bytes = null;
            if (count == 1)
            {
                try { bytes = Bytes(data.GetData("FileContents", false)); }
                catch (COMException) { /* Use the indexed IStream if available. */ }
            }
            if (bytes == null && data is OleTypes.IDataObject source)
            {
                var format = new OleTypes.FORMATETC
                {
                    cfFormat = unchecked((short)DataFormats.GetDataFormat("FileContents").Id),
                    dwAspect = OleTypes.DVASPECT.DVASPECT_CONTENT,
                    lindex = index,
                    tymed = OleTypes.TYMED.TYMED_ISTREAM
                };
                source.GetData(ref format, out var medium);
                try
                {
                    if (medium.tymed != OleTypes.TYMED.TYMED_ISTREAM || medium.unionmember == IntPtr.Zero)
                        throw new IOException(failure);
                    var stream = (OleTypes.IStream)Marshal.GetObjectForIUnknown(medium.unionmember);
                    var size = Marshal.AllocCoTaskMem(sizeof(int));
                    try
                    {
                        using var output = new MemoryStream();
                        var chunk = new byte[65536];
                        while (true)
                        {
                            stream.Read(chunk, chunk.Length, size);
                            int read = Marshal.ReadInt32(size);
                            if (read == 0) break;
                            if (read < 0 || read > chunk.Length || output.Length + read > remaining)
                                throw new IOException("虚拟附件超过 128 MB，请先保存到本机再拖入。");
                            output.Write(chunk, 0, read);
                        }
                        bytes = output.ToArray();
                    }
                    finally
                    {
                        Marshal.FreeCoTaskMem(size);
                        if (Marshal.IsComObject(stream)) Marshal.ReleaseComObject(stream);
                    }
                }
                finally { ReleaseStgMedium(ref medium); }
            }
            if (bytes == null || bytes.Length > remaining) throw new IOException(failure);
            remaining -= bytes.Length;
            files.Add(new Input(Bytes: bytes, Name: name, Attachment: true));
        }
        return files;
    }
}
