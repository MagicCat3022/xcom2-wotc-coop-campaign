//---------------------------------------------------------------------------------------
//  FILE:    CoopFingerprintSteps.uc
//  PURPOSE: Harness command @deepfp: the campaign fingerprint (CoopSession.Fingerprint), then each wide part's
//           hash and the values it covers, one line per object (CoopFingerprint), so two copies' logs show
//           which object differs. @fpcost N computes the wide parts N times and logs the time they took
//           (CoopSession.SweepInPlace computes them once per batch sent). @breaksync puts this copy out of sync
//           (tests/test_resync.py). Result lines use the 'CoopFingerprint' tag.
//---------------------------------------------------------------------------------------
class CoopFingerprintSteps extends Object;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	if (Cmd ~= "deepfp")
	{
		LogDeep();
	}
	else if (Left(Cmd, 7) ~= "fpcost ")
	{
		LogCost(int(Mid(Cmd, 7)));
	}
	else if (Cmd ~= "breaksync")
	{
		BreakSync();
	}
	else
	{
		return false;
	}
	return true;
}

static function LogDeep()
{
	local CoopFingerprint Fp;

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
	LogPart(Fp, "bt", Fp.BreakthroughPart());
	LogPart(Fp, "set", Fp.SettingsPart());
}

// "fpcost passes=N objects=N totalms=N frames=N"; the clock counts whole milliseconds
static function LogCost(int Passes)
{
	local CoopFingerprint Fp;
	local int i, Start;

	Start = NowMs();
	for (i = 0; i < Passes; i++)
	{
		Fp = new class'CoopFingerprint';
		Fp.Parts();
	}
	`log("fpcost passes=" $ Passes @ "objects=" $ Fp.ObjectIDs.Length @ "totalms=" $ (NowMs() - Start)
		@ "frames=" $ `XCOMHISTORY.GetNumGameStates(),, 'CoopFingerprint');
}

// milliseconds since midnight, by the system clock
static function int NowMs()
{
	local int Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec;

	`XENGINE.GetSystemTime(Year, Month, DayOfWeek, Day, Hour, Min, Sec, MSec);
	return ((Hour * 60 + Min) * 60 + Sec) * 1000 + MSec;
}

// The class of write the base game makes outside frames (CoopSession.SweepInPlace): the first objective not started
// is completed on the version the history holds, with no frame. Only this copy's fingerprint moves; nothing sends the
// change, since only the baton holder sweeps for such writes.
static function BreakSync()
{
	local XComGameState_Objective Objective;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Objective', Objective)
	{
		if (Objective.ObjState == eObjectiveState_NotStarted)
		{
			Objective.ObjState = eObjectiveState_Completed;
			`log("breaksync objective=" $ Objective.GetMyTemplateName() @ "id=" $ Objective.ObjectID @ "fp="
				$ class'CoopSession'.static.Fingerprint(),, 'CoopFingerprint');
			return;
		}
	}
	`log("breaksync: no objective left to complete",, 'CoopFingerprint');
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
