//---------------------------------------------------------------------------------------
//  FILE:    CoopChl.uc
//  PURPOSE: The Community Highlander (CHL, the mod X2WOTCCommunityHighlander) that co-op needs: whether it runs, and
//           its version. The mod compiles against CHL's source (the submodule's pinned tag, VERSION.ps1), and co-op
//           needs that version or a later one (CoopRequirements refuses to host or join without it).
//           CHL's XComGame replaces the game's when CHL is on, and only then holds the class CHXComGameVersionTemplate,
//           whose defaults hold its version (CHL's documented check, feature ComponentVersions). Without CHL the mod's
//           package still loads: the class's import is missing and reads none, so this check runs and speaks.
//---------------------------------------------------------------------------------------
class CoopChl extends Object;

// The CHL version the mod compiles against (X2WOTCCommunityHighlander\VERSION.ps1; an offline test checks they match)
const MIN_MAJOR = 1;
const MIN_MINOR = 32;
const MIN_PATCH = 0;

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
