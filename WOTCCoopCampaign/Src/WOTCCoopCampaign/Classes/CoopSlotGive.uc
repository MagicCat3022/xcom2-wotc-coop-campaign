//---------------------------------------------------------------------------------------
//  FILE:    CoopSlotGive.uc
//  PURPOSE: The question the host answers before a soldier changes hands in Squad Select (CoopSlotOwner): "Give Rk.
//           Karl Muller to Cat?" and what it means, in the game's dialog with Give and Keep. Give hands the soldier of
//           the squad slot to the player (CoopHostActions.HandOverSlot); Keep, B and Escape change nothing. Either answer
//           ends that soldier's preview. The pad's A and B work the dialog as in every dialog of the game. Launch asks it
//           too, for each strip that still previews a player (CoopSlotOwner.PressLaunch), and its answer presses Launch
//           again: the next preview asks, or the squad goes.
//---------------------------------------------------------------------------------------
class CoopSlotGive extends Object config(CoopCampaign);

var config int GiveSquadIndex;
var config int GiveUnit;
var config int GivePlayer;
var config bool bLaunchAfter;    // Launch asked: the answer presses it again (config only so the default may be written)

static function string Title(XComGameState_Unit Unit, int Player)
{
	return "Give" @ Unit.GetName(eNameType_RankFull) @ "to" @ class'CoopRoster'.static.DisplayName(Player) $ "?";
}

static function string Text(int Player)
{
	return class'CoopRoster'.static.DisplayName(Player) @ "plays this soldier from now on, in Squad Select and in every mission, "
		$ "until you give the soldier to another player.";
}

// Opens the question for the soldier in squad slot SquadIndex and Player; false when the slot holds no soldier. bLaunch:
// Launch asks it.
static function bool Ask(int SquadIndex, int Player, optional bool bLaunch)
{
	local TDialogueBoxData Data;
	local CoopSlotGive Prompt;
	local XComGameState_Unit Unit;

	Unit = class'CoopSlotOwner'.static.UnitOfSlot(SquadIndex);
	if (Unit == none || `PRESBASE == none)
	{
		return false;
	}
	default.GiveSquadIndex = SquadIndex;
	default.GiveUnit = Unit.ObjectID;
	default.GivePlayer = Player;
	default.bLaunchAfter = bLaunch;
	Prompt = new class'CoopSlotGive';
	Data.eType = eDialog_Normal;
	Data.strTitle = Title(Unit, Player);
	Data.strText = Text(Player);
	Data.strAccept = "Give";
	Data.strCancel = "Keep";
	Data.fnCallback = Prompt.OnAnswer;
	`log("give prompt: soldier" @ Unit.ObjectID @ "in squad slot" @ SquadIndex @ "to player" @ Player $ (bLaunch ? " before the launch" : ""),, 'CoopSquad');
	`PRESBASE.UIRaiseDialog(Data);
	class'CoopHUDScreen'.static.PlayUISound("Play_MenuOpenSmall");
	return true;
}

function OnAnswer(Name eAction)
{
	Answer(eAction == 'eUIAction_Accept');
}

static function Answer(bool bGive)
{
	`log("give prompt answered:" @ (bGive ? "given" : "kept"),, 'CoopSquad');
	if (bGive)
	{
		class'CoopHostActions'.static.HandOverSlot(default.GiveSquadIndex, default.GivePlayer, default.GiveUnit);
	}
	class'CoopSlotOwner'.static.EndPreview(default.GiveSquadIndex);
	if (default.bLaunchAfter)
	{
		default.bLaunchAfter = false;
		class'CoopSlotOwner'.static.LaunchAgain();
	}
}
