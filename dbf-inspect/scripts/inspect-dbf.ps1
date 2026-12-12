[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Path,

    [string]$IndexPath = '',

    [ValidateRange(0, 100)]
    [int]$SampleRows = 0,

    [ValidateRange(0, 5000000)]
    [int]$MaxScanRows = 50000,

    [ValidateSet('None', 'XSharpRecord', 'SqlDdl')]
    [string]$Emit = 'None',

    [switch]$Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
    throw "File not found: $Path"
}
$resolvedPath = (Resolve-Path -LiteralPath $Path).ProviderPath

$resolvedIndexPath = ''
if (-not [string]::IsNullOrWhiteSpace($IndexPath)) {
    if (-not (Test-Path -LiteralPath $IndexPath -PathType Leaf)) {
        throw "Index file not found: $IndexPath"
    }
    $resolvedIndexPath = (Resolve-Path -LiteralPath $IndexPath).ProviderPath
}

if (-not ('XSharpSkill.DbfBinaryInspector' -as [type])) {
    $csharp = @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Text;

namespace XSharpSkill
{
    public sealed class DbfFieldSummary
    {
        public int Index { get; set; }
        public string Name { get; set; }
        public string Type { get; set; }
        public int Offset { get; set; }
        public int Length { get; set; }
        public int Decimals { get; set; }
        public byte RawFlags { get; set; }
        public string FlagsText { get; set; }
        public bool IsSystem { get; set; }
        public bool IsNullable { get; set; }
        public bool IsBinary { get; set; }
        public bool IsAutoInc { get; set; }
        public int AutoIncNext { get; set; }
        public int AutoIncStep { get; set; }
        public bool HasTag { get; set; }
    }

    public sealed class DbfHeaderSummary
    {
        public string FilePath { get; set; }
        public long FileSize { get; set; }
        public string SignatureHex { get; set; }
        public string FormatName { get; set; }
        public string RecommendedRdd { get; set; }
        public bool IsVfp { get; set; }
        public string LastUpdate { get; set; }
        public uint RecordCount { get; set; }
        public int HeaderLength { get; set; }
        public int RecordLength { get; set; }
        public bool HasTransactionFlag { get; set; }
        public bool IsEncrypted { get; set; }
        public byte TableFlagsRaw { get; set; }
        public string TableFlagsText { get; set; }
        public byte CodePageByte { get; set; }
        public string CodePageHex { get; set; }
        public int OsCodePage { get; set; }
        public string CodePageName { get; set; }
        public bool IsAnsi { get; set; }
        public string DbcBacklink { get; set; }
        public long ExpectedMinFileSize { get; set; }
        public bool SizeWarning { get; set; }
        public string SizeWarningMessage { get; set; }
        public List<DbfFieldSummary> Fields { get; set; }
        public long ScannedRows { get; set; }
        public long ActiveRows { get; set; }
        public long DeletedRows { get; set; }
        public bool ScannedAllRows { get; set; }
        public List<Dictionary<string, string>> SampleRecords { get; set; }
    }

    public sealed class MemoHeaderSummary
    {
        public string FilePath { get; set; }
        public string MemoType { get; set; }
        public long FileSize { get; set; }
        public uint NextFreeBlock { get; set; }
        public int BlockSize { get; set; }
    }

    public sealed class CdxTagSummary
    {
        public string TagName { get; set; }
        public uint HeaderOffset { get; set; }
        public int KeyLength { get; set; }
        public byte OptionsRaw { get; set; }
        public string OptionsText { get; set; }
        public bool Descending { get; set; }
        public string VfpCollation { get; set; }
        public string KeyExpression { get; set; }
        public string ForExpression { get; set; }
    }

    public sealed class CdxFileSummary
    {
        public string FilePath { get; set; }
        public long FileSize { get; set; }
        public uint RootPageOffset { get; set; }
        public int TagCount { get; set; }
        public List<CdxTagSummary> Tags { get; set; }
        public string ParseWarning { get; set; }
    }

    public sealed class NtxFileSummary
    {
        public string FilePath { get; set; }
        public long FileSize { get; set; }
        public string SignatureHex { get; set; }
        public string SignatureFlags { get; set; }
        public int IndexingVersion { get; set; }
        public uint FirstPageOffset { get; set; }
        public uint NextUnusedPageOffset { get; set; }
        public int EntrySize { get; set; }
        public int KeySize { get; set; }
        public int KeyDecimals { get; set; }
        public int MaxItem { get; set; }
        public bool Unique { get; set; }
        public bool Descending { get; set; }
        public string OrderName { get; set; }
        public string KeyExpression { get; set; }
        public string ForExpression { get; set; }
    }

    public static class DbfBinaryInspector
    {
        private static bool _codePagesRegistered = false;

        private static void EnsureCodePagesRegistered()
        {
            if (_codePagesRegistered) return;
            _codePagesRegistered = true;
            try
            {
                Type providerType = Type.GetType("System.Text.CodePagesEncodingProvider, System.Text.Encoding.CodePages", false);
                if (providerType != null)
                {
                    PropertyInfo instProp = providerType.GetProperty("Instance", BindingFlags.Public | BindingFlags.Static);
                    if (instProp != null)
                    {
                        object provider = instProp.GetValue(null, null);
                        MethodInfo regMethod = typeof(Encoding).GetMethod("RegisterProvider", new Type[] { provider.GetType().BaseType });
                        if (regMethod != null)
                        {
                            regMethod.Invoke(null, new object[] { provider });
                        }
                    }
                }
            }
            catch
            {
                // Best-effort registration on .NET Core / PS 7+; PS 5.1 has Windows codepages built-in.
            }
        }

        private static Encoding ResolveEncoding(int osCodePage)
        {
            EnsureCodePagesRegistered();
            if (osCodePage > 0)
            {
                try
                {
                    return Encoding.GetEncoding(osCodePage);
                }
                catch
                {
                }
            }
            try
            {
                return Encoding.GetEncoding(1252);
            }
            catch
            {
                return Encoding.ASCII;
            }
        }

        private static void MapCodePage(byte ldid, out int osCp, out string name, out bool isAnsi)
        {
            isAnsi = false;
            switch (ldid)
            {
                case 0x00: osCp = 0; name = "Unspecified (0x00, inherits runtime SetAnsi/DOS CP)"; break;
                case 0x01: osCp = 437; name = "U.S. MS-DOS (CP 437)"; break;
                case 0x02: osCp = 850; name = "International MS-DOS (CP 850)"; break;
                case 0x03: osCp = 1252; name = "Windows ANSI (CP 1252)"; isAnsi = true; break;
                case 0x04: osCp = 10000; name = "Standard Macintosh (CP 10000)"; break;
                case 0x64: osCp = 852; name = "Eastern European MS-DOS (CP 852)"; break;
                case 0x65: osCp = 866; name = "Russian MS-DOS (CP 866)"; break;
                case 0x66: osCp = 865; name = "Nordic MS-DOS (CP 865)"; break;
                case 0x67: osCp = 861; name = "Icelandic MS-DOS (CP 861)"; break;
                case 0x68: osCp = 895; name = "Kamenicky Czech MS-DOS (CP 895)"; break;
                case 0x69: osCp = 620; name = "Mazovia Polish MS-DOS (CP 620)"; break;
                case 0x6A: osCp = 737; name = "Greek MS-DOS (CP 737)"; break;
                case 0x6B: osCp = 857; name = "Turkish MS-DOS (CP 857)"; break;
                case 0x6C: osCp = 863; name = "Canadian MS-DOS (CP 863)"; break;
                case 0x78: osCp = 950; name = "Chinese Traditional Windows (CP 950)"; isAnsi = true; break;
                case 0x79: osCp = 949; name = "Korean Windows (CP 949)"; isAnsi = true; break;
                case 0x7A: osCp = 936; name = "Chinese Simplified Windows (CP 936)"; isAnsi = true; break;
                case 0x7B: osCp = 932; name = "Japanese Windows (CP 932)"; isAnsi = true; break;
                case 0x7C: osCp = 874; name = "Thai Windows (CP 874)"; isAnsi = true; break;
                case 0x7D: osCp = 1255; name = "Hebrew Windows (CP 1255)"; isAnsi = true; break;
                case 0x7E: osCp = 1256; name = "Arabic Windows (CP 1256)"; isAnsi = true; break;
                case 0x96: osCp = 10007; name = "Russian Macintosh (CP 10007)"; break;
                case 0x97: osCp = 10029; name = "Eastern European Macintosh (CP 10029)"; break;
                case 0x98: osCp = 10006; name = "Greek Macintosh (CP 10006)"; break;
                case 0xC8: osCp = 1250; name = "Eastern European Windows (CP 1250)"; isAnsi = true; break;
                case 0xC9: osCp = 1251; name = "Russian Windows (CP 1251)"; isAnsi = true; break;
                case 0xCA: osCp = 1254; name = "Turkish Windows (CP 1254)"; isAnsi = true; break;
                case 0xCB: osCp = 1253; name = "Greek Windows (CP 1253)"; isAnsi = true; break;
                case 0xCC: osCp = 1257; name = "Baltic Windows (CP 1257)"; isAnsi = true; break;
                default: osCp = 0; name = string.Format("Unknown LDID (0x{0:X2})", ldid); break;
            }
        }

        private static void MapSignature(byte sig, out string formatName, out string recommendedRdd, out bool isVfp)
        {
            isVfp = false;
            switch (sig)
            {
                case 0x02: formatName = "FoxBASE"; recommendedRdd = "DBFCDX"; break;
                case 0x03: formatName = "FoxBASE+ / dBASE III PLUS (no memo)"; recommendedRdd = "DBFNTX or DBFCDX"; break;
                case 0x04: formatName = "dBASE IV (no memo)"; recommendedRdd = "DBFCDX"; break;
                case 0x05: formatName = "dBASE 5 (no memo)"; recommendedRdd = "DBFCDX"; break;
                case 0x06: formatName = "Clipper SIX Encrypted (no memo)"; recommendedRdd = "DBFCDX"; break;
                case 0x07: formatName = "VO / Vulcan ANSI (no memo)"; recommendedRdd = "DBFNTX or DBFCDX"; break;
                case 0x13: formatName = "FlagShip DBV"; recommendedRdd = "DBFCDX"; break;
                case 0x23: formatName = "FlagShip 2/4/8"; recommendedRdd = "DBFCDX"; break;
                case 0x30: formatName = "Visual FoxPro"; recommendedRdd = "DBFVFP"; isVfp = true; break;
                case 0x31: formatName = "Visual FoxPro (AutoIncrement)"; recommendedRdd = "DBFVFP"; isVfp = true; break;
                case 0x32: formatName = "Visual FoxPro (Varchar/Varbinary)"; recommendedRdd = "DBFVFP"; isVfp = true; break;
                case 0x33: formatName = "FlagShip 2/4/8 with DBV"; recommendedRdd = "DBFCDX"; break;
                case 0x43: formatName = "dBASE IV SQL table (no memo)"; recommendedRdd = "DBFCDX"; break;
                case 0x63: formatName = "dBASE IV SQL system (no memo)"; recommendedRdd = "DBFCDX"; break;
                case 0x7B: formatName = "dBASE IV with memo"; recommendedRdd = "DBFCDX"; break;
                case 0x83: formatName = "FoxBASE+ / dBASE III PLUS (with DBT memo)"; recommendedRdd = "DBFNTX"; break;
                case 0x86: formatName = "Clipper SIX Encrypted (with DBT memo)"; recommendedRdd = "DBFNTX"; break;
                case 0x87: formatName = "VO / Vulcan ANSI (with memo)"; recommendedRdd = "DBFNTX or DBFCDX"; break;
                case 0x8B: formatName = "dBASE IV (with memo)"; recommendedRdd = "DBFCDX"; break;
                case 0xCB: formatName = "dBASE IV SQL table (with memo)"; recommendedRdd = "DBFCDX"; break;
                case 0xE5: formatName = "Clipper SIX (with SMT memo)"; recommendedRdd = "DBFCDX"; break;
                case 0xE6: formatName = "Clipper SIX Encrypted (with SMT memo)"; recommendedRdd = "DBFCDX"; break;
                case 0xF5: formatName = "FoxPro 2.x (with FPT memo)"; recommendedRdd = "DBFCDX or DBFVFP"; break;
                case 0xF6: formatName = "Clipper SIX Encrypted (with FPT memo)"; recommendedRdd = "DBFCDX"; break;
                case 0xFB: formatName = "FoxBASE"; recommendedRdd = "DBFCDX"; break;
                default: formatName = string.Format("Unknown (0x{0:X2})", sig); recommendedRdd = "Inspect manually"; break;
            }
        }

        private static string ReadNullTerminated(byte[] buffer, int offset, int maxLen, Encoding enc)
        {
            if (offset >= buffer.Length || maxLen <= 0) return string.Empty;
            int avail = Math.Min(maxLen, buffer.Length - offset);
            int len = 0;
            while (len < avail && buffer[offset + len] != 0) len++;
            if (len == 0) return string.Empty;
            return enc.GetString(buffer, offset, len).Trim();
        }

        private static int ReadExact(Stream s, byte[] buf, int offset, int count)
        {
            int total = 0;
            while (total < count)
            {
                int n = s.Read(buf, offset + total, count - total);
                if (n <= 0) break;
                total += n;
            }
            return total;
        }

        private static string DecodeFieldValue(byte[] rec, DbfFieldSummary f, Encoding enc, bool isVfp)
        {
            if (f.Offset < 0 || f.Offset + f.Length > rec.Length) return "<out-of-range>";
            string t = f.Type;
            if (t == "C" || t == "V")
            {
                return enc.GetString(rec, f.Offset, f.Length).TrimEnd(' ', '\0');
            }
            if (t == "N" || t == "F")
            {
                return Encoding.ASCII.GetString(rec, f.Offset, f.Length).Trim();
            }
            if (t == "D")
            {
                string raw = Encoding.ASCII.GetString(rec, f.Offset, f.Length).Trim();
                if (raw.Length == 8) return raw.Substring(0, 4) + "-" + raw.Substring(4, 2) + "-" + raw.Substring(6, 2);
                return raw;
            }
            if (t == "L")
            {
                char ch = (char)rec[f.Offset];
                if (ch == 'T' || ch == 't' || ch == 'Y' || ch == 'y') return "TRUE";
                if (ch == 'F' || ch == 'f' || ch == 'N' || ch == 'n') return "FALSE";
                return "";
            }
            if (t == "I" && f.Length >= 4)
            {
                return BitConverter.ToInt32(rec, f.Offset).ToString(CultureInfo.InvariantCulture);
            }
            if (t == "B" && f.Length >= 8)
            {
                return BitConverter.ToDouble(rec, f.Offset).ToString("G", CultureInfo.InvariantCulture);
            }
            if (t == "Y" && f.Length >= 8)
            {
                decimal val = BitConverter.ToInt64(rec, f.Offset) / 10000m;
                return val.ToString(CultureInfo.InvariantCulture);
            }
            if (t == "T" && f.Length >= 8)
            {
                int julian = BitConverter.ToInt32(rec, f.Offset);
                int ms = BitConverter.ToInt32(rec, f.Offset + 4);
                if (julian == 0 && ms == 0) return "";
                try
                {
                    // Julian Day 1721426 = 0001-01-01
                    DateTime dt = new DateTime(1, 1, 1).AddDays(julian - 1721426).AddMilliseconds(ms);
                    return dt.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture);
                }
                catch
                {
                    return string.Format("JDN:{0}+{1}ms", julian, ms);
                }
            }
            if (t == "M" || t == "G" || t == "P")
            {
                if (isVfp && f.Length == 4)
                {
                    int blk = BitConverter.ToInt32(rec, f.Offset);
                    return blk > 0 ? ("<memo block " + blk + ">") : "";
                }
                string blkStr = Encoding.ASCII.GetString(rec, f.Offset, f.Length).Trim();
                return blkStr.Length > 0 ? ("<memo block " + blkStr + ">") : "";
            }
            if (t == "0")
            {
                return "0x" + BitConverter.ToString(rec, f.Offset, f.Length).Replace("-", "");
            }
            return BitConverter.ToString(rec, f.Offset, Math.Min(f.Length, 16));
        }

        public static DbfHeaderSummary ReadDbf(string path, int maxScanRows, int sampleRows)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                if (fs.Length < 32)
                {
                    throw new InvalidDataException("File is smaller than a 32-byte DBF header.");
                }

                byte[] hdr = new byte[32];
                ReadExact(fs, hdr, 0, 32);

                byte sig = hdr[0];
                string formatName;
                string recommendedRdd;
                bool isVfp;
                MapSignature(sig, out formatName, out recommendedRdd, out isVfp);

                int rawYear = hdr[1];
                int fullYear = (rawYear >= 80 && rawYear <= 99) ? (1900 + rawYear) : (2000 + rawYear);
                uint recCount = BitConverter.ToUInt32(hdr, 4);
                int headerLen = BitConverter.ToUInt16(hdr, 8);
                int recLen = BitConverter.ToUInt16(hdr, 10);
                byte tx = hdr[14];
                byte encFlag = hdr[15];
                byte tableFlags = hdr[28];
                byte cpByte = hdr[29];

                int osCp;
                string cpName;
                bool isAnsi;
                MapCodePage(cpByte, out osCp, out cpName, out isAnsi);
                Encoding textEnc = ResolveEncoding(osCp);

                List<string> tfParts = new List<string>();
                if ((tableFlags & 1) != 0) tfParts.Add("HasStructuralCDX");
                if ((tableFlags & 2) != 0) tfParts.Add("HasMemoField");
                if ((tableFlags & 4) != 0) tfParts.Add("IsDBC");
                if ((tableFlags & 128) != 0) tfParts.Add("IsOLE");

                DbfHeaderSummary summary = new DbfHeaderSummary();
                summary.FilePath = path;
                summary.FileSize = fs.Length;
                summary.SignatureHex = string.Format("0x{0:X2}", sig);
                summary.FormatName = formatName;
                summary.RecommendedRdd = recommendedRdd;
                summary.IsVfp = isVfp;
                summary.LastUpdate = string.Format("{0:D4}-{1:D2}-{2:D2}", fullYear, hdr[2], hdr[3]);
                summary.RecordCount = recCount;
                summary.HeaderLength = headerLen;
                summary.RecordLength = recLen;
                summary.HasTransactionFlag = (tx != 0);
                summary.IsEncrypted = (encFlag != 0);
                summary.TableFlagsRaw = tableFlags;
                summary.TableFlagsText = tfParts.Count > 0 ? string.Join(", ", tfParts.ToArray()) : "None";
                summary.CodePageByte = cpByte;
                summary.CodePageHex = string.Format("0x{0:X2}", cpByte);
                summary.OsCodePage = osCp;
                summary.CodePageName = cpName;
                summary.IsAnsi = isAnsi;
                summary.DbcBacklink = "";
                summary.Fields = new List<DbfFieldSummary>();
                summary.SampleRecords = new List<Dictionary<string, string>>();

                int readHeaderSize = (int)Math.Min(fs.Length, Math.Max(32, headerLen));
                byte[] fullHeader = new byte[readHeaderSize];
                fs.Position = 0;
                ReadExact(fs, fullHeader, 0, readHeaderSize);

                int pos = 32;
                int runningOffset = 1; // byte 0 of every record is deletion flag
                int fieldIdx = 1;
                while (pos < fullHeader.Length)
                {
                    if (fullHeader[pos] == 0x0D)
                    {
                        pos++;
                        break;
                    }
                    if (pos + 32 > fullHeader.Length) break;

                    string fname = ReadNullTerminated(fullHeader, pos, 11, Encoding.ASCII);
                    char ftypeChar = (char)fullHeader[pos + 11];
                    int foffset = BitConverter.ToInt32(fullHeader, pos + 12);
                    int flen = fullHeader[pos + 16];
                    int fdec = fullHeader[pos + 17];
                    byte fflags = fullHeader[pos + 18];
                    int fcounter = BitConverter.ToInt32(fullHeader, pos + 19);
                    int fincStep = fullHeader[pos + 23];
                    byte fhasTag = fullHeader[pos + 31];

                    // Classic Clipper/VO extended character width (>255) stores high byte in decimals when non-VFP
                    int effLen = flen;
                    int effDec = fdec;
                    if (!isVfp && ftypeChar == 'C' && fdec > 0)
                    {
                        effLen = flen + (fdec * 256);
                        effDec = 0;
                    }

                    int actualOffset = (isVfp && foffset > 0) ? foffset : runningOffset;
                    runningOffset = actualOffset + effLen;

                    List<string> ffParts = new List<string>();
                    bool fSys = isVfp && ((fflags & 1) != 0);
                    bool fNull = isVfp && ((fflags & 2) != 0);
                    bool fBin = isVfp && ((fflags & 4) != 0);
                    bool fAuto = isVfp && ((fflags & 12) == 12);
                    if (fSys) ffParts.Add("System");
                    if (fNull) ffParts.Add("Nullable");
                    if (fBin) ffParts.Add("Binary");
                    if (fAuto) ffParts.Add("AutoInc");

                    DbfFieldSummary field = new DbfFieldSummary();
                    field.Index = fieldIdx++;
                    field.Name = fname;
                    field.Type = ftypeChar.ToString();
                    field.Offset = actualOffset;
                    field.Length = effLen;
                    field.Decimals = effDec;
                    field.RawFlags = fflags;
                    field.FlagsText = ffParts.Count > 0 ? string.Join(", ", ffParts.ToArray()) : "";
                    field.IsSystem = fSys;
                    field.IsNullable = fNull;
                    field.IsBinary = fBin;
                    field.IsAutoInc = fAuto;
                    field.AutoIncNext = fcounter;
                    field.AutoIncStep = fincStep;
                    field.HasTag = (fhasTag != 0);
                    summary.Fields.Add(field);

                    pos += 32;
                }

                // VFP 263-byte DBC backlink follows 0x0D terminator
                if (isVfp && pos < fullHeader.Length)
                {
                    int backlinkLen = Math.Min(263, fullHeader.Length - pos);
                    summary.DbcBacklink = ReadNullTerminated(fullHeader, pos, backlinkLen, Encoding.ASCII);
                }

                summary.ExpectedMinFileSize = (long)headerLen + ((long)recCount * (long)recLen);
                if (headerLen < 32 || recLen < 1)
                {
                    summary.SizeWarning = true;
                    summary.SizeWarningMessage = "Invalid header or record length.";
                }
                else if (fs.Length < summary.ExpectedMinFileSize)
                {
                    summary.SizeWarning = true;
                    summary.SizeWarningMessage = string.Format("File appears truncated: size {0} < expected minimum {1} bytes.", fs.Length, summary.ExpectedMinFileSize);
                }
                else
                {
                    summary.SizeWarning = false;
                    summary.SizeWarningMessage = "";
                }

                // Bounded row scan + sample extraction
                long rowsToScan = (maxScanRows > 0 && recLen > 0 && headerLen >= 32)
                    ? Math.Min((long)recCount, (long)maxScanRows)
                    : 0;
                long maxRowsInFile = (recLen > 0 && fs.Length > headerLen) ? ((fs.Length - headerLen) / recLen) : 0;
                if (rowsToScan > maxRowsInFile) rowsToScan = maxRowsInFile;

                summary.ScannedAllRows = (rowsToScan >= (long)recCount);
                if (rowsToScan > 0)
                {
                    byte[] recBuf = new byte[recLen];
                    fs.Position = headerLen;
                    for (long i = 0; i < rowsToScan; i++)
                    {
                        int n = ReadExact(fs, recBuf, 0, recLen);
                        if (n < recLen) break;
                        summary.ScannedRows++;
                        bool deleted = (recBuf[0] == 0x2A);
                        if (deleted) summary.DeletedRows++; else summary.ActiveRows++;

                        if (sampleRows > 0 && summary.SampleRecords.Count < sampleRows)
                        {
                            Dictionary<string, string> rowDict = new Dictionary<string, string>();
                            rowDict["_RecNo"] = (i + 1).ToString(CultureInfo.InvariantCulture);
                            rowDict["_Deleted"] = deleted ? "TRUE" : "FALSE";
                            foreach (DbfFieldSummary f in summary.Fields)
                            {
                                if (f.Name == "_NullFlags") continue;
                                rowDict[f.Name] = DecodeFieldValue(recBuf, f, textEnc, isVfp);
                            }
                            summary.SampleRecords.Add(rowDict);
                        }
                    }
                }

                return summary;
            }
        }

        public static MemoHeaderSummary ReadMemo(string path)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                string ext = Path.GetExtension(path).ToLowerInvariant();
                byte[] hdr = new byte[Math.Min(512, fs.Length)];
                ReadExact(fs, hdr, 0, hdr.Length);

                MemoHeaderSummary m = new MemoHeaderSummary();
                m.FilePath = path;
                m.FileSize = fs.Length;

                if (ext == ".fpt")
                {
                    m.MemoType = "FPT (FoxPro/VFP)";
                    if (hdr.Length >= 8)
                    {
                        // Big-endian Fox notation
                        m.NextFreeBlock = ((uint)hdr[0] << 24) | ((uint)hdr[1] << 16) | ((uint)hdr[2] << 8) | hdr[3];
                        int bs = (hdr[6] << 8) | hdr[7];
                        m.BlockSize = (bs == 0) ? 512 : bs;
                    }
                }
                else
                {
                    m.MemoType = "DBT (dBASE/Clipper/VO)";
                    if (hdr.Length >= 4)
                    {
                        m.NextFreeBlock = BitConverter.ToUInt32(hdr, 0);
                    }
                    m.BlockSize = 512;
                }
                return m;
            }
        }

        public static NtxFileSummary ReadNtx(string path)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                if (fs.Length < 1024)
                {
                    throw new InvalidDataException("File is smaller than a 1024-byte NTX header.");
                }
                byte[] buf = new byte[1024];
                ReadExact(fs, buf, 0, 1024);

                ushort sig = BitConverter.ToUInt16(buf, 0);
                List<string> sf = new List<string>();
                if ((sig & 0x0001) != 0) sf.Add("Conditional");
                if ((sig & 0x0002) != 0) sf.Add("Clipper");
                if ((sig & 0x0004) != 0) sf.Add("Clipper5");
                if ((sig & 0x0008) != 0) sf.Add("Partial");
                if ((sig & 0x0010) != 0) sf.Add("NewLock");
                if ((sig & 0x0020) != 0) sf.Add("HpLock");
                if ((sig & 0x0200) != 0) sf.Add("LargeFile");
                if ((sig & 0x8000) != 0) sf.Add("Compound");

                NtxFileSummary ntx = new NtxFileSummary();
                ntx.FilePath = path;
                ntx.FileSize = fs.Length;
                ntx.SignatureHex = string.Format("0x{0:X4}", sig);
                ntx.SignatureFlags = sf.Count > 0 ? string.Join(", ", sf.ToArray()) : "None";
                ntx.IndexingVersion = BitConverter.ToUInt16(buf, 2);
                ntx.FirstPageOffset = BitConverter.ToUInt32(buf, 4);
                ntx.NextUnusedPageOffset = BitConverter.ToUInt32(buf, 8);
                ntx.EntrySize = BitConverter.ToUInt16(buf, 12);
                ntx.KeySize = BitConverter.ToUInt16(buf, 14);
                ntx.KeyDecimals = BitConverter.ToUInt16(buf, 16);
                ntx.MaxItem = BitConverter.ToUInt16(buf, 18);
                ntx.KeyExpression = ReadNullTerminated(buf, 22, 256, Encoding.ASCII);
                ntx.Unique = BitConverter.ToUInt16(buf, 278) != 0;
                ntx.Descending = BitConverter.ToUInt16(buf, 280) != 0;
                ntx.ForExpression = ReadNullTerminated(buf, 282, 256, Encoding.ASCII);
                ntx.OrderName = ReadNullTerminated(buf, 538, 11, Encoding.ASCII);
                return ntx;
            }
        }

        private static string DecodeCdxOptions(byte opt)
        {
            List<string> parts = new List<string>();
            if ((opt & 0x01) != 0) parts.Add("Unique");
            if ((opt & 0x08) != 0) parts.Add("HasForFilter");
            if ((opt & 0x10) != 0) parts.Add("BitVector");
            if ((opt & 0x20) != 0) parts.Add("Compact");
            if ((opt & 0x40) != 0) parts.Add("Compound");
            if ((opt & 0x80) != 0) parts.Add("Primary/Candidate");
            return parts.Count > 0 ? string.Join(", ", parts.ToArray()) : "Standard";
        }

        public static CdxFileSummary ReadCdx(string path)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                if (fs.Length < 1024)
                {
                    throw new InvalidDataException("File is smaller than a 1024-byte CDX header.");
                }

                byte[] fileHdr = new byte[512];
                ReadExact(fs, fileHdr, 0, 512);

                uint rootPage = BitConverter.ToUInt32(fileHdr, 0);
                int rootKeyLen = BitConverter.ToUInt16(fileHdr, 12);
                if (rootKeyLen <= 0 || rootKeyLen > 240) rootKeyLen = 10;

                CdxFileSummary summary = new CdxFileSummary();
                summary.FilePath = path;
                summary.FileSize = fs.Length;
                summary.RootPageOffset = rootPage;
                summary.Tags = new List<CdxTagSummary>();
                summary.ParseWarning = "";

                if (rootPage + 512 > fs.Length)
                {
                    summary.ParseWarning = "Root tag-list page offset exceeds file length.";
                    return summary;
                }

                byte[] leaf = new byte[512];
                fs.Position = rootPage;
                ReadExact(fs, leaf, 0, 512);

                ushort nodeAttr = BitConverter.ToUInt16(leaf, 0);
                int numKeys = BitConverter.ToUInt16(leaf, 2);
                if ((nodeAttr & 2) == 0)
                {
                    summary.ParseWarning = string.Format("CDX root page at 0x{0:X} is not a leaf tag list (attr=0x{1:X2}).", rootPage, nodeAttr);
                    return summary;
                }

                uint recnoMask = BitConverter.ToUInt32(leaf, 14);
                byte dupMask = leaf[18];
                byte trailMask = leaf[19];
                byte recBits = leaf[20];
                byte dupBits = leaf[21];
                byte trailBits = leaf[22];
                byte dataBytes = leaf[23];

                if (dataBytes == 0 || dataBytes > 8)
                {
                    summary.ParseWarning = "Invalid CDX leaf key descriptor width.";
                    return summary;
                }

                byte[] prevKey = new byte[rootKeyLen];
                int textCursor = 512;
                List<KeyValuePair<string, uint>> tagEntries = new List<KeyValuePair<string, uint>>();

                for (int i = 0; i < numKeys; i++)
                {
                    int descOff = 24 + (i * dataBytes);
                    if (descOff + dataBytes > 512) break;

                    uint tagPageOff;
                    if (recBits <= 16)
                    {
                        tagPageOff = (uint)(BitConverter.ToUInt16(leaf, descOff) & recnoMask);
                    }
                    else
                    {
                        tagPageOff = (uint)(BitConverter.ToUInt32(leaf, descOff) & recnoMask);
                    }

                    // Match FoxPro / XSharp.RDD.CDX CdxLeafPage._getDupTrail bit layout in final 2 bytes
                    int trailCount = 0;
                    int dupCount = 0;
                    if (dataBytes >= 2 && dupBits <= 8)
                    {
                        ushort wData = BitConverter.ToUInt16(leaf, descOff + dataBytes - 2);
                        int shift = 8 - dupBits;
                        ushort shifted = (ushort)(wData >> shift);
                        trailCount = ((shifted >> 8) & 0xFF) & trailMask;
                        dupCount = ((shifted & 0xFF) >> shift) & dupMask;
                    }

                    int storedBytes = rootKeyLen - dupCount - trailCount;
                    if (storedBytes < 0 || textCursor - storedBytes < descOff + dataBytes)
                    {
                        summary.ParseWarning = "CDX tag-list key decompression hit bounds limit.";
                        break;
                    }

                    textCursor -= storedBytes;
                    byte[] curKey = new byte[rootKeyLen];
                    if (dupCount > 0)
                    {
                        Array.Copy(prevKey, 0, curKey, 0, Math.Min(dupCount, rootKeyLen));
                    }
                    if (storedBytes > 0)
                    {
                        Array.Copy(leaf, textCursor, curKey, dupCount, storedBytes);
                    }
                    prevKey = curKey;

                    string tagName = ReadNullTerminated(curKey, 0, rootKeyLen, Encoding.ASCII);
                    tagEntries.Add(new KeyValuePair<string, uint>(tagName, tagPageOff));
                }

                // Sort by tag header offset (matching XSharp.RDD.CDX)
                tagEntries.Sort(delegate(KeyValuePair<string, uint> a, KeyValuePair<string, uint> b)
                {
                    return a.Value.CompareTo(b.Value);
                });

                byte[] tagBuf = new byte[1024];
                foreach (KeyValuePair<string, uint> entry in tagEntries)
                {
                    if ((long)entry.Value + 1024 > fs.Length) continue;
                    fs.Position = entry.Value;
                    ReadExact(fs, tagBuf, 0, 1024);

                    int kLen = BitConverter.ToUInt16(tagBuf, 0x0C);
                    byte opts = tagBuf[0x0E];
                    string vfpCol = ReadNullTerminated(tagBuf, 0x1EE, 8, Encoding.ASCII);
                    bool desc = BitConverter.ToUInt16(tagBuf, 0x1F6) != 0;
                    int forPos = BitConverter.ToUInt16(tagBuf, 0x1F8);
                    int forLen = BitConverter.ToUInt16(tagBuf, 0x1FA);
                    int keyPos = BitConverter.ToUInt16(tagBuf, 0x1FC);
                    int keyLen = BitConverter.ToUInt16(tagBuf, 0x1FE);

                    string keyExpr = (keyLen > 0 && 512 + keyPos < 1024)
                        ? ReadNullTerminated(tagBuf, 512 + keyPos, Math.Min(keyLen, 1024 - (512 + keyPos)), Encoding.ASCII)
                        : "";
                    string forExpr = (forLen > 0 && 512 + forPos < 1024)
                        ? ReadNullTerminated(tagBuf, 512 + forPos, Math.Min(forLen, 1024 - (512 + forPos)), Encoding.ASCII)
                        : "";

                    CdxTagSummary tag = new CdxTagSummary();
                    tag.TagName = entry.Key;
                    tag.HeaderOffset = entry.Value;
                    tag.KeyLength = kLen;
                    tag.OptionsRaw = opts;
                    tag.OptionsText = DecodeCdxOptions(opts);
                    tag.Descending = desc;
                    tag.VfpCollation = vfpCol;
                    tag.KeyExpression = keyExpr;
                    tag.ForExpression = forExpr;
                    summary.Tags.Add(tag);
                }

                summary.TagCount = summary.Tags.Count;
                return summary;
            }
        }
    }
}
'@
    Add-Type -TypeDefinition $csharp -Language CSharp
}

