Param(
    [string] $srcDirectory, # the path that contains the mod's .XCOM_sln
    [string] $sdkPath,      # ...\XCOM 2 War of the Chosen SDK
    [string] $gamePath,     # ...\XCom2-WarOfTheChosen (use a TEST install)
    [string] $config,       # build configuration
    [string] $mod = "WOTCCoopCampaign",
    [string] $include = ""  # a source folder of script packages the mod compiles against (X2ModBuildCommon IncludeSrc)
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

$builder.InvokeBuild()
