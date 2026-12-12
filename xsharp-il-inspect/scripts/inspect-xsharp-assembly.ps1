[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Path,

    [string]$TypeFilter = '',

    [ValidateRange(5, 500)]
    [int]$MaxItems = 25,

    [switch]$Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
    throw "Assembly file not found: $Path"
}
$resolvedPath = (Resolve-Path -LiteralPath $Path).ProviderPath

if (-not ('XSharpSkill.EcmaMetadataInspector' -as [type])) {
    $csharp = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace XSharpSkill
{
    public sealed class XSharpVoStructInfo
    {
        public string TypeName { get; set; }
        public int Size32 { get; set; }
        public int LargestMemberSize { get; set; }
    }

    public sealed class XSharpPublicTypeInfo
    {
        public string FullName { get; set; }
        public string Kind { get; set; }
        public bool IsSealed { get; set; }
        public bool IsAbstract { get; set; }
        public int MethodCount { get; set; }
        public int VirtualInstanceMethods { get; set; }
        public int ClipperMethods { get; set; }
    }

    public sealed class XSharpAssemblyReport
    {
        public string FilePath { get; set; }
        public long FileSize { get; set; }
        public string AssemblyName { get; set; }
        public string AssemblyVersion { get; set; }
        public string Architecture { get; set; }
        public bool StrongNameSigned { get; set; }
        public string MetadataRuntimeVersion { get; set; }
        public string TargetFramework { get; set; }
        public string CompilerVersion { get; set; }
        public string ClassLibraryGlobalClass { get; set; }
        public string ClassLibraryDefaultNamespace { get; set; }
        public List<string> ImplicitNamespaces { get; set; }
        public List<string> AssemblyRefs { get; set; }
        public List<string> XSharpAssemblyRefs { get; set; }
        public List<string> SynthesizedSymbols { get; set; }
        public List<string> StartupHooks { get; set; }
        public bool ReferencesUsual { get; set; }
        public int TotalTypes { get; set; }
        public int TotalMethods { get; set; }
        public int VirtualInstanceMethodCount { get; set; }
        public int InstanceFieldAttributeCount { get; set; }
        public List<string> ClipperMethods { get; set; }
        public List<string> AllowLateBindingTypes { get; set; }
        public List<string> NeedsAccessToLocalsMembers { get; set; }
        public List<XSharpVoStructInfo> VoStructs { get; set; }
        public List<string> DynamicHotspotMemberRefs { get; set; }
        public List<string> CasingWarnings { get; set; }
        public List<XSharpPublicTypeInfo> PublicTypes { get; set; }
    }

    public static class EcmaMetadataInspector
    {
        private sealed class SectionInfo
        {
            public uint VirtualAddress;
            public uint VirtualSize;
            public uint RawSize;
            public uint RawOffset;
        }

        private sealed class TableLayout
        {
            public int RowCount;
            public int RowSize;
            public int Offset;
        }

        private sealed class ReaderContext
        {
            public byte[] Data;
            public int StringsOff;
            public int StringsSize;
            public int BlobOff;
            public int BlobSize;
            public int StringIdxSize;
            public int GuidIdxSize;
            public int BlobIdxSize;
            public TableLayout[] Tables = new TableLayout[64];

            public ushort ReadU16(int off) { return BitConverter.ToUInt16(Data, off); }
            public uint ReadU32(int off) { return BitConverter.ToUInt32(Data, off); }
            public int ReadI32(int off) { return BitConverter.ToInt32(Data, off); }

            public uint ReadIndex(ref int pos, int size)
            {
                if (size == 2) { uint v = ReadU16(pos); pos += 2; return v; }
                else { uint v = ReadU32(pos); pos += 4; return v; }
            }

            public int TableIdxSize(int tableId)
            {
                return (Tables[tableId].RowCount < 65536) ? 2 : 4;
            }

            public int CodedIdxSize(int tagBits, params int[] tableIds)
            {
                int maxRows = 0;
                for (int i = 0; i < tableIds.Length; i++)
                {
                    int tid = tableIds[i];
                    if (tid >= 0 && tid < 64 && Tables[tid].RowCount > maxRows)
                        maxRows = Tables[tid].RowCount;
                }
                int limit = 1 << (16 - tagBits);
                return (maxRows < limit) ? 2 : 4;
            }

            public string GetString(uint idx)
            {
                if (idx == 0 || StringsOff <= 0) return string.Empty;
                int start = StringsOff + (int)idx;
                if (start < StringsOff || start >= StringsOff + StringsSize || start >= Data.Length) return string.Empty;
                int end = start;
                int max = Math.Min(Data.Length, StringsOff + StringsSize);
                while (end < max && Data[end] != 0) end++;
                return Encoding.UTF8.GetString(Data, start, end - start);
            }

            public byte[] GetBlob(uint idx)
            {
                if (idx == 0 || BlobOff <= 0) return new byte[0];
                int pos = BlobOff + (int)idx;
                if (pos < BlobOff || pos >= BlobOff + BlobSize || pos >= Data.Length) return new byte[0];
                int len = ReadCompressedUInt(Data, ref pos);
                if (len <= 0 || pos + len > Data.Length) return new byte[0];
                byte[] res = new byte[len];
                Buffer.BlockCopy(Data, pos, res, 0, len);
                return res;
            }
        }

        private static int ReadCompressedUInt(byte[] buf, ref int pos)
        {
            if (pos >= buf.Length) return 0;
            byte b0 = buf[pos++];
            if ((b0 & 0x80) == 0) return b0;
            if ((b0 & 0xC0) == 0x80 && pos < buf.Length)
            {
                byte b1 = buf[pos++];
                return ((b0 & 0x3F) << 8) | b1;
            }
            if ((b0 & 0xE0) == 0xC0 && pos + 2 < buf.Length)
            {
                byte b1 = buf[pos++];
                byte b2 = buf[pos++];
                byte b3 = buf[pos++];
                return ((b0 & 0x1F) << 24) | (b1 << 16) | (b2 << 8) | b3;
            }
            return 0;
        }

        private static int RvaToOffset(uint rva, List<SectionInfo> sections)
        {
            for (int i = 0; i < sections.Count; i++)
            {
                SectionInfo s = sections[i];
                uint span = Math.Max(s.VirtualSize, s.RawSize);
                if (rva >= s.VirtualAddress && rva < s.VirtualAddress + span)
                {
                    return (int)(s.RawOffset + (rva - s.VirtualAddress));
                }
            }
            return -1;
        }

        private static string ReadSerString(byte[] blob, ref int pos)
        {
            if (pos >= blob.Length) return null;
            if (blob[pos] == 0xFF) { pos++; return null; }
            int len = ReadCompressedUInt(blob, ref pos);
            if (len < 0 || pos + len > blob.Length) return null;
            string s = Encoding.UTF8.GetString(blob, pos, len);
            pos += len;
            return s;
        }

        private static bool IsNonPascalPublicName(string name)
        {
            if (string.IsNullOrEmpty(name)) return false;
            if (name.StartsWith("<") || name.StartsWith("$") || name.StartsWith("get_") || name.StartsWith("set_") ||
                name.StartsWith("add_") || name.StartsWith("remove_") || name.StartsWith("op_") ||
                name == ".ctor" || name == ".cctor" || name.StartsWith("Functions"))
            {
                return false;
            }
            char first = name[0];
            if (char.IsLower(first)) return true;
            // Flag ALL_CAPS multi-char public names (e.g. MYFUNC) that often surprise C# callers
            if (name.Length >= 4)
            {
                bool hasLower = false;
                int letters = 0;
                for (int i = 0; i < name.Length; i++)
                {
                    if (char.IsLetter(name[i]))
                    {
                        letters++;
                        if (char.IsLower(name[i])) { hasLower = true; break; }
                    }
                }
                if (letters >= 4 && !hasLower) return true;
            }
            return false;
        }

        public static XSharpAssemblyReport Inspect(string path)
        {
            byte[] data;
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                data = new byte[fs.Length];
                int read = 0;
                while (read < data.Length)
                {
                    int n = fs.Read(data, read, data.Length - read);
                    if (n <= 0) break;
                    read += n;
                }
            }

            if (data.Length < 128 || data[0] != 'M' || data[1] != 'Z')
                throw new InvalidDataException("Not a valid PE file (missing MZ header).");

            int peOff = BitConverter.ToInt32(data, 0x3C);
            if (peOff <= 0 || peOff + 24 > data.Length ||
                data[peOff] != 'P' || data[peOff + 1] != 'E' || data[peOff + 2] != 0 || data[peOff + 3] != 0)
                throw new InvalidDataException("Not a valid PE file (missing PE signature).");

            ushort machine = BitConverter.ToUInt16(data, peOff + 4);
            ushort numSections = BitConverter.ToUInt16(data, peOff + 6);
            ushort optHeaderSize = BitConverter.ToUInt16(data, peOff + 20);
            int optOff = peOff + 24;
            ushort magic = BitConverter.ToUInt16(data, optOff);
            bool isPe32Plus = (magic == 0x020B);
            int dataDirOff = optOff + (isPe32Plus ? 112 : 96);
            uint cliRva = BitConverter.ToUInt32(data, dataDirOff + (14 * 8));
            uint cliSize = BitConverter.ToUInt32(data, dataDirOff + (14 * 8) + 4);
            if (cliRva == 0 || cliSize == 0)
                throw new InvalidDataException("PE file does not contain a .NET CLI metadata header (native binary).");

            int secOff = optOff + optHeaderSize;
            List<SectionInfo> sections = new List<SectionInfo>();
            for (int i = 0; i < numSections; i++)
            {
                int o = secOff + (i * 40);
                SectionInfo s = new SectionInfo();
                s.VirtualSize = BitConverter.ToUInt32(data, o + 8);
                s.VirtualAddress = BitConverter.ToUInt32(data, o + 12);
                s.RawSize = BitConverter.ToUInt32(data, o + 16);
                s.RawOffset = BitConverter.ToUInt32(data, o + 20);
                sections.Add(s);
            }

            int cliOff = RvaToOffset(cliRva, sections);
            if (cliOff < 0 || cliOff + 72 > data.Length)
                throw new InvalidDataException("Invalid CLI header RVA.");

            uint metaRva = BitConverter.ToUInt32(data, cliOff + 8);
            uint cliFlags = BitConverter.ToUInt32(data, cliOff + 16);

            string arch;
            if (machine == 0x8664) arch = "x64";
            else if (machine == 0xAA64) arch = "ARM64";
            else if (machine == 0x014C)
            {
                if ((cliFlags & 0x00020000) != 0) arch = "AnyCPU (32-bit preferred)";
                else if ((cliFlags & 0x00000002) != 0) arch = "x86";
                else arch = "AnyCPU";
            }
            else arch = string.Format("Machine 0x{0:X4}", machine);

            int metaOff = RvaToOffset(metaRva, sections);
            if (metaOff < 0 || metaOff + 16 > data.Length || BitConverter.ToUInt32(data, metaOff) != 0x424A5342)
                throw new InvalidDataException("Invalid CLI metadata root (missing BSJB signature).");

            int verLen = BitConverter.ToInt32(data, metaOff + 12);
            string metaRuntimeVer = Encoding.UTF8.GetString(data, metaOff + 16, Math.Max(0, verLen)).TrimEnd('\0');
            int afterVer = metaOff + 16 + verLen;
            ushort streamCount = BitConverter.ToUInt16(data, afterVer + 2);
            int sPos = afterVer + 4;

            int tildeOff = 0, stringsOff = 0, stringsSize = 0, blobOff = 0, blobSize = 0;
            for (int i = 0; i < streamCount; i++)
            {
                uint relOff = BitConverter.ToUInt32(data, sPos);
                uint sz = BitConverter.ToUInt32(data, sPos + 4);
                sPos += 8;
                int nameStart = sPos;
                while (sPos < data.Length && data[sPos] != 0) sPos++;
                string sName = Encoding.ASCII.GetString(data, nameStart, sPos - nameStart);
                sPos++; // null terminator
                while ((sPos - metaOff) % 4 != 0) sPos++;

                if (sName == "#~" || sName == "#-") { tildeOff = metaOff + (int)relOff; }
                else if (sName == "#Strings") { stringsOff = metaOff + (int)relOff; stringsSize = (int)sz; }
                else if (sName == "#Blob") { blobOff = metaOff + (int)relOff; blobSize = (int)sz; }
            }

            if (tildeOff == 0)
                throw new InvalidDataException("Missing #~ metadata tables stream.");

            ReaderContext ctx = new ReaderContext();
            ctx.Data = data;
            ctx.StringsOff = stringsOff;
            ctx.StringsSize = stringsSize;
            ctx.BlobOff = blobOff;
            ctx.BlobSize = blobSize;
            for (int t = 0; t < 64; t++) ctx.Tables[t] = new TableLayout();

            byte heapSizes = data[tildeOff + 6];
            ctx.StringIdxSize = ((heapSizes & 0x01) != 0) ? 4 : 2;
            ctx.GuidIdxSize = ((heapSizes & 0x02) != 0) ? 4 : 2;
            ctx.BlobIdxSize = ((heapSizes & 0x04) != 0) ? 4 : 2;
            ulong validMask = BitConverter.ToUInt64(data, tildeOff + 8);

            int tPos = tildeOff + 24;
            for (int t = 0; t < 64; t++)
            {
                if ((validMask & (1UL << t)) != 0)
                {
                    ctx.Tables[t].RowCount = BitConverter.ToInt32(data, tPos);
                    tPos += 4;
                }
            }

            // Compute exact ECMA-335 row sizes
            int S = ctx.StringIdxSize;
            int G = ctx.GuidIdxSize;
            int B = ctx.BlobIdxSize;
            int szTypeDefOrRef = ctx.CodedIdxSize(2, 0x02, 0x01, 0x1B);
            int szHasConstant = ctx.CodedIdxSize(2, 0x04, 0x08, 0x17);
            int szHasCustomAttr = ctx.CodedIdxSize(5, 0x06, 0x04, 0x01, 0x02, 0x08, 0x09, 0x0A, 0x00, 0x0E, 0x17, 0x14, 0x11, 0x1A, 0x1B, 0x20, 0x23, 0x26, 0x27, 0x28, 0x2A, 0x2C, 0x2B);
            int szHasFieldMarshal = ctx.CodedIdxSize(1, 0x04, 0x08);
            int szHasDeclSec = ctx.CodedIdxSize(2, 0x02, 0x06, 0x20);
            int szMemberRefParent = ctx.CodedIdxSize(3, 0x02, 0x01, 0x1A, 0x06, 0x1B);
            int szHasSemantics = ctx.CodedIdxSize(1, 0x14, 0x17);
            int szMethodDefOrRef = ctx.CodedIdxSize(1, 0x06, 0x0A);
            int szMemberForwarded = ctx.CodedIdxSize(1, 0x04, 0x06);
            int szImplementation = ctx.CodedIdxSize(2, 0x26, 0x23, 0x27);
            int szCustomAttrType = ctx.CodedIdxSize(3, 0x06, 0x0A);
            int szResScope = ctx.CodedIdxSize(2, 0x00, 0x1A, 0x23, 0x01);
            int szTypeOrMethodDef = ctx.CodedIdxSize(1, 0x02, 0x06);

            int iField = ctx.TableIdxSize(0x04);
            int iMethod = ctx.TableIdxSize(0x06);
            int iParam = ctx.TableIdxSize(0x08);
            int iTypeDef = ctx.TableIdxSize(0x02);
            int iEvent = ctx.TableIdxSize(0x14);
            int iProperty = ctx.TableIdxSize(0x17);
            int iModuleRef = ctx.TableIdxSize(0x1A);
            int iAssemblyRef = ctx.TableIdxSize(0x23);
            int iGenericParam = ctx.TableIdxSize(0x2A);

            ctx.Tables[0x00].RowSize = 2 + S + G + G + G;
            ctx.Tables[0x01].RowSize = szResScope + S + S;
            ctx.Tables[0x02].RowSize = 4 + S + S + szTypeDefOrRef + iField + iMethod;
            ctx.Tables[0x03].RowSize = iField;
            ctx.Tables[0x04].RowSize = 2 + S + B;
            ctx.Tables[0x05].RowSize = iMethod;
            ctx.Tables[0x06].RowSize = 4 + 2 + 2 + S + B + iParam;
            ctx.Tables[0x07].RowSize = iParam;
            ctx.Tables[0x08].RowSize = 2 + 2 + S;
            ctx.Tables[0x09].RowSize = iTypeDef + szTypeDefOrRef;
            ctx.Tables[0x0A].RowSize = szMemberRefParent + S + B;
            ctx.Tables[0x0B].RowSize = 2 + szHasConstant + B;
            ctx.Tables[0x0C].RowSize = szHasCustomAttr + szCustomAttrType + B;
            ctx.Tables[0x0D].RowSize = szHasFieldMarshal + B;
            ctx.Tables[0x0E].RowSize = 2 + szHasDeclSec + B;
            ctx.Tables[0x0F].RowSize = 2 + 4 + iTypeDef;
            ctx.Tables[0x10].RowSize = 4 + iField;
            ctx.Tables[0x11].RowSize = B;
            ctx.Tables[0x12].RowSize = iTypeDef + iEvent;
            ctx.Tables[0x13].RowSize = iEvent;
            ctx.Tables[0x14].RowSize = 2 + S + szTypeDefOrRef;
            ctx.Tables[0x15].RowSize = iTypeDef + iProperty;
            ctx.Tables[0x16].RowSize = iProperty;
            ctx.Tables[0x17].RowSize = 2 + S + B;
            ctx.Tables[0x18].RowSize = 2 + iMethod + szHasSemantics;
            ctx.Tables[0x19].RowSize = iTypeDef + szMethodDefOrRef + szMethodDefOrRef;
            ctx.Tables[0x1A].RowSize = S;
            ctx.Tables[0x1B].RowSize = B;
            ctx.Tables[0x1C].RowSize = 2 + szMemberForwarded + S + iModuleRef;
            ctx.Tables[0x1D].RowSize = 4 + iField;
            ctx.Tables[0x1E].RowSize = 8;
            ctx.Tables[0x1F].RowSize = 4;
            ctx.Tables[0x20].RowSize = 4 + 8 + 4 + B + S + S;
            ctx.Tables[0x21].RowSize = 4;
            ctx.Tables[0x22].RowSize = 12;
            ctx.Tables[0x23].RowSize = 8 + 4 + B + S + S + B;
            ctx.Tables[0x24].RowSize = 4 + iAssemblyRef;
            ctx.Tables[0x25].RowSize = 12 + iAssemblyRef;
            ctx.Tables[0x26].RowSize = 4 + S + B;
            ctx.Tables[0x27].RowSize = 4 + 4 + S + S + szImplementation;
            ctx.Tables[0x28].RowSize = 4 + 4 + S + szImplementation;
            ctx.Tables[0x29].RowSize = iTypeDef + iTypeDef;
            ctx.Tables[0x2A].RowSize = 2 + 2 + szTypeOrMethodDef + S;
            ctx.Tables[0x2B].RowSize = szMethodDefOrRef + B;
            ctx.Tables[0x2C].RowSize = iGenericParam + szTypeDefOrRef;

            for (int t = 0; t < 64; t++)
            {
                ctx.Tables[t].Offset = tPos;
                if (ctx.Tables[t].RowCount > 0)
                {
                    tPos += ctx.Tables[t].RowCount * ctx.Tables[t].RowSize;
                }
            }

            XSharpAssemblyReport report = new XSharpAssemblyReport();
            report.FilePath = path;
            report.FileSize = data.Length;
            report.AssemblyName = Path.GetFileNameWithoutExtension(path);
            report.AssemblyVersion = "";
            report.Architecture = arch;
            report.StrongNameSigned = ((cliFlags & 0x00000008) != 0);
            report.MetadataRuntimeVersion = metaRuntimeVer;
            report.TargetFramework = "";
            report.CompilerVersion = "";
            report.ClassLibraryGlobalClass = "";
            report.ClassLibraryDefaultNamespace = "";
            report.ImplicitNamespaces = new List<string>();
            report.AssemblyRefs = new List<string>();
            report.XSharpAssemblyRefs = new List<string>();
            report.SynthesizedSymbols = new List<string>();
            report.StartupHooks = new List<string>();
            report.ClipperMethods = new List<string>();
            report.AllowLateBindingTypes = new List<string>();
            report.NeedsAccessToLocalsMembers = new List<string>();
            report.VoStructs = new List<XSharpVoStructInfo>();
            report.DynamicHotspotMemberRefs = new List<string>();
            report.CasingWarnings = new List<string>();
            report.PublicTypes = new List<XSharpPublicTypeInfo>();

            // Read Assembly (0x20)
            if (ctx.Tables[0x20].RowCount > 0)
            {
                int p = ctx.Tables[0x20].Offset;
                p += 4; // HashAlgId
                ushort maj = ctx.ReadU16(p); ushort min = ctx.ReadU16(p + 2);
                ushort bld = ctx.ReadU16(p + 4); ushort rev = ctx.ReadU16(p + 6);
                p += 8 + 4; // Version + Flags
                ctx.ReadIndex(ref p, B); // PublicKey
                string aName = ctx.GetString(ctx.ReadIndex(ref p, S));
                report.AssemblyName = aName;
                report.AssemblyVersion = string.Format("{0}.{1}.{2}.{3}", maj, min, bld, rev);
            }

            // Read AssemblyRef (0x23)
            for (int r = 0; r < ctx.Tables[0x23].RowCount; r++)
            {
                int p = ctx.Tables[0x23].Offset + (r * ctx.Tables[0x23].RowSize);
                ushort maj = ctx.ReadU16(p); ushort min = ctx.ReadU16(p + 2);
                ushort bld = ctx.ReadU16(p + 4); ushort rev = ctx.ReadU16(p + 6);
                p += 8 + 4;
                ctx.ReadIndex(ref p, B);
                string refName = ctx.GetString(ctx.ReadIndex(ref p, S));
                string entry = string.Format("{0} ({1}.{2}.{3}.{4})", refName, maj, min, bld, rev);
                report.AssemblyRefs.Add(entry);
                if (refName.StartsWith("XSharp.", StringComparison.OrdinalIgnoreCase) ||
                    refName.StartsWith("VO", StringComparison.OrdinalIgnoreCase))
                {
                    report.XSharpAssemblyRefs.Add(entry);
                }
            }

            // Read TypeRef (0x01)
            string[] typeRefNames = new string[ctx.Tables[0x01].RowCount + 1];
            for (int r = 1; r <= ctx.Tables[0x01].RowCount; r++)
            {
                int p = ctx.Tables[0x01].Offset + ((r - 1) * ctx.Tables[0x01].RowSize);
                ctx.ReadIndex(ref p, szResScope);
                string tName = ctx.GetString(ctx.ReadIndex(ref p, S));
                string tNs = ctx.GetString(ctx.ReadIndex(ref p, S));
                string full = string.IsNullOrEmpty(tNs) ? tName : (tNs + "." + tName);
                typeRefNames[r] = full;
                if (full == "XSharp.__Usual") report.ReferencesUsual = true;
            }

            // Read TypeDef (0x02)
            int tdCount = ctx.Tables[0x02].RowCount;
            report.TotalTypes = tdCount;
            string[] typeDefNames = new string[tdCount + 1];
            uint[] typeDefFlags = new uint[tdCount + 1];
            uint[] typeDefExtends = new uint[tdCount + 1];
            uint[] typeDefMethodStart = new uint[tdCount + 2];
            for (int r = 1; r <= tdCount; r++)
            {
                int p = ctx.Tables[0x02].Offset + ((r - 1) * ctx.Tables[0x02].RowSize);
                uint flags = ctx.ReadU32(p); p += 4;
                string tName = ctx.GetString(ctx.ReadIndex(ref p, S));
                string tNs = ctx.GetString(ctx.ReadIndex(ref p, S));
                uint ext = ctx.ReadIndex(ref p, szTypeDefOrRef);
                ctx.ReadIndex(ref p, iField);
                uint mStart = ctx.ReadIndex(ref p, iMethod);

                string full = string.IsNullOrEmpty(tNs) ? tName : (tNs + "." + tName);
                typeDefNames[r] = full;
                typeDefFlags[r] = flags;
                typeDefExtends[r] = ext;
                typeDefMethodStart[r] = mStart;

                if (tName == "Functions" || tName.StartsWith("Functions$", StringComparison.Ordinal) ||
                    tName == "Xs$SymbolTable" || tName == "Xs$PSZLiteralsTable")
                {
                    report.SynthesizedSymbols.Add(full);
                }
            }
            typeDefMethodStart[tdCount + 1] = (uint)(ctx.Tables[0x06].RowCount + 1);

            // Read MethodDef (0x06) + map each method row to its owning TypeDef
            int mdCount = ctx.Tables[0x06].RowCount;
            report.TotalMethods = mdCount;
            string[] methodNames = new string[mdCount + 1];
            ushort[] methodFlags = new ushort[mdCount + 1];
            int[] methodOwnerType = new int[mdCount + 1];

            for (int td = 1; td <= tdCount; td++)
            {
                uint start = typeDefMethodStart[td];
                uint end = typeDefMethodStart[td + 1];
                if (end < start) end = start;
                for (uint m = start; m < end && m <= mdCount; m++)
                {
                    methodOwnerType[m] = td;
                }
            }

            for (int m = 1; m <= mdCount; m++)
            {
                int p = ctx.Tables[0x06].Offset + ((m - 1) * ctx.Tables[0x06].RowSize);
                p += 4 + 2; // RVA + ImplFlags
                ushort mf = ctx.ReadU16(p); p += 2;
                string mName = ctx.GetString(ctx.ReadIndex(ref p, S));
                methodNames[m] = mName;
                methodFlags[m] = mf;

                int owner = methodOwnerType[m];
                string ownerName = (owner > 0) ? typeDefNames[owner] : "<Unknown>";
                if (mName == "$AppInit" || mName == "$AppExit" || mName == "RunInitProcs" ||
                    mName == "$Init1" || mName == "$Init2" || mName == "$Init3" || mName == "$Exit")
                {
                    report.StartupHooks.Add(ownerName + "." + mName);
                }

                // Virtual instance non-final non-special method (detects /vo3+ virtual overhead)
                bool isStatic = (mf & 0x0010) != 0;
                bool isVirtual = (mf & 0x0040) != 0;
                bool isSpecial = (mf & 0x0800) != 0;
                bool isInterface = (owner > 0) && ((typeDefFlags[owner] & 0x00000020) != 0);
                if (!isStatic && isVirtual && !isSpecial && !isInterface)
                {
                    report.VirtualInstanceMethodCount++;
                }
            }

            // Read MemberRef (0x0A) — map method ctor names for CustomAttributes + detect dynamic/macro hotspots
            int mrCount = ctx.Tables[0x0A].RowCount;
            string[] memberRefClass = new string[mrCount + 1];
            string[] memberRefName = new string[mrCount + 1];
            HashSet<string> hotspotNames = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
            {
                "__InternalSend", "__Send", "Send", "CSend", "_Send",
                "IVarGet", "IVarGetSelf", "IVarPut", "IVarPutSelf", "__IVarGet", "__IVarPut",
                "__VarGet", "__VarPut", "__MemVarGet", "__MemVarPut",
                "MCompile", "MExec", "ExecScript", "CreateInstance", "MemAlloc"
            };
            HashSet<string> seenHotspots = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            for (int r = 1; r <= mrCount; r++)
            {
                int p = ctx.Tables[0x0A].Offset + ((r - 1) * ctx.Tables[0x0A].RowSize);
                uint parentCoded = ctx.ReadIndex(ref p, szMemberRefParent);
                string mrName = ctx.GetString(ctx.ReadIndex(ref p, S));
                uint tag = parentCoded & 0x07;
                int pidx = (int)(parentCoded >> 3);
                string cls = "";
                if (tag == 0 && pidx >= 1 && pidx <= tdCount) cls = typeDefNames[pidx];
                else if (tag == 1 && pidx >= 1 && pidx < typeRefNames.Length) cls = typeRefNames[pidx];
                memberRefClass[r] = cls;
                memberRefName[r] = mrName;

                if (hotspotNames.Contains(mrName))
                {
                    string sigKey = string.IsNullOrEmpty(cls) ? mrName : (cls + "." + mrName);
                    if (seenHotspots.Add(sigKey))
                    {
                        report.DynamicHotspotMemberRefs.Add(sigKey);
                    }
                }
            }

            // Track per-type clipper counts for public summary
            Dictionary<int, int> clipperPerType = new Dictionary<int, int>();

            // Read CustomAttribute (0x0C)
            for (int r = 0; r < ctx.Tables[0x0C].RowCount; r++)
            {
                int p = ctx.Tables[0x0C].Offset + (r * ctx.Tables[0x0C].RowSize);
                uint parentCoded = ctx.ReadIndex(ref p, szHasCustomAttr);
                uint ctorCoded = ctx.ReadIndex(ref p, szCustomAttrType);
                uint valBlobIdx = ctx.ReadIndex(ref p, B);

                uint ctorTag = ctorCoded & 0x07;
                int ctorIdx = (int)(ctorCoded >> 3);
                string attrType = "";
                if (ctorTag == 2 && ctorIdx >= 1 && ctorIdx <= mdCount)
                {
                    int ow = methodOwnerType[ctorIdx];
                    if (ow > 0) attrType = typeDefNames[ow];
                }
                else if (ctorTag == 3 && ctorIdx >= 1 && ctorIdx <= mrCount)
                {
                    attrType = memberRefClass[ctorIdx];
                }

                if (string.IsNullOrEmpty(attrType)) continue;

                uint pTag = parentCoded & 0x1F;
                int pIdx = (int)(parentCoded >> 5);
                byte[] blob = ctx.GetBlob(valBlobIdx);
                int bp = (blob.Length >= 2 && blob[0] == 0x01 && blob[1] == 0x00) ? 2 : -1;

                if (attrType == "XSharp.Internal.CompilerVersionAttribute" && bp >= 0)
                {
                    string ver = ReadSerString(blob, ref bp);
                    if (!string.IsNullOrEmpty(ver)) report.CompilerVersion = ver;
                }
                else if (attrType == "System.Runtime.Versioning.TargetFrameworkAttribute" && bp >= 0)
                {
                    string tfm = ReadSerString(blob, ref bp);
                    if (!string.IsNullOrEmpty(tfm)) report.TargetFramework = tfm;
                }
                else if (attrType == "XSharp.Internal.ClassLibraryAttribute" && bp >= 0)
                {
                    report.ClassLibraryGlobalClass = ReadSerString(blob, ref bp) ?? "";
                    report.ClassLibraryDefaultNamespace = ReadSerString(blob, ref bp) ?? "";
                }
                else if (attrType == "XSharp.ImplicitNamespaceAttribute" && bp >= 0)
                {
                    string ns = ReadSerString(blob, ref bp);
                    if (!string.IsNullOrEmpty(ns)) report.ImplicitNamespaces.Add(ns);
                }
                else if (attrType == "XSharp.Internal.ClipperCallingConventionAttribute")
                {
                    if (pTag == 0 && pIdx >= 1 && pIdx <= mdCount)
                    {
                        int ow = methodOwnerType[pIdx];
                        string fullM = ((ow > 0) ? typeDefNames[ow] : "?") + "." + methodNames[pIdx];
                        report.ClipperMethods.Add(fullM);
                        if (ow > 0)
                        {
                            int cur;
                            clipperPerType[ow] = clipperPerType.TryGetValue(ow, out cur) ? (cur + 1) : 1;
                        }
                    }
                }
                else if (attrType == "XSharp.Internal.AllowLateBindingAttribute")
                {
                    if (pTag == 3 && pIdx >= 1 && pIdx <= tdCount)
                    {
                        report.AllowLateBindingTypes.Add(typeDefNames[pIdx]);
                    }
                }
                else if (attrType == "XSharp.Internal.NeedsAccessToLocalsAttribute")
                {
                    if (pTag == 0 && pIdx >= 1 && pIdx <= mdCount)
                    {
                        int ow = methodOwnerType[pIdx];
                        report.NeedsAccessToLocalsMembers.Add(((ow > 0) ? typeDefNames[ow] : "?") + "." + methodNames[pIdx]);
                    }
                }
                else if (attrType == "XSharp.Internal.VoStructAttribute")
                {
                    if (pTag == 3 && pIdx >= 1 && pIdx <= tdCount)
                    {
                        XSharpVoStructInfo vs = new XSharpVoStructInfo();
                        vs.TypeName = typeDefNames[pIdx];
                        if (bp >= 0 && bp + 8 <= blob.Length)
                        {
                            vs.Size32 = BitConverter.ToInt32(blob, bp);
                            vs.LargestMemberSize = BitConverter.ToInt32(blob, bp + 4);
                        }
                        report.VoStructs.Add(vs);
                    }
                }
                else if (attrType == "XSharp.Internal.IsInstanceAttribute")
                {
                    report.InstanceFieldAttributeCount++;
                }
            }

            // Build Public Types & C# interop casing summary
            for (int td = 1; td <= tdCount; td++)
            {
                uint fl = typeDefFlags[td];
                uint vis = fl & 0x07;
                bool isPublic = (vis == 1 || vis == 2); // Public or NestedPublic
                if (!isPublic) continue;

                string full = typeDefNames[td];
                if (full == "<Module>" || full.StartsWith("<", StringComparison.Ordinal)) continue;

                string shortName = full;
                int lastDot = full.LastIndexOf('.');
                if (lastDot >= 0 && lastDot + 1 < full.Length) shortName = full.Substring(lastDot + 1);
                if (IsNonPascalPublicName(shortName))
                {
                    report.CasingWarnings.Add("Type " + full);
                }

                string extName = "";
                uint extTag = typeDefExtends[td] & 0x03;
                int extIdx = (int)(typeDefExtends[td] >> 2);
                if (extTag == 1 && extIdx >= 1 && extIdx < typeRefNames.Length) extName = typeRefNames[extIdx];
                else if (extTag == 0 && extIdx >= 1 && extIdx <= tdCount) extName = typeDefNames[extIdx];

                string kind = "Class";
                if ((fl & 0x00000020) != 0) kind = "Interface";
                else if (extName == "System.ValueType") kind = "Struct";
                else if (extName == "System.Enum") kind = "Enum";
                else if (extName == "System.MulticastDelegate" || extName == "System.Delegate") kind = "Delegate";

                uint mStart = typeDefMethodStart[td];
                uint mEnd = typeDefMethodStart[td + 1];
                int mCnt = 0;
                int vCnt = 0;
                for (uint m = mStart; m < mEnd && m <= mdCount; m++)
                {
                    mCnt++;
                    ushort mf = methodFlags[m];
                    bool mPublic = (mf & 0x07) == 6;
                    if (mPublic && IsNonPascalPublicName(methodNames[m]))
                    {
                        report.CasingWarnings.Add("Method " + full + "." + methodNames[m]);
                    }
                    if ((mf & 0x0010) == 0 && (mf & 0x0040) != 0 && (mf & 0x0800) == 0 && kind != "Interface")
                    {
                        vCnt++;
                    }
                }

                int clipCnt = 0;
                clipperPerType.TryGetValue(td, out clipCnt);

                XSharpPublicTypeInfo pti = new XSharpPublicTypeInfo();
                pti.FullName = full;
                pti.Kind = kind;
                pti.IsSealed = (fl & 0x00000100) != 0;
                pti.IsAbstract = (fl & 0x00000080) != 0;
                pti.MethodCount = mCnt;
                pti.VirtualInstanceMethods = vCnt;
                pti.ClipperMethods = clipCnt;
                report.PublicTypes.Add(pti);
            }

            return report;
        }
    }
}
'@
    Add-Type -TypeDefinition $csharp -Language CSharp
}