function ConvertTo-XSharpIdentifier {
    param([string]$RawName)
    $clean = $RawName -replace '[^A-Za-z0-9_]', '_'
    if ($clean -match '^[0-9]') { $clean = '_' + $clean }
    if ([string]::IsNullOrWhiteSpace($clean)) { $clean = 'Field' }

    # PascalCase simple all-caps DBF names (e.g. CUST_NAME -> CustName)
    $parts = $clean -split '_' | Where-Object { $_ -ne '' }
    $pascal = ($parts | ForEach-Object {
        if ($_.Length -le 1) { $_.ToUpperInvariant() }
        else { $_.Substring(0, 1).ToUpperInvariant() + $_.Substring(1).ToLowerInvariant() }
    }) -join ''
    if ([string]::IsNullOrWhiteSpace($pascal)) { $pascal = $clean }

    $keywords = @(
        'ACCESS','ARRAY','AS','ASSIGN','BEGIN','BINARY','BREAK','CASE','CAST','CLASS','CODEBLOCK',
        'CURRENCY','DATE','DECLARE','DEFINE','DIM','DO','DOWNTO','ELSE','ELSEIF','END','EXIT',
        'EXPORT','FIELD','FLOAT','FOR','FUNCTION','GLOBAL','HIDDEN','IF','IIF','IN','INHERIT',
        'INSTANCE','IS','LOCAL','LOOP','MEMBER','MEMVAR','METHOD','NAMEOF','NEXT','OBJECT',
        'OTHERWISE','PARAMETERS','PRIVATE','PROCEDURE','PROTECTED','PSZ','PUBLIC','RECOVER',
        'RETURN','SELF','SEQUENCE','SIZEOF','STATIC','STEP','STRICT','SUPER','SYMBOL','TO',
        'TYPEOF','UNION','UPTO','USING','USUAL','WHILE'
    )
    if ($keywords -contains $pascal.ToUpperInvariant()) {
        return '@@' + $pascal
    }
    return $pascal
}

