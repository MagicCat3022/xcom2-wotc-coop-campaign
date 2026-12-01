Param(
    [string] $srcDirectory, # the path that contains the mod's .XCOM_sln
    [string] $sdkPath,      # ...\XCOM 2 War of the Chosen SDK
    [string] $gamePath,     # ...\XCom2-WarOfTheChosen (use a TEST install)
    [string] $config,       # build configuration
    [string] $mod = "WOTCCoopCampaign",
    [string] $include = "", # a source folder of script packages the mod compiles against (X2ModBuildCommon IncludeSrc)
    [string] $buildId       # tools/build_id.ps1: the id the build writes into CoopBuildInfo.uc
)

$ScriptDirectory = Split-Path $MyInvocation.MyCommand.Path
$common = Join-Path -Path $ScriptDirectory "X2ModBuildCommon\build_common.ps1"
Write-Host "Sourcing $common"
. ($common)

$builder = [BuildProject]::new($mod, $srcDirectory, $sdkPath, $gamePath)
if ($include) { $builder.IncludeSrc($include) }

switch ($config)
{
    "debug" { $builder.EnableDebug() }
    "default" { }
    "" { ThrowFailure "Missing build configuration" }
    default { ThrowFailure "Unknown build configuration $config" }
}
if (-not $buildId) { ThrowFailure "Missing build id" }

# After X2ModBuildCommon copied the source, before it compiles: the build id goes into the copy of CoopBuildInfo.uc
# that the SDK compiles (Development\Src) and, in a build of the mod, into the copy the package ships (its Src).
$builder.AddPreMakeHook({
    $files = @("$sdkPath\Development\Src\WOTCCoopCampaign\Classes\CoopBuildInfo.uc")
    $shipped = "$sdkPath\XComGame\Mods\$mod\Src\WOTCCoopCampaign\Classes\CoopBuildInfo.uc"
    if (Test-Path $shipped) { $files += $shipped }
    $pattern = 'const BUILD_ID = "[^"]*";'
    foreach ($file in $files) {
        $text = [IO.File]::ReadAllText($file)
        if ([regex]::Matches($text, $pattern).Count -ne 1) { throw "no single BUILD_ID constant in $file" }
        [IO.File]::WriteAllText($file, [regex]::Replace($text, $pattern, "const BUILD_ID = `"$buildId`";"))
        Write-Host "Wrote build id $buildId into $file"
    }
}.GetNewClosure())

$builder.InvokeBuild()
