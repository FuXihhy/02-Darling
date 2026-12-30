using Microsoft.Win32;

namespace Darling;

internal static partial class Ui
{
    // Resolve once per launch, before creating any control or cached brush.
    // The isolated render tests can exercise both palettes on one machine.
    static class Appearance
    {
        public static readonly bool IsDark = Read();
        static bool Read()
        {
            var args = Environment.GetCommandLineArgs();
            if (args.Contains("--self-test")) return args.Contains("--dark");
            try
            {
                return Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                    "AppsUseLightTheme", 1) is 0;
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Security.SecurityException)
            {
                return false;
            }
        }
    }
    public static bool Dark => Appearance.IsDark;
    public static SolidColorBrush Tone(string light, string dark) => Brush(Dark ? dark : light);

    public static void RegisterAppearance(ResourceDictionary resources)
    {
        resources["Ui.Ink"] = Ink;
        resources["Ui.Paper"] = Paper;
        resources["Ui.Surface"] = Surface;
        resources["Ui.TitleBar"] = Tone("#F5F4F3", "#29262E");
        resources["Ui.TitleText"] = Tone("#424143", "#E2DFE7");
        resources["Ui.ButtonFace"] = Tone("#ECEBEA", "#403D45");
        resources["Ui.Rim"] = Tone("#25000000", "#31FFFFFF");
        resources["Ui.Divider"] = Tone("#21000000", "#29FFFFFF");
        resources["Ui.BoxBorder"] = Tone("#BBBABA", "#85818A");
        resources["Ui.DisabledTrack"] = Tone("#DAD9D8", "#545159");
        resources["Ui.EntryBorder"] = Tone("#DAD9D7", "#59565D");
        resources["Ui.Track"] = Tone("#E5E4E3", "#57545D");
        resources["Ui.ScrollThumb"] = Tone("#48736A6B", "#66DAD6DA");
        resources["Ui.Selected"] = Tone("#F8E6E7", "#522C38");
        resources["Ui.Field"] = Tone("#EDECEA", "#403D45");
        resources["Ui.DropDown"] = Tone("#FAFAF9", "#312F35");
        resources["Ui.Popup"] = Tone("#FBFAF9", "#312F35");
        resources["Ui.Tip"] = Tone("#FEFCFA", "#353239");
    }
}
