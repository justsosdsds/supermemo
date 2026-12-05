using System.Reflection.Metadata;
using System.Reflection.Metadata.Ecma335;
using System.Reflection.PortableExecutable;

// 用法: ilpatch <Assembly-CSharp.dll> [--apply]
// 把 ClientSettings.get_CheatsEnabled 的 IL 改成 ldc.i4.1; ret
// 原 IL 是: 7E <字段token> 2A   (ldsfld <CheatsEnabled>k__BackingField; ret) = 6 字节
// 补丁后:   17 2A 00 00 00 00   (ldc.i4.1; ret; nop x4)

if (args.Length < 1)
{
    Console.WriteLine("usage: ilpatch <dll> [--apply]");
    return 2;
}

string path = args[0];
bool apply = args.Contains("--apply");
byte[] bytes = File.ReadAllBytes(path);

using var peRdr = new PEReader(new MemoryStream(bytes));
var mr = peRdr.GetMetadataReader();

MethodDefinitionHandle? mdh = null;
foreach (var h in mr.MethodDefinitions)
{
    var md = mr.GetMethodDefinition(h);
    if (mr.GetString(md.Name) != "get_CheatsEnabled") continue;
    var td = mr.GetTypeDefinition(md.GetDeclaringType());
    if (mr.GetString(td.Name) == "ClientSettings") { mdh = h; break; }
}
if (mdh is null)
{
    Console.WriteLine("找不到 ClientSettings.get_CheatsEnabled");
    return 3;
}

var mdef = mr.GetMethodDefinition(mdh.Value);
int rva = mdef.RelativeVirtualAddress;
var tdDef = mr.GetTypeDefinition(mdef.GetDeclaringType());

int fieldToken = 0;
foreach (var fh in tdDef.GetFields())
{
    var fd = mr.GetFieldDefinition(fh);
    if (mr.GetString(fd.Name) == "<CheatsEnabled>k__BackingField")
        fieldToken = MetadataTokens.GetToken(fh);
}
if (fieldToken == 0)
{
    Console.WriteLine("找不到 <CheatsEnabled>k__BackingField");
    return 3;
}

Console.WriteLine($"get_CheatsEnabled RVA=0x{rva:X}  字段token=0x{fieldToken:X8}");

int fileOff = -1;
foreach (var s in peRdr.PEHeaders.SectionHeaders)
{
    long rvaL = rva;
    long va = s.VirtualAddress;
    long vs = Math.Max(s.VirtualSize, s.SizeOfRawData);
    if (rvaL >= va && rvaL < va + vs)
    {
        fileOff = s.PointerToRawData + (int)(rvaL - va);
        break;
    }
}
if (fileOff < 0)
{
    Console.WriteLine("RVA 映射到文件偏移失败");
    return 4;
}

// 方法体紧跟 tiny(1B)/fat(12B) 头，前 24 字节内找 ldsfld+ret
int matchAt = -1;
int patchedAt = -1;
for (int i = 0; i <= 24; i++)
{
    int o = fileOff + i;
    if (o + 6 > bytes.Length) break;
    if (bytes[o] == 0x7E && BitConverter.ToInt32(bytes, o + 1) == fieldToken && bytes[o + 5] == 0x2A)
    {
        matchAt = o;
        break;
    }
    if (bytes[o] == 0x17 && bytes[o + 1] == 0x2A && patchedAt < 0)
        patchedAt = o;
}

if (matchAt < 0)
{
    if (patchedAt >= 0)
    {
        Console.WriteLine($"已经是补丁后的字节（偏移 0x{patchedAt:X}），跳过");
        return 0;
    }
    Console.WriteLine("没找到 ldsfld(field)+ret 序列，放弃");
    return 5;
}

Console.WriteLine($"IL 起始文件偏移=0x{matchAt:X}  原始字节={BitConverter.ToString(bytes, matchAt, 6)}");
if (!apply)
{
    Console.WriteLine("dry-run：未写入");
    return 0;
}
if (bytes[matchAt] == 0x17 && bytes[matchAt + 1] == 0x2A)
{
    Console.WriteLine("已经是补丁后的字节，跳过");
    return 0;
}

bytes[matchAt] = 0x17;      // ldc.i4.1
bytes[matchAt + 1] = 0x2A;  // ret
for (int i = 2; i < 6; i++) bytes[matchAt + i] = 0x00; // nop 填充

// 就地写，避免 FileMode.Create 需要的 DELETE 权限（dll 被游戏映射时会被拒）
try
{
    using (var fs = new FileStream(path, FileMode.Open, FileAccess.Write, FileShare.ReadWrite))
    {
        fs.Seek(matchAt, SeekOrigin.Begin);
        fs.Write(bytes, matchAt, 6);
        fs.Flush(true);
    }
}
catch (UnauthorizedAccessException ex)
{
    Console.WriteLine("RETRY_LOCKED: dll 被游戏占用/映射，暂时不能写: " + ex.Message);
    return 7;
}
Console.WriteLine($"已就地写入: {BitConverter.ToString(bytes, matchAt, 6)}");
return 0;
