//---------------------------------------------------------------------------------------
//  FILE:    CoopRewardsRecapView.uc
//  PURPOSE: Guest: the game's rewards recap after the loot (CoopLootRecoveredView), read-only, with the host's
//           rewards. The game's screen submits "Mission Reward Recap Event Hook" frames (its narrative events) and its
//           Continue ends the post-mission sequence, whose "Clear Mission ID" frame also clears the recap. Here the
//           mission is the return's (CoopDebrief.ReturnHQ), the rewards and the news come from the newest Resistance HQ
//           since the return that holds them (RecapHQ), no event is submitted, and the Continue ends the sequence
//           without a frame (CoopDebrief.Finish).
//---------------------------------------------------------------------------------------
class CoopRewardsRecapView extends UIRewardsRecap;

// The host's game shows the recap after the loot (UIInventory_LootRecovered.CloseScreen, XComHQPresentationLayer
// .UIRewardsRecap): for a mission source that has one, once the tutorial's return to the Avenger is done, and not while
// the Blacksite's reveal is under way.
static function bool Follows(XComGameState_MissionSite MissionState)
{
	local string Why;

	if (MissionState == none)
	{
		Why = "the mission is not in the history";
	}
	else if (MissionState.GetMissionSource().bSkipRewardsRecap)
	{
		Why = "the mission source" @ MissionState.GetMissionSource().DataName @ "has none";
	}
	else if (!class'XComGameState_HeadquartersXCom'.static.IsObjectiveCompleted('T0_M8_ReturnToAvengerPt2'))
	{
		Why = "the tutorial's return to the Avenger is not done";
	}
	else if (class'XComGameState_HeadquartersXCom'.static.GetObjectiveStatus('T2_M1_L1_RevealBlacksiteObjective') == eObjectiveState_InProgress)
	{
		Why = "the Blacksite's reveal is under way";
	}
	if (Why != "")
	{
		`log("rewards recap: none after the loot:" @ Why,, 'CoopDebrief');
	}
	return Why == "";
}

simulated function BuildScreen()
{
	XComHQ = class'CoopDebrief'.static.ReturnHQ();
	super.BuildScreen();
	`log("rewards recap: up for mission" @ XComHQ.MissionRef.ObjectID $ ":" @ RecapText(self),, 'CoopDebrief');
}

// "rewards Supplies: 75 | Intel: 20; news ..." for the log: tests/test_debrief.py compares a guest's line with the
// host's (CoopExperiments.AfterAction)
static function string RecapText(UIRewardsRecap Recap)
{
	return "rewards" @ Joined(Recap.GetRewardStrings()) $ "; news" @ Joined(Recap.GetGlobalEffectsStrings());
}

// "Supplies: 75 | Intel: 20", the tags dropped
static function string Joined(array<string> Items)
{
	local string Out, Item;

	foreach Items(Item)
	{
		Out $= (Out == "" ? "" : " | ") $ class'CoopContentTests'.static.PlainText(Item);
	}
	return Out;
}

// the narrative events: the host's recap submits and plays them
function RewardRecapEvents()
{
}

function FactionRecapEvents()
{
}

simulated function array<String> GetRewardStrings()
{
	return RecapHQ().RecapRewardsStrings;
}

// UIRewardsRecap.GetGlobalEffectsStrings, from RecapHQ
simulated function array<String> GetGlobalEffectsStrings()
{
	local XComGameState_HeadquartersResistance ResHQ;
	local array<String> Effects;
	local string Effect;

	ResHQ = RecapHQ();
	foreach ResHQ.RecapGlobalEffectsGood(Effect)
	{
		Effects.AddItem(ColorString(Effect, eUIState_Good));
	}
	foreach ResHQ.RecapGlobalEffectsBad(Effect)
	{
		Effects.AddItem(ColorString(Effect, eUIState_Bad));
	}
	return Effects;
}

// The rewards recap of the return (ProcessMissionResults): the newest Resistance HQ since the return's strategy start
// that has one; the host's ExitPostMissionSequence clears it. The return's own when none has.
static function XComGameState_HeadquartersResistance RecapHQ()
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersResistance ResHQ;
	local int Start;

	History = `XCOMHISTORY;
	Start = History.FindStartStateIndex();
	ResHQ = XComGameState_HeadquartersResistance(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersResistance'));
	while (ResHQ.GetParentGameState().HistoryIndex > Start
		&& ResHQ.RecapRewardsStrings.Length + ResHQ.RecapGlobalEffectsGood.Length + ResHQ.RecapGlobalEffectsBad.Length == 0)
	{
		ResHQ = XComGameState_HeadquartersResistance(History.GetPreviousGameStateForObject(ResHQ));
	}
	return ResHQ;
}

simulated function OnContinue()
{
	CloseScreen();
	`log("rewards recap: closed by the player",, 'CoopDebrief');
	class'CoopDebrief'.static.Finish("rewards recap");
}
