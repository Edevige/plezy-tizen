using System;
using System.IO;
using System.Runtime.InteropServices;
using Tizen.Flutter.Embedding;

namespace Runner
{
    public class App : FlutterApplication
    {
        private const int RtldLazy = 0x00001;
        private const int RtldNoLoad = 0x00004;
        private const int RtldGlobal = 0x00100;

        [DllImport("libdl.so.2", EntryPoint = "dlopen", CharSet = CharSet.Ansi)]
        private static extern IntPtr DlOpen(string filename, int flags);

        [DllImport("libdl.so.2", EntryPoint = "dlsym", CharSet = CharSet.Ansi)]
        private static extern IntPtr DlSym(IntPtr handle, string symbol);

        private static bool TryPromote(string path, int flags)
        {
            DlOpen(path, flags);
            return DlSym(IntPtr.Zero, "ffi_initialize") != IntPtr.Zero;
        }

        // CoreCLR loads [DllImport("flutter_plugins.so")] with RTLD_LOCAL, while
        // video_player_videohole resolves ffi_* via DynamicLibrary.process()
        // (RTLD_DEFAULT). Promote the loaded handle to RTLD_GLOBAL so FFI
        // lookups hit the exact initialized plugin instance.
        private static void PromoteFlutterPluginsToGlobal()
        {
            try
            {
                if (DlSym(IntPtr.Zero, "ffi_initialize") != IntPtr.Zero)
                {
                    return;
                }

                try
                {
                    foreach (var line in File.ReadLines("/proc/self/maps"))
                    {
                        var trimmed = line.TrimEnd();
                        if (!trimmed.EndsWith("/libflutter_plugins.so", StringComparison.Ordinal))
                        {
                            continue;
                        }
                        var slashIndex = trimmed.IndexOf('/');
                        if (slashIndex >= 0 && TryPromote(trimmed.Substring(slashIndex), RtldLazy | RtldNoLoad | RtldGlobal))
                        {
                            return;
                        }
                    }
                }
                catch
                {
                    // Ignore /proc/self/maps access issues and fall back to resolved paths.
                }

                var libPath = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "lib", "libflutter_plugins.so"));
                if (File.Exists(libPath))
                {
                    if (TryPromote(libPath, RtldLazy | RtldNoLoad | RtldGlobal) ||
                        TryPromote(libPath, RtldLazy | RtldGlobal))
                    {
                        return;
                    }
                }

                if (TryPromote("libflutter_plugins.so", RtldLazy | RtldNoLoad | RtldGlobal))
                {
                    return;
                }
                TryPromote("libflutter_plugins.so", RtldLazy | RtldGlobal);
            }
            catch
            {
                // Best-effort promotion; never block app startup.
            }
        }

        protected override void OnCreate()
        {
            // Explicit TV defaults (must be set before base.OnCreate()).
            // Note: Do not call Tizen.TV.InputDevice / RegisterKey here; those
            // APIs do not exist in Tizen.NET. flutter-tizen/embedder's
            // FlutterTizenView automatically grabs all 28 XF86* TV remote keys
            // via ecore_wl2_window_keygrab_set and dispatches them to Flutter,
            // where Plezy maps them under lib/focus/.
            IsPointingDeviceSupport = true;
            IsFloatingMenuSupport = true;

            base.OnCreate();

            GeneratedPluginRegistrant.RegisterPlugins(this);
            PromoteFlutterPluginsToGlobal();
        }

        static void Main(string[] args)
        {
            var app = new App();
            app.Run(args);
        }
    }
}