$rep = [XSharpSkill.EcmaMetadataInspector]::Inspect($resolvedPath)

if (-not [string]::IsNullOrWhiteSpace($TypeFilter)) {
    $filtered = New-Object System.Collections.Generic.List[XSharpSkill.XSharpPublicTypeInfo]
    foreach ($pt in $rep.PublicTypes) {
        if ($pt.FullName.IndexOf($TypeFilter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
            [void]$filtered.Add($pt)
        }
    }
    $rep.PublicTypes = $filtered
}

if ($Json) {
    $rep | ConvertTo-Json -Depth 6
    exit 0
}

Write-Output ('=== XSHARP ASSEMBLY INSPECTION: {0} ===' -f $rep.FilePath)
Write-Output ('Assembly        : {0} v{1} ({2}, StrongName={3}, Size={4} bytes)' -f $rep.AssemblyName, $rep.AssemblyVersion, $rep.Architecture, $rep.StrongNameSigned, $rep.FileSize)
Write-Output ('TargetFramework : {0} (CLI Metadata: {1})' -f $(if ($rep.TargetFramework) { $rep.TargetFramework } else { '(not specified)' }), $rep.MetadataRuntimeVersion)
Write-Output ('X# CompilerVer  : {0}' -f $(if ($rep.CompilerVersion) { $rep.CompilerVersion } else { '(none - pure Core without XSharp.Core ref, or non-X#)' }))
if ($rep.ClassLibraryGlobalClass -or $rep.ClassLibraryDefaultNamespace) {
    Write-Output ('ClassLibraryAttr: GlobalClass={0} | DefaultNamespace={1}' -f $rep.ClassLibraryGlobalClass, $rep.ClassLibraryDefaultNamespace)
}
if ($rep.ImplicitNamespaces.Count -gt 0) {
    Write-Output ('ImplicitNS (/ins): {0}' -f ($rep.ImplicitNamespaces -join ', '))
}
Write-Output ('X#/VOSDK Refs   : {0}' -f $(if ($rep.XSharpAssemblyRefs.Count -gt 0) { $rep.XSharpAssemblyRefs -join ', ' } else { '(none - pure .NET Core assembly)' }))

Write-Output ''
Write-Output '--- COMPILER-SYNTHESIZED SYMBOLS & STARTUP HOOKS ---'
Write-Output ('Synthesized Types: {0}' -f $(if ($rep.SynthesizedSymbols.Count -gt 0) { $rep.SynthesizedSymbols -join ', ' } else { '(none)' }))
Write-Output ('Startup/ExitHooks: {0}' -f $(if ($rep.StartupHooks.Count -gt 0) { $rep.StartupHooks -join ', ' } else { '(none)' }))

Write-Output ''
Write-Output '--- HOT-PATH & LEGACY OVERHEAD AUDIT ---'
Write-Output ('Types: {0} | Methods: {1} | Virtual Instance Methods: {2} | References USUAL: {3}' -f $rep.TotalTypes, $rep.TotalMethods, $rep.VirtualInstanceMethodCount, $rep.ReferencesUsual)
Write-Output ('CLIPPER Methods          : {0}' -f $rep.ClipperMethods.Count)
foreach ($m in ($rep.ClipperMethods | Select-Object -First $MaxItems)) { Write-Output ('  - ' + $m) }
Write-Output ('[AllowLateBinding] Types : {0}' -f $rep.AllowLateBindingTypes.Count)
foreach ($t in ($rep.AllowLateBindingTypes | Select-Object -First $MaxItems)) { Write-Output ('  - ' + $t) }
Write-Output ('[NeedsAccessToLocals]    : {0}' -f $rep.NeedsAccessToLocalsMembers.Count)
foreach ($m in ($rep.NeedsAccessToLocalsMembers | Select-Object -First $MaxItems)) { Write-Output ('  - ' + $m) }
Write-Output ('VOSTRUCT Types           : {0} | VO INSTANCE Fields: {1}' -f $rep.VoStructs.Count, $rep.InstanceFieldAttributeCount)
foreach ($vs in ($rep.VoStructs | Select-Object -First $MaxItems)) {
    Write-Output ('  - {0} (Size32={1}, LargestMember={2})' -f $vs.TypeName, $vs.Size32, $vs.LargestMemberSize)
}
Write-Output ('Dynamic/Macro MemberRefs : {0}' -f $(if ($rep.DynamicHotspotMemberRefs.Count -gt 0) { $rep.DynamicHotspotMemberRefs -join ', ' } else { '(none)' }))

Write-Output ''
Write-Output ('--- PUBLIC API SURFACE ({0} types) ---' -f $rep.PublicTypes.Count)
foreach ($pt in ($rep.PublicTypes | Select-Object -First $MaxItems)) {
    $mod = if ($pt.IsAbstract -and $pt.IsSealed) { 'STATIC' } elseif ($pt.IsSealed) { 'SEALED' } elseif ($pt.IsAbstract) { 'ABSTRACT' } else { 'OPEN' }
    Write-Output ('  {0,-9} {1,-8} {2} (Methods={3}, Virtual={4}, Clipper={5})' -f $pt.Kind, $mod, $pt.FullName, $pt.MethodCount, $pt.VirtualInstanceMethods, $pt.ClipperMethods)
}
if ($rep.CasingWarnings.Count -gt 0) {
    Write-Output ''
    Write-Output ('--- C# INTEROP CASING WARNINGS ({0}) ---' -f $rep.CasingWarnings.Count)
    foreach ($cw in ($rep.CasingWarnings | Select-Object -First $MaxItems)) { Write-Output ('  - ' + $cw) }
}
