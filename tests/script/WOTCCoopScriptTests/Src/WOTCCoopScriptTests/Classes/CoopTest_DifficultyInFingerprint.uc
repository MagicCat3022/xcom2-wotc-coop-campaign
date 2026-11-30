// A difficulty change moves the campaign fingerprint: the frame the pause menu's Change Difficulty submits
// (UIShellDifficulty.OnDifficultyConfirm, Commander to Legend) changes the wide part. A guest that changes the
// difficulty without control keeps that frame on its own machine (CoopStrategyRuleset), and the next fingerprint
// comparison shows the difference.
// Break: CoopFingerprint.SettingsPart leaves out the difficulty level, or Parts leaves out SettingsPart.
class CoopTest_DifficultyInFingerprint extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CampaignSettings Settings;
	local string Before, After;

	Frame = NewFrame();
	Settings = XComGameState_CampaignSettings(Frame.CreateNewStateObject(class'XComGameState_CampaignSettings'));
	Settings.SetDifficulty(1, 25, 25, 33);
	Submit(Frame);
	Before = class'CoopFingerprint'.static.Wide();

	Frame = NewFrame();
	Settings = XComGameState_CampaignSettings(Frame.ModifyStateObject(class'XComGameState_CampaignSettings', Settings.ObjectID));
	Settings.SetDifficulty(2, 50, 50, 33, true);
	Submit(Frame);
	After = class'CoopFingerprint'.static.Wide();
	Expect(After != Before, "the fingerprint stayed" @ Before @ "when the difficulty went from 1 to 2");
}
