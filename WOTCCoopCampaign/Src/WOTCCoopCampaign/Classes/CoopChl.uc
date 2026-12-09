//---------------------------------------------------------------------------------------
//  FILE:    CoopChl.uc
//  PURPOSE: The Community Highlander (CHL, the mod X2WOTCCommunityHighlander) that co-op needs: whether it runs, and
//           its version. The mod compiles against CHL's source (the submodule's pinned tag, VERSION.ps1), and co-op
//           needs that version or a later one (CoopRequirements refuses to host or join without it).
//           CHL's XComGame replaces the game's when CHL is on, and only then holds the class CHXComGameVersionTemplate,
//           whose defaults hold its version (CHL's documented check, feature ComponentVersions). Without CHL the mod's
//           package still loads: the class's import is missing and reads none, so this check runs and speaks.
//           Also CHL's Alien Hunters component, the mod DLC2CommunityHighlander (Dlc2Missing): CHL needs it in a game
//           with that DLC. Co-op does not: the main menu warns once per game start (CoopRequirements.TellOnMenu), and
//           the machine still hosts and joins.
//---------------------------------------------------------------------------------------
class CoopChl extends Object config(CoopHarness);

// The CHL version the mod compiles against (X2WOTCCommunityHighlander\VERSION.ps1; an offline test checks they match)
const MIN_MAJOR = 1;
const MIN_MINOR = 32;
const MIN_PATCH = 0;

// The Workshop item of CHL's Alien Hunters component, "[WOTC] Alien Hunters Community Highlander"; its release asset is
// the same upload (coopkit/chl.py), and install.ps1 names the same item
const DLC2_WORKSHOP_ID = "2534737016";
const DLC2_TITLE = "Alien Hunters Community Highlander missing";

// Dlc2Missing's answer in this game start: 0 not asked yet, 1 no, 2 yes. A game loads its DLC and mods at its start, so
// one answer holds until it exits. Script tests set it. Config only so the default may be written.
var config int Dlc2Answer;

static function bool Present()
{
	return class'CHXComGameVersionTemplate' != none;
}

// The running CHL's version, "1.32.0"; "none" without CHL
static function string VersionText()
{
	if (!Present())
	{
		return "none";
	}
	return class'CHXComGameVersionTemplate'.default.MajorVersion $ "." $ class'CHXComGameVersionTemplate'.default.MinorVersion
		$ "." $ class'CHXComGameVersionTemplate'.default.PatchVersion;
}

// What stops co-op, as the player reads it; "" when the running CHL will do
static function string Problem()
{
	if (!Present())
	{
		return ProblemFor(false, 0, 0, 0);
	}
	return ProblemFor(true, class'CHXComGameVersionTemplate'.default.MajorVersion,
		class'CHXComGameVersionTemplate'.default.MinorVersion, class'CHXComGameVersionTemplate'.default.PatchVersion);
}

static function string ProblemFor(bool bPresent, int Major, int Minor, int Patch)
{
	if (!bPresent)
	{
		return "Co-op needs the mod X2WOTCCommunityHighlander. Subscribe to it on the Steam Workshop, turn it on in"
			@ "your mod launcher and restart the game.";
	}
	if (Major < MIN_MAJOR || (Major == MIN_MAJOR && (Minor < MIN_MINOR || (Minor == MIN_MINOR && Patch < MIN_PATCH))))
	{
		return "Co-op needs X2WOTCCommunityHighlander" @ MIN_MAJOR $ "." $ MIN_MINOR $ "." $ MIN_PATCH @ "or later, and this"
			@ "game runs" @ Major $ "." $ Minor $ "." $ Patch $ ". Update it on the Steam Workshop and restart the game.";
	}
	return "";
}

// Alien Hunters (the DLC DLC_2) is installed and its CHL component does not run. This is CHL's own check
// (X2WOTCCH_Components.GetComponentInfo, X2WOTCCH_UIScreenListener_Shell_DLCIntro): DLC_2 is among the installed
// DLC, and the component's class DLC_2.CHDLC2Version is missing. The class is looked up by name, since an import of it
// would tie the mod's package to the component. Asked on the main menu, where CHL calls GetInstalledDLCNames at every
// start; the mod's one call of it on the Avenger crashed the game (CoopModCheck.LogLocal).
static function bool Dlc2Missing()
{
	local array<string> DLCs;

	if (default.Dlc2Answer == 0)
	{
		DLCs = class'Helpers'.static.GetInstalledDLCNames();
		if (DLCs.Find("DLC_2") == INDEX_NONE)
		{
			default.Dlc2Answer = 1;
			`log("Alien Hunters is not installed: its Community Highlander is not needed",, 'CoopChl');
		}
		else if (DynamicLoadObject("DLC_2.CHDLC2Version", class'Class', true) != none)
		{
			default.Dlc2Answer = 1;
			`log("Alien Hunters runs with its Community Highlander (DLC_2.CHDLC2Version)",, 'CoopChl');
		}
		else
		{
			default.Dlc2Answer = 2;
			`log("Alien Hunters runs without its Community Highlander: DLC_2 is installed and DLC_2.CHDLC2Version is not loaded",, 'CoopChl');
		}
	}
	return default.Dlc2Answer == 2;
}

// The main menu's warning when Dlc2Missing, as the player reads it; "" otherwise
static function string Dlc2Warning()
{
	if (!Dlc2Missing())
	{
		return "";
	}
	return "Alien Hunters is installed, and its Community Highlander is not running. Subscribe to \"[WOTC] Alien Hunters"
		@ "Community Highlander\" on the Steam Workshop (item" @ DLC2_WORKSHOP_ID $ "), turn it on in your mod launcher"
		@ "and restart the game. X2WOTCCommunityHighlander needs it with Alien Hunters. Co-op still hosts and joins"
		@ "without it, as long as every player has the same mods.";
}
