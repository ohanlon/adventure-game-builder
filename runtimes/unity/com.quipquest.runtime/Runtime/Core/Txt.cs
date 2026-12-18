// QuipQuest core (C#): text interpolation and layout (runtime spec section 10) with the built-in metric font.
using System;
using System.Collections.Generic;
using System.Text;

namespace QuipQuest
{
    public static class Txt
    {
        public const int Advance = 6;
        public const int LineH = 9;

        /// <summary>{var} interpolation; {{ and }} are literal braces; unknown names stay literal.</summary>
        public static string Interpolate(string s, Dictionary<string, object> vars)
        {
            var o = new StringBuilder();
            int i = 0, n = s.Length;
            while (i < n)
            {
                char c = s[i];
                if (c == '{')
                {
                    if (i + 1 < n && s[i + 1] == '{') { o.Append('{'); i += 2; continue; }
                    int j = s.IndexOf('}', i);
                    if (j != -1)
                    {
                        string name = s.Substring(i + 1, j - i - 1);
                        if (vars.TryGetValue(name, out var v))
                        {
                            o.Append(v is bool b ? (b ? "true" : "false") : Convert.ToString(v, System.Globalization.CultureInfo.InvariantCulture));
                            i = j + 1;
                            continue;
                        }
                    }
                }
                else if (c == '}' && i + 1 < n && s[i + 1] == '}') { o.Append('}'); i += 2; continue; }
                o.Append(c);
                i++;
            }
            return o.ToString();
        }

        /// <summary>Greedy wrap (spec 10.2); lengths are in code points.</summary>
        public static List<string> Wrap(string text, long maxWidth)
        {
            int maxChars = (int)Math.Max(1, maxWidth / Advance);
            var lines = new List<string>();
            foreach (var para in text.Split('\n'))
            {
                string cur = "";
                foreach (var word in para.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries))
                {
                    string w = word;
                    while (J.CodePoints(w) > maxChars)
                    {
                        if (cur != "") { lines.Add(cur); cur = ""; }
                        lines.Add(J.SubCp(w, 0, maxChars));
                        w = J.SubCp(w, maxChars);
                    }
                    if (cur == "") cur = w;
                    else if (J.CodePoints(cur) + 1 + J.CodePoints(w) <= maxChars) cur += " " + w;
                    else { lines.Add(cur); cur = w; }
                }
                lines.Add(cur);
            }
            return lines;
        }

        public static long[] BoxSize(List<string> lines)
        {
            long w = 0;
            foreach (var l in lines) w = Math.Max(w, J.CodePoints(l) * Advance);
            return new[] { w, lines.Count * (long)LineH };
        }
    }
}
