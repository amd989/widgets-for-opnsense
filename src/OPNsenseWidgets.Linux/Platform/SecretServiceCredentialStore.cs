using Microsoft.Extensions.Logging;

namespace OPNsenseWidgets.Linux.Platform;

/// <summary>
/// Linux: the Secret Service API (KWallet on KDE, GNOME Keyring on GNOME), through the
/// <c>secret-tool</c> command from libsecret.
/// </summary>
public sealed class SecretServiceCredentialStore : KeyringCredentialStore
{
    private const string Tool = "secret-tool";
    private static readonly string[] Attributes = ["service", "opnsense-widgets", "account", "api"];

    public SecretServiceCredentialStore(ILogger<SecretServiceCredentialStore> logger) : base(logger) { }

    protected override string? Lookup() => RunTool(Tool, ["lookup", .. Attributes], stdin: null);

    protected override bool Store(string json) =>
        RunTool(Tool, ["store", "--label", Label, .. Attributes], stdin: json) is not null;

    protected override void Clear() => RunTool(Tool, ["clear", .. Attributes], stdin: null);

    protected override void OnToolMissing() =>
        Logger.LogWarning("secret-tool not found; install libsecret to keep credentials in the keyring");
}