function Format-XSharpRecord {
    param($Dbf)
    $baseName = ConvertTo-XSharpIdentifier -RawName ([System.IO.Path]::GetFileNameWithoutExtension($Dbf.FilePath))
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("PUBLIC RECORD ${baseName}Row")
    foreach ($f in $Dbf.Fields) {
        if ($f.Name -eq '_NullFlags') { continue }
        $propName = ConvertTo-XSharpIdentifier -RawName $f.Name
        $xsType = switch ($f.Type) {
            'C' { 'STRING' }
            'V' { 'STRING' }
            'M' { 'STRING' }
            'I' { 'INT' }
            'Y' { 'DECIMAL' }
            'B' { 'REAL8' }
            'D' { 'DateOnly' }
            'T' { 'DateTime' }
            'L' { 'LOGIC' }
            'Q' { 'BYTE[]' }
            'W' { 'BYTE[]' }
            'G' { 'BYTE[]' }
            'N' { if ($f.Decimals -eq 0 -and $f.Length -le 9) { 'INT' } elseif ($f.Decimals -eq 0 -and $f.Length -le 18) { 'INT64' } else { 'DECIMAL' } }
            'F' { 'REAL8' }
            default { 'OBJECT' }
        }
        $nullSuffix = ''
        if ($f.IsNullable -and $xsType -ne 'BYTE[]') { $nullSuffix = '?' }
        $initVal = if ($xsType -eq 'STRING' -and -not $f.IsNullable) { ' := ""' } else { '' }
        [void]$sb.AppendLine("    PUBLIC PROPERTY $propName AS ${xsType}${nullSuffix} AUTO GET INIT$initVal // DBF: $($f.Name) $($f.Type)($($f.Length),$($f.Decimals))")
    }
    [void]$sb.AppendLine('END RECORD')
    return $sb.ToString()
}

