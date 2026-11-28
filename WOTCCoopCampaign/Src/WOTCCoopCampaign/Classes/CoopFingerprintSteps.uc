//---------------------------------------------------------------------------------------
//  FILE:    CoopFingerprintSteps.uc
//  PURPOSE: Harness command @deepfp: the campaign fingerprint (CoopSession.Fingerprint), then each wide part's
//           hash and the values it covers, one line per object (CoopFingerprint), so two copies' logs show
//           which object differs. Result lines use the 'CoopFingerprint' tag.
//---------------------------------------------------------------------------------------
class CoopFingerprintSteps extends Object;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local CoopFingerprint Fp;

	if (!(Cmd ~= "deepfp"))
	{
		return false;
	}
	`log("deepfp fp=" $ class'CoopSession'.static.Fingerprint(),, 'CoopFingerprint');
	Fp = new class'CoopFingerprint';
	Fp.bDetail = true;
	LogPart(Fp, "ahq", Fp.AlienPart());
	LogPart(Fp, "ch", Fp.ChosenPart());
	LogPart(Fp, "res", Fp.ResistancePart());
	LogPart(Fp, "ca", Fp.CovertPart());
	LogPart(Fp, "ms", Fp.MissionPart());
	LogPart(Fp, "obj", Fp.ObjectivePart());
	LogPart(Fp, "bm", Fp.BlackMarketPart());
	LogPart(Fp, "sol", Fp.SoldierPart());
	return true;
}

// Hash: the part's hash; its function has just filled Fp.Lines
static function LogPart(CoopFingerprint Fp, string Part, int Hash)
{
	local string Line;

	`log("deepfp " $ Part $ ":" $ ToHex(Hash) @ "objects=" $ Fp.Lines.Length,, 'CoopFingerprint');
	foreach Fp.Lines(Line)
	{
		`log("deepfp " $ Part @ Line,, 'CoopFingerprint');
	}
}
