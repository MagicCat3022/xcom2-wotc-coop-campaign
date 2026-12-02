// A guest's mission summary lists the rewards recap of the return (XComGameState_HeadquartersResistance's recap
// strings, set by ProcessMissionResults after the strategy start), also after the host's recap screen closed:
// ExitPostMissionSequence clears them. Runs with the game's templates (CoopTemplateTests).
// Break: CoopDebrief.ReadRecap reads the current Resistance HQ (no rewards).
class CoopTest_DebriefRewards extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersResistance ResHQ;
	local int StrategyStart;

	// Template tests run before the editor has a world (CoopTemplateTests).
	StartInPlay(class'XComGameState_HeadquartersXCom');
	StartInPlay(class'XComGameState_HeadquartersResistance');
	Frame = NewFrame();
	Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom');
	ResHQ = XComGameState_HeadquartersResistance(Frame.CreateNewStateObject(class'XComGameState_HeadquartersResistance'));
	Submit(Frame);
	StrategyStart = LastFrame();

	Frame = NewFrame();
	ResHQ = XComGameState_HeadquartersResistance(Frame.ModifyStateObject(class'XComGameState_HeadquartersResistance', ResHQ.ObjectID));
	ResHQ.RecapRewardsStrings.AddItem("Supplies +50");
	ResHQ.RecapGlobalEffectsGood.AddItem("Contact made");
	ResHQ.RecapGlobalEffectsBad.AddItem("Avatar Project +1");
	Submit(Frame);
	Frame = NewFrame();
	ResHQ = XComGameState_HeadquartersResistance(Frame.ModifyStateObject(class'XComGameState_HeadquartersResistance', ResHQ.ObjectID));
	ResHQ.RecapRewardsStrings.Length = 0;
	ResHQ.RecapGlobalEffectsGood.Length = 0;
	ResHQ.RecapGlobalEffectsBad.Length = 0;
	Submit(Frame);

	class'CoopDebrief'.static.ReadFrom(StrategyStart, -1);
	ExpectStr("the rewards", class'CoopDebrief'.static.JoinList(class'CoopDebrief'.default.Rewards, " | "), "Supplies +50");
	ExpectStr("the good news", class'CoopDebrief'.static.JoinList(class'CoopDebrief'.default.GoodNews, " | "), "Contact made");
	ExpectStr("the bad news", class'CoopDebrief'.static.JoinList(class'CoopDebrief'.default.BadNews, " | "), "Avatar Project +1");
}
