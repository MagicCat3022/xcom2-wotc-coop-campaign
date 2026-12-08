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

// The host's game opens the recap after the loot (UIInventory_LootRecovered.CloseScreen) unless the mission source has
// none or the tutorial's return to the Avenger is not done. On the first mission its Blacksite reveal defers the recap
// to the reveal's end (XComHQPresentationLayer.UIRewardsRecap), which the host's game shows in its own time: the guest's
// follows the loot all the same, as the host's does.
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
	local XComGameState_HeadquartersResistance ResHQ, Older;
	local int Start;

	History = `XCOMHISTORY;
	Start = History.FindStartStateIndex();
	ResHQ = XComGameState_HeadquartersResistance(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersResistance'));
	while (ResHQ.RecapRewardsStrings.Length + ResHQ.RecapGlobalEffectsGood.Length + ResHQ.RecapGlobalEffectsBad.Length == 0
		&& ResHQ.GetParentGameState().HistoryIndex > Start)
	{
		Older = XComGameState_HeadquartersResistance(class'CoopDebrief'.static.OlderVersion(ResHQ));
		if (Older == none)
		{
			break;
		}
		ResHQ = Older;
	}
	return ResHQ;
}

simulated function OnContinue()
{
	CloseScreen();
	`log("rewards recap: closed by the player",, 'CoopDebrief');
	class'CoopDebrief'.static.Finish("rewards recap");
}
