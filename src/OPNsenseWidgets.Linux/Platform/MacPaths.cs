using OPNsenseWidgets.Hosting;

namespace OPNsenseWidgets.Linux.Platform;

public sealed class MacPaths : IPlatformPaths
{
    public string DownloadsFolder { get; } =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
}