function Format-SqlDdl {
    param($Dbf)
    $tblName = ([System.IO.Path]::GetFileNameWithoutExtension($Dbf.FilePath)) -replace '[^A-Za-z0-9_]', '_'
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("CREATE TABLE [$tblName] (")
    $cols = New-Object System.Collections.Generic.List[string]
    foreach ($f in $Dbf.Fields) {
        if ($f.Name -eq '_NullFlags') { continue }
        $sqlType = switch ($f.Type) {
            'C' { "NVARCHAR($($f.Length))" }
            'V' { "NVARCHAR($($f.Length))" }
            'M' { 'NVARCHAR(MAX)' }
            'I' { if ($f.IsAutoInc) { 'INT IDENTITY(1,1)' } else { 'INT' } }
            'Y' { 'DECIMAL(19, 4)' }
            'B' { 'FLOAT' }
            'D' { 'DATE' }
            'T' { 'DATETIME2' }
            'L' { 'BIT' }
            'Q' { "VARBINARY($($f.Length))" }
            'W' { 'VARBINARY(MAX)' }
            'G' { 'VARBINARY(MAX)' }
            'N' { if ($f.Decimals -eq 0 -and $f.Length -le 9) { 'INT' } else { "DECIMAL($($f.Length), $($f.Decimals))" } }
            'F' { 'FLOAT' }
            default { 'VARBINARY(MAX)' }
        }
        $nullSpec = if ($f.IsNullable) { 'NULL' } else { 'NOT NULL' }
        [void]$cols.Add("    [$($f.Name)] $sqlType $nullSpec")
    }
    [void]$sb.AppendLine(($cols.ToArray() -join (',' + [Environment]::NewLine)))
    [void]$sb.AppendLine(');')
    return $sb.ToString()
}

