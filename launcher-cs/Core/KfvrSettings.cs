using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace KfvrLauncher.Core
{
    public sealed class KfvrSettings
    {
        public string game_dir { get; set; } = "";
        public string start_mode { get; set; } = "menu";
        public string map { get; set; } = "KF-Offices";
        public int difficulty { get; set; } = 2;
        public string runtime { get; set; } = "Auto";
        public int scale { get; set; } = 100;
        public int cas_sharpness { get; set; } = 50;
        public int snap_degrees { get; set; } = 30;
        public int max_fps { get; set; } = 144;
        public bool physical_reloads { get; set; } = true;
        public bool smooth_turn { get; set; } = false;
        public bool left_handed { get; set; } = false;
        public bool seated_mode { get; set; } = false;
        public bool head_move { get; set; } = true;
        public bool full_body_ik { get; set; } = false;
        public bool holo_sights { get; set; } = false;
        public bool visor_hud { get; set; } = false;
        public bool single_round_reload { get; set; } = false;
        public bool dual_auto_reload { get; set; } = false;
        public bool scope_smoothing { get; set; } = true;
        public bool wheel_slow_mo { get; set; } = false;
        public bool hide_bile_blood { get; set; } = true;
        public bool visual_polish { get; set; } = true;
        public int vignette_level { get; set; } = 0;
        public bool cpu_fallback { get; set; } = false;
        public bool no_mirror { get; set; } = false;
        public bool desktop_mode { get; set; } = false;
        public string join_target { get; set; } = "";
        public string host_password { get; set; } = "";
        public int host_port { get; set; } = 7777;
        public bool prerelease { get; set; } = true;
        public bool auto_update_check { get; set; } = true;
        public bool auto_install_updates { get; set; } = false;
        public bool setup_completed { get; set; } = false;
        public string last_played_summary { get; set; } = "";
        public string umodel_path { get; set; } = "";

        private const string RigSection = "KFVRGameplay.KFVRWeaponRig";

        public static KfvrSettings Load(KfvrLayout layout)
        {
            layout.EnsureDirs();
            var s = new KfvrSettings();
            string path = Path.Combine(layout.DataDir, "settings.json");
            DateTime settingsMtime = DateTime.MinValue;
            if (File.Exists(path))
            {
                try
                {
                    settingsMtime = File.GetLastWriteTimeUtc(path);
                    string raw = File.ReadAllText(path, Encoding.UTF8);
                    var jss = new JavaScriptSerializer();
                    var map = jss.Deserialize<Dictionary<string, object>>(raw);
                    if (map != null) ApplyDictionary(s, map);
                }
                catch { }
            }

            // Sync back settings changed inside the 3D headset menu (profile\KFVRUser.ini) if newer.
            string userIni = Path.Combine(layout.ProfileDir, "KFVRUser.ini");
            if (File.Exists(userIni))
            {
                try
                {
                    DateTime iniMtime = File.GetLastWriteTimeUtc(userIni);
                    if (iniMtime > settingsMtime)
                    {
                        string txt = File.ReadAllText(userIni, Encoding.Default);
                        ReadBool(txt, "bCfgLeftHanded", v => s.left_handed = v);
                        ReadBool(txt, "bCfgSmoothTurn", v => s.smooth_turn = v);
                        ReadBool(txt, "bCfgSeatedMode", v => s.seated_mode = v);
                        ReadBool(txt, "bCfgHeadMove", v => s.head_move = v);
                        ReadBool(txt, "bCfgFullBodyIK", v => s.full_body_ik = v);
                        ReadBool(txt, "bCfgHoloSights", v => s.holo_sights = v);
                        ReadBool(txt, "bCfgVisorHUD", v => s.visor_hud = v);
                        ReadBool(txt, "bCfgSingleRoundReload", v => s.single_round_reload = v);
                        ReadBool(txt, "bCfgDualAutoReload", v => s.dual_auto_reload = v);
                        ReadBool(txt, "bCfgScopeSmoothing", v => s.scope_smoothing = v);
                        ReadBool(txt, "bCfgWheelSlowMo", v => s.wheel_slow_mo = v);
                        ReadBool(txt, "bCfgHideBileBlood", v => s.hide_bile_blood = v);
                        ReadBool(txt, "bCfgVisualPolish", v => s.visual_polish = v);
                        string vig = IniHelper.GetValue(txt, RigSection, "CfgVignetteLevel");
                        if (int.TryParse(vig, out int iv)) s.vignette_level = Math.Max(0, Math.Min(2, iv));
                        string snap = IniHelper.GetValue(txt, RigSection, "CfgSnapDegrees");
                        if (double.TryParse(snap, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out double dv))
                            s.snap_degrees = Math.Max(15, Math.Min(90, (int)Math.Round(dv)));
                    }
                }
                catch { }
            }

            if (string.IsNullOrWhiteSpace(s.game_dir) || !File.Exists(Path.Combine(s.game_dir, @"System\KillingFloor.exe")))
            {
                string detected = SteamLocator.FindKillingFloorInstall();
                if (!string.IsNullOrWhiteSpace(detected)) s.game_dir = detected;
            }

            return s;
        }

        private static void ReadBool(string txt, string key, Action<bool> setter)
        {
            string v = IniHelper.GetValue(txt, RigSection, key);
            if (v != null) setter(v.Equals("True", StringComparison.OrdinalIgnoreCase));
        }

        private static void ApplyDictionary(KfvrSettings s, Dictionary<string, object> d)
        {
            string Str(string k, string def) => d.TryGetValue(k, out object v) && v != null ? Convert.ToString(v) : def;
            int Int(string k, int def) => d.TryGetValue(k, out object v) && v != null && int.TryParse(Convert.ToString(v), out int r) ? r : def;
            bool Bool(string k, bool def)
            {
                if (!d.TryGetValue(k, out object v) || v == null) return def;
                if (v is bool b) return b;
                return bool.TryParse(Convert.ToString(v), out bool parsed) ? parsed : def;
            }

            s.game_dir             = Str("game_dir", s.game_dir);
            s.start_mode           = Str("start_mode", s.start_mode);
            s.map                  = Str("map", s.map);
            s.difficulty           = Int("difficulty", s.difficulty);
            s.runtime              = Str("runtime", s.runtime);
            s.scale                = Int("scale", s.scale);
            s.cas_sharpness        = Int("cas_sharpness", s.cas_sharpness);
            s.snap_degrees         = Int("snap_degrees", s.snap_degrees);
            s.max_fps              = Int("max_fps", s.max_fps);
            s.physical_reloads     = Bool("physical_reloads", s.physical_reloads);
            s.smooth_turn          = Bool("smooth_turn", s.smooth_turn);
            s.left_handed          = Bool("left_handed", s.left_handed);
            s.seated_mode          = Bool("seated_mode", s.seated_mode);
            s.head_move            = Bool("head_move", s.head_move);
            s.full_body_ik         = Bool("full_body_ik", s.full_body_ik);
            s.holo_sights          = Bool("holo_sights", s.holo_sights);
            s.visor_hud            = Bool("visor_hud", s.visor_hud);
            s.single_round_reload  = Bool("single_round_reload", s.single_round_reload);
            s.dual_auto_reload     = Bool("dual_auto_reload", s.dual_auto_reload);
            s.scope_smoothing      = Bool("scope_smoothing", s.scope_smoothing);
            s.wheel_slow_mo        = Bool("wheel_slow_mo", s.wheel_slow_mo);
            s.hide_bile_blood      = Bool("hide_bile_blood", s.hide_bile_blood);
            s.visual_polish        = Bool("visual_polish", s.visual_polish);
            s.vignette_level       = Int("vignette_level", s.vignette_level);
            s.cpu_fallback         = Bool("cpu_fallback", s.cpu_fallback);
            s.no_mirror            = Bool("no_mirror", s.no_mirror);
            s.desktop_mode         = Bool("desktop_mode", s.desktop_mode);
            s.join_target          = Str("join_target", s.join_target);
            s.host_password        = Str("host_password", s.host_password);
            s.host_port            = Int("host_port", s.host_port);
            s.prerelease           = Bool("prerelease", s.prerelease);
            s.auto_update_check    = Bool("auto_update_check", s.auto_update_check);
            s.auto_install_updates = Bool("auto_install_updates", s.auto_install_updates);
            s.setup_completed      = Bool("setup_completed", s.setup_completed);
            s.last_played_summary  = Str("last_played_summary", s.last_played_summary);
            s.umodel_path          = Str("umodel_path", s.umodel_path);
        }

        public void Save(KfvrLayout layout)
        {
            layout.EnsureDirs();
            string path = Path.Combine(layout.DataDir, "settings.json");
            string tmp = path + ".tmp";
            var jss = new JavaScriptSerializer();
            string json = PrettyPrintJson(jss.Serialize(this));
            File.WriteAllText(tmp, json, new UTF8Encoding(false));
            if (File.Exists(path)) File.Delete(path);
            File.Move(tmp, path);
        }

        private static string PrettyPrintJson(string json)
        {
            var sb = new StringBuilder(json.Length + 256);
            bool inString = false;
            int indent = 0;
            for (int i = 0; i < json.Length; i++)
            {
                char ch = json[i];
                if (ch == '"' && (i == 0 || json[i - 1] != '\\')) inString = !inString;
                if (!inString)
                {
                    if (ch == '{' || ch == '[')
                    {
                        sb.Append(ch).Append("\r\n").Append(new string(' ', ++indent * 2));
                        continue;
                    }
                    if (ch == '}' || ch == ']')
                    {
                        sb.Append("\r\n").Append(new string(' ', Math.Max(0, --indent) * 2)).Append(ch);
                        continue;
                    }
                    if (ch == ',')
                    {
                        sb.Append(",\r\n").Append(new string(' ', indent * 2));
                        continue;
                    }
                    if (ch == ':')
                    {
                        sb.Append(": ");
                        continue;
                    }
                }
                sb.Append(ch);
            }
            return sb.ToString();
        }

        public (string EngineIni, string UserIni) PrepareProfile(KfvrLayout layout, bool rebuildEngineIni = false)
        {
            layout.EnsureDirs();
            string kfGame = Path.GetFullPath(game_dir).TrimEnd('\\', '/');
            string engineIni = Path.Combine(layout.ProfileDir, "KFVR.ini");
            string userIni = Path.Combine(layout.ProfileDir, "KFVRUser.ini");
            string srcEngine = Path.Combine(kfGame, @"System\KillingFloor.ini");
            string srcUser = Path.Combine(kfGame, @"System\User.ini");
            if (!File.Exists(srcEngine) || !File.Exists(srcUser))
                throw new InvalidOperationException("Launch normal Killing Floor 1 once first so Steam generates KillingFloor.ini and User.ini.");

            string srcEngText = File.ReadAllText(srcEngine, Encoding.Default);
            string engText = (!rebuildEngineIni && File.Exists(engineIni))
                ? File.ReadAllText(engineIni, Encoding.Default)
                : srcEngText;
            // Carry over any custom map/texture/package Paths= added to KillingFloor.ini since KFVR.ini was created!
            engText = IniHelper.SyncMissingMultiValues(engText, srcEngText, "Core.System", "Paths");

            engText = IniHelper.SetValue(engText, "Engine.Engine", "RenderDevice", "D3D9Drv.D3D9RenderDevice");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "UseVSync", "False");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "MultiSamples", "0");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "Use16bit", "False");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "Use16bitTextures", "False");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "UseTripleBuffering", "False");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "ReduceMouseLag", "False");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "UsePrecaching", "False");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "UseCompressedLightmaps", "True");
            // Crisp stereo VR texture clarity: stock KF1 defaults to 1x anisotropy (muddy glancing floors/walls)
            // and -0.5 mip bias (severe stereo fence/brick shimmering). Force 16x AF + trilinear + neutral mip bias!
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "LevelOfAnisotropy", "16");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "UseTrilinear", "True");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "DefaultTexMipBias", "0.0");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "DetailTexMipBias", "0.0");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "DetailTextures", "True");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "HighDetailActors", "True");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "SuperHighDetailActors", "True");
            engText = IniHelper.SetValue(engText, "D3D9Drv.D3D9RenderDevice", "UseCubemaps", "True");
            engText = IniHelper.SetValue(engText, "Engine.GameEngine", "CacheSizeMegs", "32");
            engText = IniHelper.SetValue(engText, "Engine.LevelInfo", "MaxClientFrameRate", $"{Math.Max(60, Math.Min(240, max_fps))}.000000");
            engText = IniHelper.SetValue(engText, "WinDrv.WindowsClient", "StartupFullscreen", "False");

            if (desktop_mode)
            {
                Match vm = Regex.Match(engText, @"(?mi)^WindowedViewportX=(\d+)");
                if (vm.Success && int.TryParse(vm.Groups[1].Value, out int wx) && wx < 800)
                {
                    engText = IniHelper.SetValue(engText, "WinDrv.WindowsClient", "WindowedViewportX", "1280");
                    engText = IniHelper.SetValue(engText, "WinDrv.WindowsClient", "WindowedViewportY", "720");
                }
            }
            else
            {
                // Shrink unused hidden 32-bit desktop viewport to 640x360 so 32-bit VA stays spacious on big maps!
                engText = IniHelper.SetValue(engText, "WinDrv.WindowsClient", "WindowedViewportX", "640");
                engText = IniHelper.SetValue(engText, "WinDrv.WindowsClient", "WindowedViewportY", "360");
            }

            engText = IniHelper.SetValue(engText, "WinDrv.WindowsClient", "Bloom", "False");
            engText = IniHelper.SetValue(engText, "WinDrv.WindowsClient", "Coronas", "False");
            engText = IniHelper.SetValue(engText, "WinDrv.WindowsClient", "AnimMeshDynamicLOD", "0.0");
            engText = IniHelper.SetValue(engText, "WinDrv.WindowsClient", "DrawDistanceLOD", "1.0");
            engText = IniHelper.SetValue(engText, "SDLDrv.SDLClient", "Coronas", "False");
            if (host_port > 0)
            {
                int port = Math.Max(1024, Math.Min(65535, host_port));
                engText = IniHelper.SetValue(engText, "URL", "Port", port.ToString());
            }
            // Prevent legacy GameSpy UdpGamespyQuery PORTSWAP assertion crash when hosting on any UDP port,
            // and raise UE2 client download throughput so vanilla flatscreen friends grab KFVRNetCrossplay.u (~80 KB) in seconds!
            engText = IniHelper.SetValue(engText, "IpDrv.MasterServerUplink", "UplinkToGamespy", "False");
            engText = IniHelper.SetValue(engText, "IpDrv.UdpGamespyQuery", "bRestartServerOnPortSwap", "False");
            engText = IniHelper.SetValue(engText, "IpDrv.UdpGamespyQuery", "OldQueryPortNumber", "0");
            engText = IniHelper.SetValue(engText, "IpDrv.TcpNetDriver", "AllowDownloads", "True");
            engText = IniHelper.SetValue(engText, "IpDrv.TcpNetDriver", "MaxClientRate", "100000");
            engText = IniHelper.SetValue(engText, "IpDrv.TcpNetDriver", "MaxInternetClientRate", "50000");
            string usrText = File.Exists(userIni)
                ? File.ReadAllText(userIni, Encoding.Default)
                : File.ReadAllText(srcUser, Encoding.Default);

            // Respect saved in-VR proximity voice preferences (defaults: 3D Proximity ON, Open Mic VAD, 28m = 1400 UU).
            int voiceMode = 0, micMode = 0, voiceRadiusM = 28;
            if (int.TryParse(IniHelper.GetValue(usrText, RigSection, "CfgVoiceMode"), out int parsedVoiceMode)) voiceMode = Math.Max(0, Math.Min(2, parsedVoiceMode));
            if (int.TryParse(IniHelper.GetValue(usrText, RigSection, "CfgMicMode"), out int parsedMicMode)) micMode = Math.Max(0, Math.Min(2, parsedMicMode));
            if (int.TryParse(IniHelper.GetValue(usrText, RigSection, "CfgVoiceRadiusM"), out int parsedVoiceRadius) && parsedVoiceRadius >= 10 && parsedVoiceRadius <= 60) voiceRadiusM = parsedVoiceRadius;

            if (Regex.IsMatch(engText, @"(?mi)^SoundVolume=0(\.0+)?\r?$"))
            {
                engText = IniHelper.SetValue(engText, "ALAudio.ALAudioSubsystem", "SoundVolume", "0.800000");
                engText = IniHelper.SetValue(engText, "ALAudio.ALAudioSubsystem", "MusicVolume", "0.350000");
            }
            // Always enable true 3D spatial audio & ALAudio 3D proximity VoIP for VR (head pose fed via PlayerCalcView).
            engText = IniHelper.SetValue(engText, "ALAudio.ALAudioSubsystem", "Use3DSound", "True");
            engText = IniHelper.SetValue(engText, "ALAudio.ALAudioSubsystem", "UseVoIP", voiceMode != 2 ? "True" : "False");
            engText = IniHelper.SetValue(engText, "ALAudio.ALAudioSubsystem", "UseSpatializedVoice", voiceMode == 0 ? "True" : "False");
            engText = IniHelper.SetValue(engText, "ALAudio.ALAudioSubsystem", "SpatializedVoiceRadius", (voiceRadiusM * 50).ToString());
            engText = IniHelper.SetValue(engText, "ALAudio.ALAudioSubsystem", "UseVAD", micMode == 0 ? "True" : "False");
            engText = IniHelper.SetValue(engText, "ALAudio.ALAudioSubsystem", "EnhancedDenoiser", "True");
            engText = IniHelper.SetValue(engText, "Engine.VoiceChatReplicationInfo", "bEnableVoiceChat", "True");
            engText = IniHelper.SetValue(engText, "Engine.VoiceChatReplicationInfo", "bAllowLocalBroadcast", "True");
            File.WriteAllText(engineIni, engText, Encoding.Default);

            // One-time migration of custom holsters/favourites/height from legacy <GameDir>\System\KFVRUser.ini
            // (used by pre-v0.2.45 builds when KFVRWeaponRig was config(KFVRUser) instead of config(User)!).
            string legacySysIni = Path.Combine(kfGame, @"System\KFVRUser.ini");
            string migratedFlag = Path.Combine(layout.DataDir, "migrated_sys_kfvruser.flag");
            if (File.Exists(legacySysIni) && !File.Exists(migratedFlag))
            {
                try
                {
                    string legacyTxt = File.ReadAllText(legacySysIni, Encoding.Default);
                    var legacySec = IniHelper.ReadSection(legacyTxt, RigSection);
                    foreach (var kv in legacySec)
                    {
                        // Preserve custom rig holsters, favourites, height offset, and join address without overwriting launcher prefs!
                        if (kv.Key.StartsWith("CfgSlot", StringComparison.OrdinalIgnoreCase)
                            || kv.Key.StartsWith("CfgRadial", StringComparison.OrdinalIgnoreCase)
                            || kv.Key.StartsWith("CfgFav", StringComparison.OrdinalIgnoreCase)
                            || kv.Key.Equals("bCfgCustomHolsters", StringComparison.OrdinalIgnoreCase)
                            || kv.Key.Equals("bCfgCustomRadialRig", StringComparison.OrdinalIgnoreCase)
                            || kv.Key.Equals("CfgHeightOffsetM", StringComparison.OrdinalIgnoreCase)
                            || kv.Key.Equals("CfgRigSlotOpacity", StringComparison.OrdinalIgnoreCase))
                        {
                            if (IniHelper.GetValue(usrText, RigSection, kv.Key) == null)
                                usrText = IniHelper.SetValue(usrText, RigSection, kv.Key, kv.Value);
                        }
                    }
                    File.WriteAllText(migratedFlag, DateTime.UtcNow.ToString("o"));
                }
                catch { }
            }

            usrText = IniHelper.SetValue(usrText, "ROEngine.ROPlayer", "bUseBlurEffect", "False");
            usrText = IniHelper.SetValue(usrText, "Engine.PlayerController", "VoiceChatCodec", "CODEC_96WB");
            usrText = IniHelper.SetValue(usrText, "Engine.PlayerController", "VoiceChatLANCodec", "CODEC_96WB");
            usrText = IniHelper.SetValue(usrText, "Engine.PlayerController", "bEnableInitialChatRoom", "True");
            usrText = IniHelper.SetValue(usrText, "Engine.PlayerController", "AutoJoinMask", "7");
            usrText = IniHelper.SetValue(usrText, "KFMod.KFHumanPawn", "bUseBlurEffect", hide_bile_blood ? "False" : "True");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgLeftHanded", left_handed ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgSmoothTurn", smooth_turn ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "CfgSnapDegrees", $"{Math.Max(15, Math.Min(90, snap_degrees))}.000000");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgSeatedMode", seated_mode ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgHeadMove", head_move ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgFullBodyIK", full_body_ik ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgHoloSights", holo_sights ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgVisorHUD", visor_hud ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgSingleRoundReload", single_round_reload ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgDualAutoReload", dual_auto_reload ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgScopeSmoothing", scope_smoothing ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgWheelSlowMo", wheel_slow_mo ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgHideBileBlood", hide_bile_blood ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "bCfgVisualPolish", visual_polish ? "True" : "False");
            usrText = IniHelper.SetValue(usrText, RigSection, "CfgVignetteLevel", Math.Max(0, Math.Min(2, vignette_level)).ToString());
            File.WriteAllText(userIni, usrText, Encoding.Default);

            return (engineIni, userIni);
        }
    }
}
