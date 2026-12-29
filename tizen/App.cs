using Tizen.Flutter.Embedding;

namespace Runner
{
    public class App : FlutterApplication
    {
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
        }

        static void Main(string[] args)
        {
            var app = new App();
            app.Run(args);
        }
    }
}
