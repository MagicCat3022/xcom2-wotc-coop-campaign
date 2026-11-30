// Two copies of a campaign whose breakthrough tech picks differ have different fingerprints (CoopFingerprint). With no
// tech left to research, XComGameState_HeadquartersXCom.GetAvailableTechsForResearch flags the tech it picks as a
// breakthrough and sets it as XComHQ's CurrentBreakthroughTech.
// Break: CoopFingerprint.Parts leaves out the breakthrough part.
class CoopTest_BreakthroughInFingerprint extends CoopScriptTest;

function Run()
{
	local string FirstPicked, SecondPicked;

	FirstPicked = FingerprintWithPick(0);
	NewEngineState();
	SecondPicked = FingerprintWithPick(1);
	Expect(FirstPicked != SecondPicked, "the wide fingerprint stayed" @ FirstPicked @ "with the other tech picked");
}

// The wide fingerprint of a campaign with XComHQ and two breakthrough techs, Picked (0 or 1) the one picked
static function string FingerprintWithPick(int Picked)
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Tech Tech;
	local X2TechTemplate Template;
	local int i;

	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	for (i = 0; i < 2; i++)
	{
		Template = new class'X2TechTemplate';
		Template.SetTemplateName(name("CoopTestBreakthrough" $ i));
		Tech = XComGameState_Tech(Frame.CreateNewStateObject(class'XComGameState_Tech', Template));
		if (i == Picked)
		{
			Tech.bBreakthrough = true;
			XComHQ.CurrentBreakthroughTech = Tech.GetReference();
		}
	}
	Submit(Frame);
	return class'CoopFingerprint'.static.Wide();
}
