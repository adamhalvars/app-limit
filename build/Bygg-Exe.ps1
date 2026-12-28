<#
  Bygger dist\AppLimit-Setup.exe: en installerare som andra kan dubbelklicka på.

  .exe-filen innehåller AppLimit.ps1. När den startas (Windows frågar om
  administratörsbehörighet) packar den upp skriptet, kör installationen
  (adminlösenord, bakgrundstjänst, genvägar) och öppnar sedan AppLimit.
  Själva bakgrundstjänsten körs som förut av Windows egen powershell.exe.

  Byggs automatiskt av GitHub Actions (.github\workflows\release.yml) när en
  release publiceras. Det går också att bygga lokalt (ingen admin behövs):
      powershell -ExecutionPolicy Bypass -File .\build\Bygg-Exe.ps1

  Signera lokalt med ett kodsigneringscertifikat i certifikatarkivet:
      powershell -ExecutionPolicy Bypass -File .\build\Bygg-Exe.ps1 -Certifikat <tumavtryck>

  Utan signatur varnar Windows SmartScreen ("okänd utgivare"), och datorer med
  Smart App Control påslaget stoppar filen.
#>
param(
    [string]$Certifikat = '',                                  # tumavtryck på ett kodsigneringscertifikat (valfritt)
    [string]$Tidsstampel = 'http://timestamp.digicert.com'     # så att signaturen gäller även efter att certifikatet gått ut
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing, System.Windows.Forms

$rot    = Split-Path -Parent $PSScriptRoot
$skript = Join-Path $rot 'AppLimit.ps1'
$dist   = Join-Path $rot 'dist'
$ut     = Join-Path $dist 'AppLimit-Setup.exe'
$tmp    = Join-Path ([IO.Path]::GetTempPath()) ('AppLimit-bygge-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $dist, $tmp -Force | Out-Null

try {
    $text = [IO.File]::ReadAllText($skript, [Text.Encoding]::UTF8)

    # Versionen från skriptet, t.ex. '2.5' -> 2.5.0.0
    $m = [regex]::Match($text, "(?m)^\`$Version\s*=\s*'([0-9.]+)'")
    if (-not $m.Success) { throw 'Hittade ingen $Version i AppLimit.ps1.' }
    $delar = @($m.Groups[1].Value.Split('.') + @('0', '0', '0', '0'))[0..3]
    $version = ($delar | ForEach-Object { [int]$_ }) -join '.'

    # Ikonen ritas av AppLimit.ps1 själv (samma som genvägarna)
    $stil = [regex]::Match($text, '(?s)# -+ Stil \(fönstren\) och ikon.*?(?=\r?\n# -{10,} )')
    if (-not $stil.Success) { throw 'Hittade inte ikonkoden i AppLimit.ps1.' }
    Invoke-Expression $stil.Value
    $ikon = Join-Path $tmp 'AppLimit.ico'
    [IO.File]::WriteAllBytes($ikon, (Ikon-Bytes 'admin'))

    # Manifest: be om administratörsbehörighet direkt när filen startas
    $manifest = Join-Path $tmp 'app.manifest'
    [IO.File]::WriteAllText($manifest, @"
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <assemblyIdentity version="$version" name="AppLimit.Installation" type="win32"/>
  <description>AppLimit - installation</description>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v2">
    <security>
      <requestedPrivileges xmlns="urn:schemas-microsoft-com:asm.v3">
        <requestedExecutionLevel level="requireAdministrator" uiAccess="false"/>
      </requestedPrivileges>
    </security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application>
      <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/>
    </application>
  </compatibility>
</assembly>
"@, (New-Object Text.UTF8Encoding $false))

    # Skriptet läggs in i .exe-filen som base64 (UTF-8 med BOM, så att å, ä och ö läses rätt)
    $bytes = [Text.Encoding]::UTF8.GetPreamble() + [Text.Encoding]::UTF8.GetBytes($text.TrimStart([char]0xFEFF))
    $b64 = [Convert]::ToBase64String([byte[]]$bytes)

    $kallkod = @'
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("AppLimit - installation")]
[assembly: AssemblyDescription("Installerar AppLimit - familjens skärmtid")]
[assembly: AssemblyProduct("AppLimit")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Adam Halvars. MIT License.")]
[assembly: AssemblyVersion("__VERSION__")]
[assembly: AssemblyFileVersion("__VERSION__")]

public static class Installerare
{
    const string Skript = "__SKRIPT__";

    [STAThread]
    public static int Main(string[] args)
    {
        // För test: "--packa-upp <mapp>" skriver bara ut skriptet, utan att köra något
        if (args.Length == 2 && args[0] == "--packa-upp")
        {
            Directory.CreateDirectory(args[1]);
            File.WriteAllBytes(Path.Combine(args[1], "AppLimit.ps1"), Convert.FromBase64String(Skript));
            return 0;
        }

        string mapp = Path.Combine(Path.GetTempPath(), "AppLimit-installation-" + Guid.NewGuid().ToString("N").Substring(0, 8));
        try
        {
            Directory.CreateDirectory(mapp);
            string fil = Path.Combine(mapp, "AppLimit.ps1");
            File.WriteAllBytes(fil, Convert.FromBase64String(Skript));

            // Installationen: adminlösenord, bakgrundstjänst och genvägar (AppLimit.ps1 -Installera)
            string ps = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            ProcessStartInfo psi = new ProcessStartInfo(ps,
                "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + fil + "\" -Installera");
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            Process p = Process.Start(psi);
            p.WaitForExit();
            if (p.ExitCode != 0) return p.ExitCode;      // avbrutet eller misslyckat - skriptet har redan sagt varför

            // Öppna AppLimit via genvägen i Start-menyn (startas av Utforskaren, alltså som vanlig användare)
            string genvag = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms), "AppLimit.lnk");
            if (File.Exists(genvag)) Process.Start("explorer.exe", "\"" + genvag + "\"");
            return 0;
        }
        catch (Exception e)
        {
            MessageBox.Show("Installationen kunde inte starta:\r\n\r\n" + e.Message, "AppLimit", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        finally
        {
            try { Directory.Delete(mapp, true); } catch (Exception) { }
        }
    }
}
'@
    $kallkod = $kallkod.Replace('__VERSION__', $version).Replace('__SKRIPT__', $b64)

    if (Test-Path -LiteralPath $ut) { Remove-Item -LiteralPath $ut -Force }
    $prov = New-Object Microsoft.CSharp.CSharpCodeProvider
    $cp = New-Object System.CodeDom.Compiler.CompilerParameters
    $cp.GenerateExecutable = $true
    $cp.OutputAssembly = $ut
    [void]$cp.ReferencedAssemblies.Add('System.dll')
    [void]$cp.ReferencedAssemblies.Add('System.Windows.Forms.dll')
    $cp.CompilerOptions = "/target:winexe /optimize+ /win32icon:`"$ikon`" /win32manifest:`"$manifest`""
    $res = $prov.CompileAssemblyFromSource($cp, $kallkod)
    if ($res.Errors.HasErrors) {
        throw ('Kompileringen misslyckades:' + [Environment]::NewLine + (($res.Errors | Where-Object { -not $_.IsWarning } | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine))
    }

    if ($Certifikat) {
        $cert = Get-ChildItem -Path Cert:\CurrentUser\My, Cert:\LocalMachine\My -CodeSigningCert |
                Where-Object { $_.Thumbprint -eq $Certifikat.Replace(' ', '').ToUpper() } | Select-Object -First 1
        if (-not $cert) { throw "Hittade inget kodsigneringscertifikat med tumavtrycket $Certifikat." }
        $sig = Set-AuthenticodeSignature -FilePath $ut -Certificate $cert -TimestampServer $Tidsstampel -HashAlgorithm SHA256
        if ($sig.Status -ne 'Valid') { throw "Signeringen misslyckades: $($sig.StatusMessage)" }
        Write-Host "Signerad av: $($cert.Subject)"
    }

    $info = Get-Item -LiteralPath $ut
    Write-Host ("Klart: {0} ({1:N0} kB, version {2}){3}" -f $info.FullName, ($info.Length / 1KB), $version,
                $(if ($Certifikat) { '' } else { ' - osignerad' }))
    Write-Host ("SHA-256: {0}" -f (Get-FileHash -LiteralPath $ut -Algorithm SHA256).Hash)
    # Till GitHub Actions: versionen i skriptet (t.ex. för att jämföra med releasens tagg)
    if ($env:GITHUB_OUTPUT) { Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "version=$($m.Groups[1].Value)" }
}
finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
