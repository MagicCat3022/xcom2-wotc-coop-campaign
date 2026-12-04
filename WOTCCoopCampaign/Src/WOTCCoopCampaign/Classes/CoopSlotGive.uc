//---------------------------------------------------------------------------------------
//  FILE:    CoopSlotGive.uc
//  PURPOSE: The question the host answers before a soldier changes hands in Squad Select (CoopSlotOwner): "Give Rk.
//           Karl Muller to Cat?" and what it means, in the game's dialog with Give and Keep. Give hands the soldier of
//           the squad slot to the player (CoopHostActions.HandOverSlot); Keep, B and Escape change nothing. The pad's
//           A and B work the dialog as in every dialog of the game.
//---------------------------------------------------------------------------------------
class CoopSlotGive extends Object config(CoopCampaign);

var config int GiveSquadIndex;
var config int GiveUnit;
var config int GivePlayer;

static function string Title(XComGameState_Unit Unit, int Player)
{
	return "Give" @ Unit.GetName(eNameType_RankFull) @ "to" @ class'CoopRoster'.static.DisplayName(Player) $ "?";
}

static function string Text(int Player)
{
	return class'CoopRoster'.static.DisplayName(Player) @ "plays this soldier from now on, in Squad Select and in every mission, "
		$ "until you give the soldier to another player.";
}

// Opens the question for the soldier in squad slot SquadIndex and Player; false when the slot holds no soldier.
static function bool Ask(int SquadIndex, int Player)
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
	Prompt = new class'CoopSlotGive';
	Data.eType = eDialog_Normal;
	Data.strTitle = Title(Unit, Player);
	Data.strText = Text(Player);
	Data.strAccept = "Give";
	Data.strCancel = "Keep";
	Data.fnCallback = Prompt.OnAnswer;
	`log("give prompt: soldier" @ Unit.ObjectID @ "in squad slot" @ SquadIndex @ "to player" @ Player,, 'CoopSquad');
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
	else
	{
		class'CoopSlotOwner'.static.ClearPreviews();
	}
}
