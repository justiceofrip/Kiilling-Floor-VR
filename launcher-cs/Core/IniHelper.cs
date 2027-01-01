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
    }
}
