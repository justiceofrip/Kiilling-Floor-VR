using System;
using System.Collections.Generic;
using System.Text.RegularExpressions;

namespace KfvrLauncher.Core
{
    public static class IniHelper
    {
        public static string GetValue(string text, string section, string key)
        {
            if (string.IsNullOrEmpty(text)) return null;
            string secEsc = Regex.Escape(section);
            string keyEsc = Regex.Escape(key);
            Match secMatch = Regex.Match(text, $@"(?mi)^\[{secEsc}\][ \t]*\r?$");
            if (!secMatch.Success) return null;
            int bodyStart = secMatch.Index + secMatch.Length;
            Match nextSec = Regex.Match(text.Substring(bodyStart), @"(?m)^\[");
            int bodyEnd = nextSec.Success ? bodyStart + nextSec.Index : text.Length;
            string body = text.Substring(bodyStart, bodyEnd - bodyStart);
            Match m = Regex.Match(body, $@"(?mi)^{keyEsc}=([^\r\n]*)");
            return m.Success ? m.Groups[1].Value.Trim() : null;
        }

        public static string SetValue(string text, string section, string key, string value)
        {
            if (text == null) text = string.Empty;
            string nl = text.Contains("\r\n") ? "\r\n" : "\n";
            string secEsc = Regex.Escape(section);
            string keyEsc = Regex.Escape(key);
            Match secMatch = Regex.Match(text, $@"(?mi)^\[{secEsc}\][ \t]*\r?$");
            if (!secMatch.Success)
            {
                string prefix = (text.Length == 0 || text.EndsWith("\n")) ? string.Empty : nl;
                return text + prefix + $"[{section}]{nl}{key}={value}{nl}";
            }
            int bodyStart = secMatch.Index + secMatch.Length;
            Match nextSec = Regex.Match(text.Substring(bodyStart), @"(?m)^\[");
            int bodyEnd = nextSec.Success ? bodyStart + nextSec.Index : text.Length;
            string body = text.Substring(bodyStart, bodyEnd - bodyStart);
            Regex keyRx = new Regex($@"(?mi)^{keyEsc}=[^\r\n]*");
            string newBody;
            if (keyRx.IsMatch(body))
            {
                newBody = keyRx.Replace(body, $"{key}={value}", 1);
            }
            else
            {
                string trimmed = body.TrimStart('\r', '\n');
                newBody = $"{nl}{key}={value}{nl}{trimmed}";
            }
            return text.Substring(0, bodyStart) + newBody + text.Substring(bodyEnd);
        }

        public static Dictionary<string, string> ReadSection(string text, string section)
        {
            var dict = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            if (string.IsNullOrEmpty(text)) return dict;
            string secEsc = Regex.Escape(section);
            Match secMatch = Regex.Match(text, $@"(?mi)^\[{secEsc}\][ \t]*\r?$");
            if (!secMatch.Success) return dict;
            int bodyStart = secMatch.Index + secMatch.Length;
            Match nextSec = Regex.Match(text.Substring(bodyStart), @"(?m)^\[");
            int bodyEnd = nextSec.Success ? bodyStart + nextSec.Index : text.Length;
            string body = text.Substring(bodyStart, bodyEnd - bodyStart);
            foreach (string raw in body.Split(new[] { "\r\n", "\n" }, StringSplitOptions.RemoveEmptyEntries))
            {
                int eq = raw.IndexOf('=');
                if (eq > 0)
                {
                    string k = raw.Substring(0, eq).Trim();
                    string v = raw.Substring(eq + 1).Trim();
                    dict[k] = v;
                }
            }
            return dict;
        }

        // Append any missing multi-value keys (e.g. [Core.System] Paths=...) from srcText into dstText
        // so user-added custom map/mod search paths in KillingFloor.ini automatically carry over to KFVR.ini.
        public static string SyncMissingMultiValues(string dstText, string srcText, string section, string key)
        {
            if (string.IsNullOrEmpty(dstText) || string.IsNullOrEmpty(srcText)) return dstText;
            string nl = dstText.Contains("\r\n") ? "\r\n" : "\n";
            string secEsc = Regex.Escape(section);
            string keyEsc = Regex.Escape(key);

            List<string> ReadMulti(string txt)
            {
                var list = new List<string>();
                Match sm = Regex.Match(txt, $@"(?mi)^\[{secEsc}\][ \t]*\r?$");
                if (!sm.Success) return list;
                int bs = sm.Index + sm.Length;
                Match ns = Regex.Match(txt.Substring(bs), @"(?m)^\[");
                int be = ns.Success ? bs + ns.Index : txt.Length;
                string body = txt.Substring(bs, be - bs);
                foreach (Match m in Regex.Matches(body, $@"(?mi)^{keyEsc}=([^\r\n]+)"))
                {
                    string v = m.Groups[1].Value.Trim();
                    if (!string.IsNullOrEmpty(v)) list.Add(v);
                }
                return list;
            }

            var srcVals = ReadMulti(srcText);
            if (srcVals.Count == 0) return dstText;
            var dstVals = new HashSet<string>(ReadMulti(dstText), StringComparer.OrdinalIgnoreCase);
            var toAdd = new List<string>();
            foreach (string v in srcVals)
                if (dstVals.Add(v)) toAdd.Add($"{key}={v}");
            if (toAdd.Count == 0) return dstText;

            Match dstSec = Regex.Match(dstText, $@"(?mi)^\[{secEsc}\][ \t]*\r?$");
            if (!dstSec.Success) return dstText;
            int dStart = dstSec.Index + dstSec.Length;
            Match dNext = Regex.Match(dstText.Substring(dStart), @"(?m)^\[");
            int dEnd = dNext.Success ? dStart + dNext.Index : dstText.Length;
            string dBody = dstText.Substring(dStart, dEnd - dStart).TrimEnd('\r', '\n');
            string inserted = dBody + nl + string.Join(nl, toAdd) + nl + nl;
            return dstText.Substring(0, dStart) + inserted + dstText.Substring(dEnd);
        }
    }
}
