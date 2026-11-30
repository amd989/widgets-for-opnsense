using System.Text;
using Microsoft.Extensions.Logging;

namespace OPNsenseWidgets.Linux.Platform;

/// <summary>
/// macOS: a generic password in the login keychain, through /usr/bin/security.
/// Going through the system tool keeps the item's access list on Apple's signed binary, so a
/// rebuilt daemon (new ad-hoc signature) reads it without a keychain prompt. The secret is passed
/// on stdin (security -i), never on the command line where other processes could see it; it is
/// stored base64 encoded so it needs no quoting there.
/// </summary>
public sealed class KeychainCredentialStore : KeyringCredentialStore
{
    private const string Tool = "/usr/bin/security";
    // The sandboxed App Store build passes its own, apart from a build from source on the same Mac.
    private static readonly string Service =
        Environment.GetEnvironmentVariable("OPNSENSE_WIDGETS_KEYCHAIN_SERVICE") is { Length: > 0 } name
            ? name : "opnsense-widgets";
    private const string Account = "api";
    private const int NotFound = 44; // errSecItemNotFound, as security's exit code

    public KeychainCredentialStore(ILogger<KeychainCredentialStore> logger) : base(logger) { }

    protected override string? Lookup()
    {
        var output = RunTool(Tool, ["find-generic-password", "-s", Service, "-a", Account, "-w"], stdin: null, NotFound);
        if (string.IsNullOrWhiteSpace(output))
            return null;
        try
        {
            return Encoding.UTF8.GetString(Convert.FromBase64String(output.Trim()));
        }
        catch (FormatException)
        {
            return null;
        }
    }

    protected override bool Store(string json)
    {
        var value = Convert.ToBase64String(Encoding.UTF8.GetBytes(json));
        var command = $"add-generic-password -U -s {Service} -a {Account} -l \"{Label}\" -w \"{value}\"\n";
        return RunTool(Tool, ["-i"], stdin: command) is not null;
    }

    protected override void Clear() =>
        RunTool(Tool, ["delete-generic-password", "-s", Service, "-a", Account], stdin: null, NotFound);
}
