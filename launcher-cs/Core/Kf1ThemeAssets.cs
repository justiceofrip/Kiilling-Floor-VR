using System;
using System.Collections.Generic;
using System.IO;
using System.Media;
using System.Text;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace KfvrLauncher.Core
{
    /// <summary>
    /// Pure-C# runtime extractor for Killing Floor 1 (UE2.5) stock UI textures (.utx)
    /// and menu audio (.uax) directly from the player's local Steam KillingFloor install.
    /// Zero Tripwire assets are bundled with KFVR; decoded UI textures & WAVs are cached
    /// locally under %LOCALAPPDATA%\KFVR\cache\kf1_ui_v1\ for instant startup (<15ms).
    /// </summary>
    public sealed class Kf1ThemeAssets
    {
        public bool LoadedFromGame { get; private set; }
        public string SourceGameDir { get; private set; } = "";

        // Hero & Backdrop art (KillingFloorHUD.utx + InterfaceArt2_tex.utx)
        public BitmapSource LogoBanner { get; private set; }        // KillingFloorHUD.KFStart (alpha-cropped)
        public BitmapSource BioCircle { get; private set; }         // KillingFloorHUD.Hud_Bio_Circle
        public BitmapSource HudBox { get; private set; }            // KillingFloorHUD.Hud_Box_128x64
        public BitmapSource MenuGrime { get; private set; }         // InterfaceArt2_tex.menu_grime (converted to alpha scratches)
        public List<BitmapSource> MenuBackdrops { get; } = new List<BitmapSource>(); // kf_menu, kf_menu_soldiers, kf_menu_scrake1, kf_menu_Patgun

        // Core Tripwire UI chrome (KF_InterfaceArt_tex.utx)
        public BitmapSource ThickBorder { get; private set; }
        public BitmapSource MedBorder { get; private set; }
        public BitmapSource ThinBorder { get; private set; }
        public BitmapSource ThinBorderSemi { get; private set; }
        public BitmapSource InnerBorder { get; private set; }
        public BitmapSource TabDark { get; private set; }
        public BitmapSource ButtonNormal { get; private set; }
        public BitmapSource ButtonHighlight { get; private set; }
        public BitmapSource ButtonPressed { get; private set; }
        public BitmapSource ButtonDisabled { get; private set; }
        public BitmapSource PrimaryNormal { get; private set; }
        public BitmapSource PrimaryHover { get; private set; }
        public BitmapSource PrimaryPressed { get; private set; }
        public BitmapSource CheckboxMark { get; private set; }
        public BitmapSource CheckboxMarkHighlight { get; private set; }
        public BitmapSource ProgressFill { get; private set; }
        public BitmapSource DownMark { get; private set; }

        // Optional KF1 menu sound effects (KF_MenuSnd.uax -> cached WAV bytes)
        private byte[] _sfxClick;
        private byte[] _sfxHover;
        private byte[] _sfxOpen;
        private DateTime _lastHoverUtc = DateTime.MinValue;
        public bool SfxEnabled { get; set; } = true;

        public void PlayClick()
        {
            if (!SfxEnabled || _sfxClick == null || _sfxClick.Length < 44) return;
            PlayWavBytes(_sfxClick);
        }

        public void PlayHover()
        {
            if (!SfxEnabled || _sfxHover == null || _sfxHover.Length < 44) return;
            var now = DateTime.UtcNow;
            if ((now - _lastHoverUtc).TotalMilliseconds < 70) return;
            _lastHoverUtc = now;
            PlayWavBytes(_sfxHover);
        }

        public void PlayOpen()
        {
            if (!SfxEnabled || _sfxOpen == null || _sfxOpen.Length < 44) return;
            PlayWavBytes(_sfxOpen);
        }

        private static void PlayWavBytes(byte[] wav)
        {
            try
            {
                // SoundPlayer streams must remain open during async Play; copying to a MemoryStream per play is tiny (~30 KB) and non-blocking.
                var ms = new MemoryStream(wav, writable: false);
                var sp = new SoundPlayer(ms);
                sp.Play();
            }
            catch { }
        }

        /// <summary>
        /// Loads cached or freshly extracted KF1 stock UI textures and menu sounds.
        /// Never throws — falls back gracefully if gameDir is missing or incomplete.
        /// </summary>
        public static Kf1ThemeAssets LoadForGame(KfvrLayout layout, string gameDir)
        {
            var assets = new Kf1ThemeAssets();
            if (string.IsNullOrWhiteSpace(gameDir) || !Directory.Exists(gameDir))
                return assets;

            string texDir = Path.Combine(gameDir, "Textures");
            string sndDir = Path.Combine(gameDir, "Sounds");
            string uiUtx  = Path.Combine(texDir, "KF_InterfaceArt_tex.utx");
            string hudUtx = Path.Combine(texDir, "KillingFloorHUD.utx");
            string art2Utx = Path.Combine(texDir, "InterfaceArt2_tex.utx");
            string sndUax = Path.Combine(sndDir, "KF_MenuSnd.uax");

            if (!File.Exists(uiUtx) && !File.Exists(hudUtx))
                return assets;

            string cacheDir = Path.Combine(layout?.DataDir ?? Path.GetTempPath(), "cache", "kf1_ui_v1");
            try { Directory.CreateDirectory(cacheDir); } catch { return assets; }

            // Extract any missing cached textures from KF_InterfaceArt_tex.utx
            if (File.Exists(uiUtx))
            {
                ExtractMissingTextures(uiUtx, cacheDir, new[]
                {
                    "Thick_border", "Med_border", "Thin_border", "Thin_border_SlightTransparent",
                    "Innerborder", "Tabdark", "Button", "button_Highlight", "button_pressed",
                    "button_Disabled", "Checkbox", "checkbox_highlight", "Progress", "DownMark"
                });
            }

            // Extract hero logo, bio emblem, and menu horror backdrops from KillingFloorHUD.utx
            if (File.Exists(hudUtx))
            {
                ExtractMissingTextures(hudUtx, cacheDir, new[]
                {
                    "KFStart", "Hud_Bio_Circle", "Hud_Box_128x64",
                    "kf_menu", "kf_menu_soldiers", "kf_menu_scrake1", "kf_menu_Patgun"
                }, cropAlphaNames: new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "KFStart" });
            }

            // Extract menu_grime from InterfaceArt2_tex.utx and turn parchment background into alpha scratch mask
            if (File.Exists(art2Utx))
            {
                ExtractMissingTextures(art2Utx, cacheDir, new[] { "menu_grime" },
                    grimeMaskNames: new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "menu_grime" });
            }

            // Extract real KF1 menu SFX WAVs from KF_MenuSnd.uax
            if (File.Exists(sndUax))
            {
                ExtractMissingSounds(sndUax, cacheDir, new[] { "msfxMouseClick", "msfxMouseOver", "OptionIn" });
            }

            assets.LogoBanner            = LoadPng(cacheDir, "KFStart");
            assets.BioCircle             = LoadPng(cacheDir, "Hud_Bio_Circle");
            assets.HudBox                = LoadPng(cacheDir, "Hud_Box_128x64");
            assets.MenuGrime             = LoadPng(cacheDir, "menu_grime");
            assets.ThickBorder           = LoadPng(cacheDir, "Thick_border");
            assets.MedBorder             = LoadPng(cacheDir, "Med_border");
            assets.ThinBorder            = LoadPng(cacheDir, "Thin_border");
            assets.ThinBorderSemi        = LoadPng(cacheDir, "Thin_border_SlightTransparent");
            assets.InnerBorder           = LoadPng(cacheDir, "Innerborder");
            assets.TabDark               = LoadPng(cacheDir, "Tabdark");
            assets.ButtonNormal          = LoadPng(cacheDir, "Button");
            assets.ButtonHighlight       = LoadPng(cacheDir, "button_Highlight");
            assets.ButtonPressed         = LoadPng(cacheDir, "button_pressed");
            assets.ButtonDisabled        = LoadPng(cacheDir, "button_Disabled");
            assets.PrimaryNormal         = BuildBloodTintedButton(assets.ButtonNormal, 0.72f, 0.11f, 0.10f);
            assets.PrimaryHover          = BuildBloodTintedButton(assets.ButtonHighlight ?? assets.ButtonNormal, 0.94f, 0.16f, 0.14f);
            assets.PrimaryPressed        = BuildBloodTintedButton(assets.ButtonPressed ?? assets.ButtonNormal, 0.52f, 0.08f, 0.08f);
            assets.CheckboxMark          = LoadPng(cacheDir, "Checkbox");
            assets.CheckboxMarkHighlight = LoadPng(cacheDir, "checkbox_highlight");
            assets.ProgressFill          = LoadPng(cacheDir, "Progress");
            assets.DownMark              = LoadPng(cacheDir, "DownMark");

            foreach (string bgName in new[] { "kf_menu_soldiers", "kf_menu", "kf_menu_scrake1", "kf_menu_Patgun" })
            {
                var bmp = LoadPng(cacheDir, bgName);
                if (bmp != null) assets.MenuBackdrops.Add(bmp);
            }

            assets._sfxClick = LoadBytes(cacheDir, "msfxMouseClick.wav");
            assets._sfxHover = LoadBytes(cacheDir, "msfxMouseOver.wav");
            assets._sfxOpen  = LoadBytes(cacheDir, "OptionIn.wav");

            assets.SourceGameDir = gameDir;
            assets.LoadedFromGame = (assets.LogoBanner != null || assets.ButtonNormal != null || assets.ThinBorder != null);
            return assets;
        }

        /// <summary>
        /// Injects live ImageBrush resources into the target ResourceDictionary (Application.Current.Resources)
        /// so MainWindow, SetupWizardWindow, and BuildAssetsWindow all render 1:1 Tripwire textures seamlessly.
        /// </summary>
        public void ApplyToResources(ResourceDictionary res)
        {
            if (res == null || !LoadedFromGame) return;

            SetStretchBrush(res, "KfThickBorderBrush", ThickBorder);
            SetStretchBrush(res, "KfMedBorderBrush", MedBorder);
            SetStretchBrush(res, "KfThinBorderBrush", ThinBorder);
            SetStretchBrush(res, "KfThinBorderSemiBrush", ThinBorderSemi ?? ThinBorder);
            SetStretchBrush(res, "KfInnerBorderBrush", InnerBorder);
            SetStretchBrush(res, "KfTabDarkBrush", TabDark);
            SetStretchBrush(res, "KfBtnNormalBrush", ButtonNormal);
            SetStretchBrush(res, "KfBtnHoverBrush", ButtonHighlight);
            SetStretchBrush(res, "KfBtnPressedBrush", ButtonPressed);
            SetStretchBrush(res, "KfBtnDisabledBrush", ButtonDisabled);
            SetStretchBrush(res, "KfProgressBrush", ProgressFill);
            SetStretchBrush(res, "KfHudBoxBrush", HudBox);

            // Raw BitmapSources for true pixel-sharp 9-slice rendering (KfNineSlice)
            SetImage(res, "KfThickBorderImage", ThickBorder);
            SetImage(res, "KfMedBorderImage", MedBorder);
            SetImage(res, "KfThinBorderImage", ThinBorder);
            SetImage(res, "KfThinBorderSemiImage", ThinBorderSemi ?? ThinBorder);
            SetImage(res, "KfInnerBorderImage", InnerBorder);
            SetImage(res, "KfBtnNormalImage", ButtonNormal);
            SetImage(res, "KfBtnHoverImage", ButtonHighlight);
            SetImage(res, "KfBtnPressedImage", ButtonPressed);
            SetImage(res, "KfBtnDisabledImage", ButtonDisabled);
            SetImage(res, "KfPrimaryNormalImage", PrimaryNormal);
            SetImage(res, "KfPrimaryHoverImage", PrimaryHover);
            SetImage(res, "KfPrimaryPressedImage", PrimaryPressed);

            if (CheckboxMark != null)
            {
                res["KfCheckboxMarkImage"] = CheckboxMark;
                res["KfRealCheckVis"] = Visibility.Visible;
                res["KfFallbackCheckVis"] = Visibility.Collapsed;
            }
            if (CheckboxMarkHighlight != null) res["KfCheckboxMarkHoverImage"] = CheckboxMarkHighlight;
            if (DownMark != null)
            {
                res["KfDownMarkImage"] = DownMark;
                res["KfRealArrowVis"] = Visibility.Visible;
                res["KfFallbackArrowVis"] = Visibility.Collapsed;
            }
            if (BioCircle != null)
            {
                res["KfBioCircleImage"] = BioCircle;
                res["KfRealBioVis"] = Visibility.Visible;
                res["KfFallbackBioVis"] = Visibility.Collapsed;
            }
            if (LogoBanner != null)
            {
                res["KfLogoBannerImage"] = LogoBanner;
                res["KfRealLogoVis"] = Visibility.Visible;
                res["KfFallbackLogoVis"] = Visibility.Collapsed;
            }

            if (MenuGrime != null)
            {
                var grimeBrush = new ImageBrush(MenuGrime)
                {
                    Stretch = Stretch.UniformToFill,
                    Opacity = 0.24
                };
                grimeBrush.Freeze();
                res["KfGrimeOverlayBrush"] = grimeBrush;
            }
        }

        private static void SetImage(ResourceDictionary res, string key, BitmapSource bmp)
        {
            if (bmp != null) res[key] = bmp;
        }

        private static BitmapSource BuildBloodTintedButton(BitmapSource src, float rMul, float gMul, float bMul)
        {
            if (src == null) return null;
            try
            {
                int w = src.PixelWidth, h = src.PixelHeight;
                var fmt = new FormatConvertedBitmap(src, PixelFormats.Bgra32, null, 0);
                byte[] px = new byte[w * h * 4];
                fmt.CopyPixels(px, w * 4, 0);
                for (int i = 0; i < px.Length; i += 4)
                {
                    // Preserve Tripwire's weathered bevel luminance & dark grunge borders while tinting to dried blood!
                    float lum = (px[i + 2] * 0.30f + px[i + 1] * 0.59f + px[i] * 0.11f);
                    px[i]     = (byte)Math.Max(0, Math.Min(255, (int)(lum * bMul)));
                    px[i + 1] = (byte)Math.Max(0, Math.Min(255, (int)(lum * gMul)));
                    px[i + 2] = (byte)Math.Max(0, Math.Min(255, (int)(lum * rMul)));
                }
                var wb = BitmapSource.Create(w, h, 96, 96, PixelFormats.Bgra32, null, px, w * 4);
                wb.Freeze();
                return wb;
            }
            catch { return null; }
        }

        private static void SetStretchBrush(ResourceDictionary res, string key, BitmapSource bmp)
        {
            if (bmp == null) return;
            var br = new ImageBrush(bmp) { Stretch = Stretch.Fill };
            RenderOptions.SetBitmapScalingMode(br, BitmapScalingMode.HighQuality);
            br.Freeze();
            res[key] = br;
        }

        private static BitmapSource LoadPng(string dir, string name)
        {
            string p = Path.Combine(dir, name + ".png");
            if (!File.Exists(p)) return null;
            try
            {
                var bmp = new BitmapImage();
                bmp.BeginInit();
                bmp.CacheOption = BitmapCacheOption.OnLoad;
                bmp.UriSource = new Uri(p, UriKind.Absolute);
                bmp.EndInit();
                bmp.Freeze();
                return bmp;
            }
            catch { return null; }
        }

        private static byte[] LoadBytes(string dir, string fileName)
        {
            string p = Path.Combine(dir, fileName);
            if (!File.Exists(p)) return null;
            try { return File.ReadAllBytes(p); } catch { return null; }
        }

        // ---- Pure-C# UE2.5 Package Reader (Seek-Only for fast partial reads on 33MB+ packages) ----

        private struct ExportEntry
        {
            public string ClassName;
            public string Name;
            public int SerialOffset;
            public int SerialSize;
        }

        private static bool ReadPackageDirectory(FileStream fs, out List<string> names, out List<ExportEntry> exports)
        {
            names = null;
            exports = null;
            if (fs.Length < 40) return false;

            byte[] hdr = new byte[40];
            fs.Position = 0;
            if (fs.Read(hdr, 0, 40) != 40) return false;
            uint sig = BitConverter.ToUInt32(hdr, 0);
            if (sig != 0x9E2A83C1u && sig != 0x9E2A83C2u) return false;

            uint ncnt = BitConverter.ToUInt32(hdr, 12);
            uint noff = BitConverter.ToUInt32(hdr, 16);
            uint ecnt = BitConverter.ToUInt32(hdr, 20);
            uint eoff = BitConverter.ToUInt32(hdr, 24);
            uint icnt = BitConverter.ToUInt32(hdr, 28);
            uint ioff = BitConverter.ToUInt32(hdr, 32);

            // Read only the metadata tables (name + import + export) without slurping huge mipmaps.
            var latin1 = Encoding.GetEncoding(28591);
            names = new List<string>((int)ncnt);
            using (var br = new BinaryReader(fs, latin1, leaveOpen: true))
            {
                fs.Position = noff;
                for (int i = 0; i < ncnt; i++)
                {
                    int ln = ReadCompact(br);
                    if (ln > 1)
                    {
                        byte[] sb = br.ReadBytes(ln);
                        names.Add(latin1.GetString(sb, 0, ln - 1));
                    }
                    else
                    {
                        if (ln > 0) br.ReadBytes(ln);
                        names.Add(string.Empty);
                    }
                    br.ReadUInt32(); // flags
                }

                var imports = new List<string>((int)icnt);
                fs.Position = ioff;
                for (int i = 0; i < icnt; i++)
                {
                    ReadCompact(br); // class pkg
                    ReadCompact(br); // class name
                    br.ReadInt32();  // outer
                    int nm = ReadCompact(br);
                    imports.Add(nm >= 0 && nm < names.Count ? names[nm] : "");
                }

                exports = new List<ExportEntry>((int)ecnt);
                fs.Position = eoff;
                for (int i = 0; i < ecnt; i++)
                {
                    int cls = ReadCompact(br);
                    ReadCompact(br); // super
                    br.ReadInt32();  // outer
                    int nm = ReadCompact(br);
                    br.ReadUInt32(); // flags
                    int ssz = ReadCompact(br);
                    int soff = ssz > 0 ? ReadCompact(br) : 0;
                    string clsName = cls < 0 && (-cls - 1) < imports.Count
                        ? imports[-cls - 1]
                        : (cls > 0 && cls < names.Count ? names[cls] : "Class");
                    exports.Add(new ExportEntry
                    {
                        ClassName = clsName,
                        Name = nm >= 0 && nm < names.Count ? names[nm] : "",
                        SerialOffset = soff,
                        SerialSize = ssz
                    });
                }
            }
            return true;
        }

        private static int ReadCompact(BinaryReader br)
        {
            byte b0 = br.ReadByte();
            bool neg = (b0 & 0x80) != 0;
            int val = b0 & 0x3F;
            if ((b0 & 0x40) != 0)
            {
                int shift = 6;
                while (true)
                {
                    byte b = br.ReadByte();
                    val |= (b & 0x7F) << shift;
                    if ((b & 0x80) == 0) break;
                    shift += 7;
                }
            }
            return neg ? -val : val;
        }

        private static void ExtractMissingTextures(
            string utxPath,
            string cacheDir,
            string[] wantedNames,
            HashSet<string> cropAlphaNames = null,
            HashSet<string> grimeMaskNames = null)
        {
            var missing = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (string wn in wantedNames)
            {
                string dst = Path.Combine(cacheDir, wn + ".png");
                if (!File.Exists(dst)) missing.Add(wn);
            }
            if (missing.Count == 0) return;

            try
            {
                using (var fs = new FileStream(utxPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                {
                    if (!ReadPackageDirectory(fs, out var names, out var exports)) return;

                    foreach (var exp in exports)
                    {
                        if (!exp.ClassName.Equals("Texture", StringComparison.OrdinalIgnoreCase)) continue;
                        if (!missing.Contains(exp.Name)) continue;
                        if (exp.SerialSize <= 16 || exp.SerialOffset <= 0 || exp.SerialOffset + exp.SerialSize > fs.Length) continue;

                        byte[] buf = new byte[exp.SerialSize];
                        fs.Position = exp.SerialOffset;
                        if (fs.Read(buf, 0, buf.Length) != buf.Length) continue;

                        if (!DecodeUe2Texture(buf, names, out int w, out int h, out byte[] bgra)) continue;

                        if (grimeMaskNames != null && grimeMaskNames.Contains(exp.Name))
                            ConvertGrimeToAlphaScratches(bgra, w, h);

                        if (cropAlphaNames != null && cropAlphaNames.Contains(exp.Name))
                            CropToAlphaBounds(ref bgra, ref w, ref h, padPx: 6);

                        SaveBgraPng(Path.Combine(cacheDir, exp.Name + ".png"), w, h, bgra);
                        missing.Remove(exp.Name);
                        if (missing.Count == 0) break;
                    }
                }
            }
            catch { }
        }

        private static void ExtractMissingSounds(string uaxPath, string cacheDir, string[] wantedNames)
        {
            var missing = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (string wn in wantedNames)
            {
                string dst = Path.Combine(cacheDir, wn + ".wav");
                if (!File.Exists(dst)) missing.Add(wn);
            }
            if (missing.Count == 0) return;

            try
            {
                using (var fs = new FileStream(uaxPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                {
                    if (!ReadPackageDirectory(fs, out var names, out var exports)) return;
                    foreach (var exp in exports)
                    {
                        if (!exp.ClassName.Equals("Sound", StringComparison.OrdinalIgnoreCase)) continue;
                        if (!missing.Contains(exp.Name)) continue;
                        if (exp.SerialSize <= 48 || exp.SerialOffset <= 0 || exp.SerialOffset + exp.SerialSize > fs.Length) continue;

                        byte[] buf = new byte[exp.SerialSize];
                        fs.Position = exp.SerialOffset;
                        if (fs.Read(buf, 0, buf.Length) != buf.Length) continue;

                        int riffIdx = FindRiffHeader(buf);
                        if (riffIdx < 0 || riffIdx + 12 > buf.Length) continue;
                        int riffSize = BitConverter.ToInt32(buf, riffIdx + 4);
                        int wavLen = Math.Min(buf.Length - riffIdx, riffSize + 8);
                        if (wavLen < 44) continue;

                        byte[] wav = new byte[wavLen];
                        Buffer.BlockCopy(buf, riffIdx, wav, 0, wavLen);
                        File.WriteAllBytes(Path.Combine(cacheDir, exp.Name + ".wav"), wav);
                        missing.Remove(exp.Name);
                        if (missing.Count == 0) break;
                    }
                }
            }
            catch { }
        }

        private static int FindRiffHeader(byte[] buf)
        {
            for (int i = 0; i <= buf.Length - 12; i++)
            {
                if (buf[i] == 'R' && buf[i + 1] == 'I' && buf[i + 2] == 'F' && buf[i + 3] == 'F' &&
                    buf[i + 8] == 'W' && buf[i + 9] == 'A' && buf[i + 10] == 'V' && buf[i + 11] == 'E')
                    return i;
            }
            return -1;
        }

        private static bool DecodeUe2Texture(byte[] buf, List<string> names, out int w, out int h, out byte[] bgra)
        {
            w = 0; h = 0; bgra = null;
            int pos = 0;
            int fmt = 0;

            while (pos < buf.Length)
            {
                int nid = UkxMeshReader.ReadCompact(buf, ref pos);
                if (nid < 0 || nid >= names.Count) return false;
                string nm = names[nid];
                if (nm == "None") break;

                byte info = buf[pos++];
                int ptype = info & 0x0F;
                int st = (info >> 4) & 0x07;
                bool arr = (info & 0x80) != 0;
                if (ptype == 10) UkxMeshReader.ReadCompact(buf, ref pos); // StructProperty

                int sz;
                switch (st)
                {
                    case 0: sz = 1; break;
                    case 1: sz = 2; break;
                    case 2: sz = 4; break;
                    case 3: sz = 12; break;
                    case 4: sz = 16; break;
                    case 5: sz = buf[pos++]; break;
                    case 6: sz = BitConverter.ToUInt16(buf, pos); pos += 2; break;
                    case 7: sz = (int)BitConverter.ToUInt32(buf, pos); pos += 4; break;
                    default: sz = 0; break;
                }
                if (arr && ptype != 3) UkxMeshReader.ReadCompact(buf, ref pos);
                if (ptype != 3)
                {
                    if (nm == "Format" && sz == 1) fmt = buf[pos];
                    else if (nm == "USize" && sz == 4) w = BitConverter.ToInt32(buf, pos);
                    else if (nm == "VSize" && sz == 4) h = BitConverter.ToInt32(buf, pos);
                    pos += sz;
                }
            }

            if (w <= 0 || h <= 0 || w > 4096 || h > 4096 || pos >= buf.Length) return false;
            int mipCount = UkxMeshReader.ReadCompact(buf, ref pos);
            if (mipCount <= 0 || pos + 6 > buf.Length) return false;

            pos += 4; // FMipmap TLazyArray skip offset
            int mipLen = UkxMeshReader.ReadCompact(buf, ref pos);
            if (mipLen <= 0 || pos + mipLen > buf.Length) return false;

            bgra = new byte[w * h * 4];
            if (fmt == 5) // TEXF_RGBA8 (stored BGRA in UE2)
            {
                if (mipLen < bgra.Length) return false;
                Buffer.BlockCopy(buf, pos, bgra, 0, bgra.Length);
                return true;
            }
            if (fmt == 3 || fmt == 7 || fmt == 8) // DXT1 / DXT3 / DXT5
            {
                DecodeDxt(buf, pos, mipLen, w, h, fmt, bgra);
                return true;
            }
            return false;
        }

        private static void DecodeDxt(byte[] src, int offset, int len, int w, int h, int fmt, byte[] bgra)
        {
            int bw = Math.Max(1, (w + 3) / 4);
            int bh = Math.Max(1, (h + 3) / 4);
            int p = offset;
            int end = offset + len;
            byte[] alphas = new byte[16];
            byte[] palA = new byte[8];
            byte[] cr = new byte[4], cg = new byte[4], cb = new byte[4], ca = new byte[4];

            for (int by = 0; by < bh; by++)
            {
                for (int bx = 0; bx < bw; bx++)
                {
                    if (fmt == 8) // DXT5 interpolated alpha
                    {
                        if (p + 16 > end) return;
                        byte a0 = src[p], a1 = src[p + 1];
                        ulong abits = 0;
                        for (int k = 0; k < 6; k++) abits |= ((ulong)src[p + 2 + k]) << (8 * k);
                        p += 8;

                        palA[0] = a0; palA[1] = a1;
                        if (a0 > a1)
                        {
                            for (int i = 0; i < 6; i++)
                                palA[2 + i] = (byte)(((6 - i) * a0 + (1 + i) * a1) / 7);
                        }
                        else
                        {
                            for (int i = 0; i < 4; i++)
                                palA[2 + i] = (byte)(((4 - i) * a0 + (1 + i) * a1) / 5);
                            palA[6] = 0; palA[7] = 255;
                        }
                        for (int i = 0; i < 16; i++)
                            alphas[i] = palA[(int)((abits >> (3 * i)) & 7UL)];
                    }
                    else if (fmt == 7) // DXT3 explicit 4-bit alpha
                    {
                        if (p + 16 > end) return;
                        for (int i = 0; i < 8; i++)
                        {
                            byte b = src[p + i];
                            alphas[i * 2]     = (byte)((b & 0x0F) * 17);
                            alphas[i * 2 + 1] = (byte)(((b >> 4) & 0x0F) * 17);
                        }
                        p += 8;
                    }
                    else
                    {
                        if (p + 8 > end) return;
                        for (int i = 0; i < 16; i++) alphas[i] = 255;
                    }

                    ushort c0 = (ushort)(src[p] | (src[p + 1] << 8));
                    ushort c1 = (ushort)(src[p + 2] | (src[p + 3] << 8));
                    uint cbits = BitConverter.ToUInt32(src, p + 4);
                    p += 8;

                    cr[0] = (byte)(((c0 >> 11) & 31) * 255 / 31);
                    cg[0] = (byte)(((c0 >> 5) & 63) * 255 / 63);
                    cb[0] = (byte)((c0 & 31) * 255 / 31);
                    ca[0] = 255;

                    cr[1] = (byte)(((c1 >> 11) & 31) * 255 / 31);
                    cg[1] = (byte)(((c1 >> 5) & 63) * 255 / 63);
                    cb[1] = (byte)((c1 & 31) * 255 / 31);
                    ca[1] = 255;

                    if (fmt == 3 && c0 <= c1)
                    {
                        cr[2] = (byte)((cr[0] + cr[1]) / 2);
                        cg[2] = (byte)((cg[0] + cg[1]) / 2);
                        cb[2] = (byte)((cb[0] + cb[1]) / 2);
                        ca[2] = 255;
                        cr[3] = cg[3] = cb[3] = ca[3] = 0;
                    }
                    else
                    {
                        cr[2] = (byte)((2 * cr[0] + cr[1]) / 3);
                        cg[2] = (byte)((2 * cg[0] + cg[1]) / 3);
                        cb[2] = (byte)((2 * cb[0] + cb[1]) / 3);
                        ca[2] = 255;
                        cr[3] = (byte)((cr[0] + 2 * cr[1]) / 3);
                        cg[3] = (byte)((cg[0] + 2 * cg[1]) / 3);
                        cb[3] = (byte)((cb[0] + 2 * cb[1]) / 3);
                        ca[3] = 255;
                    }

                    for (int i = 0; i < 16; i++)
                    {
                        int px = bx * 4 + (i & 3);
                        int py = by * 4 + (i >> 2);
                        if (px < w && py < h)
                        {
                            int ci = (int)((cbits >> (2 * i)) & 3U);
                            int dstIdx = (py * w + px) * 4;
                            bgra[dstIdx]     = cb[ci];
                            bgra[dstIdx + 1] = cg[ci];
                            bgra[dstIdx + 2] = cr[ci];
                            bgra[dstIdx + 3] = (fmt == 3) ? ca[ci] : alphas[i];
                        }
                    }
                }
            }
        }

        private static void ConvertGrimeToAlphaScratches(byte[] bgra, int w, int h)
        {
            // InterfaceArt2_tex.menu_grime is a DXT1 sepia/tan plate with dark film scratches used with STY_Modulated in UE2.
            // Convert contrast deviation from the flat tan base into alpha so it layers cleanly on dark WPF surfaces.
            for (int i = 0; i < bgra.Length; i += 4)
            {
                int b = bgra[i], g = bgra[i + 1], r = bgra[i + 2];
                int lum = (r * 77 + g * 150 + b * 29) >> 8;
                int dev = Math.Max(0, 145 - lum);
                int alpha = Math.Min(255, dev * 3);
                bgra[i]     = 148;
                bgra[i + 1] = 152;
                bgra[i + 2] = 160;
                bgra[i + 3] = (byte)alpha;
            }
        }

        private static void CropToAlphaBounds(ref byte[] bgra, ref int w, ref int h, int padPx)
        {
            int minX = w, minY = h, maxX = -1, maxY = -1;
            for (int y = 0; y < h; y++)
            {
                int row = y * w * 4;
                for (int x = 0; x < w; x++)
                {
                    if (bgra[row + x * 4 + 3] > 18)
                    {
                        if (x < minX) minX = x;
                        if (x > maxX) maxX = x;
                        if (y < minY) minY = y;
                        if (y > maxY) maxY = y;
                    }
                }
            }
            if (maxX <= minX || maxY <= minY) return;
            minX = Math.Max(0, minX - padPx);
            minY = Math.Max(0, minY - padPx);
            maxX = Math.Min(w - 1, maxX + padPx);
            maxY = Math.Min(h - 1, maxY + padPx);

            int nw = maxX - minX + 1;
            int nh = maxY - minY + 1;
            byte[] cropped = new byte[nw * nh * 4];
            for (int y = 0; y < nh; y++)
            {
                Buffer.BlockCopy(bgra, ((minY + y) * w + minX) * 4, cropped, y * nw * 4, nw * 4);
            }
            bgra = cropped;
            w = nw;
            h = nh;
        }

        private static void SaveBgraPng(string path, int w, int h, byte[] bgra)
        {
            var bmp = BitmapSource.Create(w, h, 96, 96, PixelFormats.Bgra32, null, bgra, w * 4);
            var enc = new PngBitmapEncoder();
            enc.Frames.Add(BitmapFrame.Create(bmp));
            string tmp = path + ".tmp";
            using (var fs = File.Create(tmp)) enc.Save(fs);
            if (File.Exists(path)) File.Delete(path);
            File.Move(tmp, path);
        }
    }
}
