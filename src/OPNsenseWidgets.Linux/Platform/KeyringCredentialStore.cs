using System.Diagnostics;
using System.Text.Json;
using Microsoft.Extensions.Logging;
using OPNsenseWidgets.Configuration;

namespace OPNsenseWidgets.Linux.Platform;

/// <summary>
/// Keeps the API key and secret in the desktop keyring through a command line tool (secret-tool on
/// Linux, security on macOS). The stored value is a small JSON object. Without a keyring it falls
/// back to ~/.opnsense-widgets/credentials.json, readable only by the user.
/// </summary>
public abstract class KeyringCredentialStore : ICredentialStore
{
    protected const string Label = "Widgets for OPNsense API key";
    private static readonly TimeSpan ToolTimeout = TimeSpan.FromSeconds(30);
    private static readonly TimeSpan MissRetry = TimeSpan.FromSeconds(15);

    private readonly string _fallbackPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".opnsense-widgets", "credentials.json");
    private readonly object _lock = new();

    // Lookups run on every widget update, so keep the last result instead of starting the tool each time.
    private (string ApiKey, string ApiSecret)? _cached;
    private DateTime _missAt = DateTime.MinValue;

    protected KeyringCredentialStore(ILogger logger) => Logger = logger;

    protected ILogger Logger { get; }

    /// <summary>The stored JSON, or null when there is none or the keyring is unavailable.</summary>
    protected abstract string? Lookup();

    /// <summary>Stores the JSON. False when the keyring is unavailable.</summary>
    protected abstract bool Store(string json);

    protected abstract void Clear();

    public (string ApiKey, string ApiSecret)? LoadCredentials()
    {
        lock (_lock)
        {
            if (_cached is not null)
                return _cached;
            if (DateTime.Now - _missAt < MissRetry)
                return null;

            var json = Lookup();
            if (json is null && File.Exists(_fallbackPath))
                json = File.ReadAllText(_fallbackPath);

            _cached = Parse(json);
            if (_cached is null)
                _missAt = DateTime.Now;
            return _cached;
        }
    }

    public void SaveCredentials(string apiKey, string apiSecret)
    {
        var json = JsonSerializer.Serialize(new StoredCredentials(apiKey, apiSecret));
        lock (_lock)
        {
            if (Store(json))
            {
                if (File.Exists(_fallbackPath))
                    File.Delete(_fallbackPath);
            }
            else
            {
                Logger.LogWarning("No keyring available; saving credentials to {Path} (mode 600)", _fallbackPath);
                WriteFallback(json);
            }

            _cached = (apiKey, apiSecret);
        }
    }

    public void DeleteCredentials()
    {
        lock (_lock)
        {
            Clear();
            if (File.Exists(_fallbackPath))
                File.Delete(_fallbackPath);
            _cached = null;
            _missAt = DateTime.MinValue;
        }
    }

    private void WriteFallback(string json)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(_fallbackPath)!);
        if (OperatingSystem.IsWindows())
        {
            File.WriteAllText(_fallbackPath, json); // local testing only
            return;
        }

        // Create with 600 before writing, so the secret is never readable by others.
        using (var stream = new FileStream(_fallbackPath, new FileStreamOptions
        {
            Mode = FileMode.Create,
            Access = FileAccess.Write,
            UnixCreateMode = UnixFileMode.UserRead | UnixFileMode.UserWrite
        }))
        using (var writer = new StreamWriter(stream))
        {
            writer.Write(json);
        }
        File.SetUnixFileMode(_fallbackPath, UnixFileMode.UserRead | UnixFileMode.UserWrite);
    }

    private static (string, string)? Parse(string? json)
    {
        if (string.IsNullOrWhiteSpace(json))
            return null;
        try
        {
            var stored = JsonSerializer.Deserialize<StoredCredentials>(json);
            return stored is { Key.Length: > 0, Secret.Length: > 0 } ? (stored.Key, stored.Secret) : null;
        }
        catch (JsonException)
        {
            return null;
        }
    }

    /// <summary>
    /// Runs a keyring tool. Returns its output (possibly empty) on success, null on any failure.
    /// <paramref name="quietExitCodes"/> are failures not worth a warning, such as "not found".
    /// </summary>
    protected string? RunTool(string fileName, string[] args, string? stdin, params int[] quietExitCodes)
    {
        try
        {
            var psi = new ProcessStartInfo(fileName)
            {
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false
            };
            foreach (var arg in args)
                psi.ArgumentList.Add(arg);

            using var process = Process.Start(psi);
            if (process is null)
                return null;

            if (stdin is not null)
                process.StandardInput.Write(stdin);
            process.StandardInput.Close();

            var output = process.StandardOutput.ReadToEndAsync();
            var error = process.StandardError.ReadToEndAsync();
            if (!process.WaitForExit(ToolTimeout))
            {
                process.Kill();
                Logger.LogWarning("{Tool} {Command} timed out (keyring locked?)", fileName, args[0]);
                return null;
            }

            if (process.ExitCode != 0)
            {
                var message = error.Result.Trim();
                if (message.Length > 0 && !quietExitCodes.Contains(process.ExitCode))
                    Logger.LogWarning("{Tool} {Command} failed: {Error}", fileName, args[0], message);
                return null;
            }

            return output.Result;
        }
        catch (System.ComponentModel.Win32Exception)
        {
            OnToolMissing();
            return null;
        }
    }

    protected virtual void OnToolMissing() { }

    private sealed record StoredCredentials(string Key, string Secret);
}