$ext = [System.IO.Path]::GetExtension($resolvedPath).ToLowerInvariant()
$dbfResult = $null
$memoResult = $null
$cdxResult = $null
$ntxResult = $null
$emittedSchema = ''

switch ($ext) {
    { $_ -eq '.dbf' -or $_ -eq '.dbc' } {
        $dbfResult = [XSharpSkill.DbfBinaryInspector]::ReadDbf($resolvedPath, $MaxScanRows, $SampleRows)

        $dir = [System.IO.Path]::GetDirectoryName($resolvedPath)
        $stem = [System.IO.Path]::GetFileNameWithoutExtension($resolvedPath)

        # Auto-detect adjacent memo file (.fpt / .dbt / .dct)
        foreach ($memoExt in @('.fpt', '.dbt', '.dct')) {
            $cand = Join-Path $dir ($stem + $memoExt)
            if (Test-Path -LiteralPath $cand -PathType Leaf) {
                $memoResult = [XSharpSkill.DbfBinaryInspector]::ReadMemo($cand)
                break
            }
        }

        # Auto-detect structural .cdx (or .dcx for .dbc)
        foreach ($idxExt in @('.cdx', '.dcx')) {
            $cand = Join-Path $dir ($stem + $idxExt)
            if (Test-Path -LiteralPath $cand -PathType Leaf) {
                $cdxResult = [XSharpSkill.DbfBinaryInspector]::ReadCdx($cand)
                break
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($resolvedIndexPath)) {
            $idxExt2 = [System.IO.Path]::GetExtension($resolvedIndexPath).ToLowerInvariant()
            if ($idxExt2 -eq '.ntx') {
                $ntxResult = [XSharpSkill.DbfBinaryInspector]::ReadNtx($resolvedIndexPath)
            } elseif ($idxExt2 -eq '.cdx' -or $idxExt2 -eq '.dcx') {
                $cdxResult = [XSharpSkill.DbfBinaryInspector]::ReadCdx($resolvedIndexPath)
            } else {
                throw "Unsupported -IndexPath extension '$idxExt2'. Expected .cdx or .ntx."
            }
        }

        if ($Emit -eq 'XSharpRecord') {
            $emittedSchema = Format-XSharpRecord -Dbf $dbfResult
        } elseif ($Emit -eq 'SqlDdl') {
            $emittedSchema = Format-SqlDdl -Dbf $dbfResult
        }
    }
    { $_ -eq '.cdx' -or $_ -eq '.dcx' } {
        $cdxResult = [XSharpSkill.DbfBinaryInspector]::ReadCdx($resolvedPath)
    }
    '.ntx' {
        $ntxResult = [XSharpSkill.DbfBinaryInspector]::ReadNtx($resolvedPath)
    }
    { $_ -eq '.fpt' -or $_ -eq '.dbt' -or $_ -eq '.dct' } {
        $memoResult = [XSharpSkill.DbfBinaryInspector]::ReadMemo($resolvedPath)
    }
    default {
        throw "Unsupported file extension '$ext'. Expected .dbf, .dbc, .cdx, .ntx, .fpt, or .dbt."
    }
}

$outputObj = [pscustomobject]@{
    Dbf           = $dbfResult
    Memo          = $memoResult
    Cdx           = $cdxResult
    Ntx           = $ntxResult
    EmittedSchema = $emittedSchema
}

if ($Json) {
    $outputObj | ConvertTo-Json -Depth 6
    exit 0
}

if ($null -ne $dbfResult) {
    Write-Output "=== DBF HEADER: $($dbfResult.FilePath) ==="
    Write-Output ("Format         : {0} ({1}) -> Recommended RDD: {2}" -f $dbfResult.FormatName, $dbfResult.SignatureHex, $dbfResult.RecommendedRdd)
    Write-Output ("CodePage (LDID): {0} -> {1} (OS CP: {2}, IsAnsi: {3})" -f $dbfResult.CodePageHex, $dbfResult.CodePageName, $dbfResult.OsCodePage, $dbfResult.IsAnsi)
    Write-Output ("Records        : {0} (HeaderLen: {1}, RecordLen: {2}, FileSize: {3} bytes)" -f $dbfResult.RecordCount, $dbfResult.HeaderLength, $dbfResult.RecordLength, $dbfResult.FileSize)
    Write-Output ("LastUpdate     : {0} | TableFlags: {1} | Encrypted: {2}" -f $dbfResult.LastUpdate, $dbfResult.TableFlagsText, $dbfResult.IsEncrypted)
    if (-not [string]::IsNullOrWhiteSpace($dbfResult.DbcBacklink)) {
        Write-Output ("DBC Backlink   : {0}" -f $dbfResult.DbcBacklink)
    }
    if ($dbfResult.SizeWarning) {
        Write-Output ("WARNING        : {0}" -f $dbfResult.SizeWarningMessage)
    }
    if ($dbfResult.ScannedRows -gt 0 -or $dbfResult.RecordCount -eq 0) {
        $scanNote = if ($dbfResult.ScannedAllRows) { 'all rows' } else { "first $($dbfResult.ScannedRows) rows" }
        Write-Output ("Row Scan ({0}): Active={1}, Deleted={2}" -f $scanNote, $dbfResult.ActiveRows, $dbfResult.DeletedRows)
    }
    Write-Output ''
    Write-Output ("--- FIELDS ({0}) ---" -f $dbfResult.Fields.Count)
    Write-Output ('{0,-3} {1,-12} {2,-4} {3,6} {4,4} {5,3}  {6}' -f '#', 'Name', 'Type', 'Offset', 'Len', 'Dec', 'Flags / Extra')
    foreach ($f in $dbfResult.Fields) {
        $extra = $f.FlagsText
        if ($f.IsAutoInc) { $extra = ($extra + " (Next=$($f.AutoIncNext), Step=$($f.AutoIncStep))").Trim() }
        if ($f.HasTag) { $extra = ($extra + ' [HasTag]').Trim() }
        Write-Output ('{0,-3} {1,-12} {2,-4} {3,6} {4,4} {5,3}  {6}' -f $f.Index, $f.Name, $f.Type, $f.Offset, $f.Length, $f.Decimals, $extra)
    }
    if ($dbfResult.SampleRecords.Count -gt 0) {
        Write-Output ''
        Write-Output ("--- SAMPLE ROWS ({0}) ---" -f $dbfResult.SampleRecords.Count)
        foreach ($row in $dbfResult.SampleRecords) {
            $pairs = foreach ($k in $row.Keys) { "{0}={1}" -f $k, $row[$k] }
            Write-Output ($pairs -join ' | ')
        }
    }
}

if ($null -ne $memoResult) {
    Write-Output ''
    Write-Output "=== MEMO HEADER: $($memoResult.FilePath) ==="
    Write-Output ("Type: {0} | BlockSize: {1} bytes | NextFreeBlock: {2} | FileSize: {3} bytes" -f $memoResult.MemoType, $memoResult.BlockSize, $memoResult.NextFreeBlock, $memoResult.FileSize)
}

if ($null -ne $cdxResult) {
    Write-Output ''
    Write-Output "=== CDX INDEX: $($cdxResult.FilePath) ==="
    Write-Output ("FileSize: {0} bytes | RootPageOffset: 0x{1:X} | Tags: {2}" -f $cdxResult.FileSize, $cdxResult.RootPageOffset, $cdxResult.TagCount)
    if (-not [string]::IsNullOrWhiteSpace($cdxResult.ParseWarning)) {
        Write-Output ("WARNING: {0}" -f $cdxResult.ParseWarning)
    }
    foreach ($t in $cdxResult.Tags) {
        Write-Output ("  Tag: {0,-12} KeyLen={1,-3} Desc={2,-5} Collation={3,-8} Options=[{4}]" -f $t.TagName, $t.KeyLength, $t.Descending, $t.VfpCollation, $t.OptionsText)
        Write-Output ("    KEY: {0}" -f $t.KeyExpression)
        if (-not [string]::IsNullOrWhiteSpace($t.ForExpression)) {
            Write-Output ("    FOR: {0}" -f $t.ForExpression)
        }
    }
}

if ($null -ne $ntxResult) {
    Write-Output ''
    Write-Output "=== NTX INDEX: $($ntxResult.FilePath) ==="
    Write-Output ("OrderName: {0} | Sig: {1} ({2}) | KeySize: {3} (Dec: {4}) | Unique: {5} | Desc: {6}" -f $ntxResult.OrderName, $ntxResult.SignatureHex, $ntxResult.SignatureFlags, $ntxResult.KeySize, $ntxResult.KeyDecimals, $ntxResult.Unique, $ntxResult.Descending)
    Write-Output ("  KEY: {0}" -f $ntxResult.KeyExpression)
    if (-not [string]::IsNullOrWhiteSpace($ntxResult.ForExpression)) {
        Write-Output ("  FOR: {0}" -f $ntxResult.ForExpression)
    }
}

if (-not [string]::IsNullOrWhiteSpace($emittedSchema)) {
    Write-Output ''
    Write-Output "=== GENERATED SCHEMA ($Emit) ==="
    Write-Output $emittedSchema
}
