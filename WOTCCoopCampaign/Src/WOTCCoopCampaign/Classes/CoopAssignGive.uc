//---------------------------------------------------------------------------------------
//  FILE:    CoopAssignGive.uc
//  PURPOSE: The question the host answers before a soldier is given to another player in a mission (CoopAssignScreen):
//           "Give Rk. Karl Muller to Cat?" and when it takes effect, in the game's dialog with Give and Keep, as Squad
//           Select asks it (CoopSlotGive). Give records the request (CoopMissionAssign.Queue), which takes effect at the
//           begin of the next XCOM turn; Keep, B and Escape change nothing. The pad's A and B work the dialog as in every
//           dialog of the game.
//---------------------------------------------------------------------------------------
class CoopAssignGive extends Object;

var int UnitID;
var int Slot;

// What a Give means: Player plays the soldier from the next XCOM turn; Now plays it until then; a request that waits
// for another player (Next, -1 for none) is replaced.
static function string Text(int Player, int Now, int Next)
{
	local string Line;

	Line = class'CoopRoster'.static.DisplayName(Player) @ "plays this soldier from the start of the next XCOM turn.";
	if (Now != Player)
	{
		Line @= "Until then," @ class'CoopRoster'.static.DisplayName(Now) @ "plays it.";
	}
	if (Next != class'CoopOwnership'.const.NO_OWNER && Next != Player)
	{
		Line @= "This replaces the change to" @ class'CoopRoster'.static.DisplayName(Next) $ ".";
	}
	return Line;
}

// Opens the question for the soldier and Player; false when the soldier is gone.
static function bool Ask(int UnitID, int Slot)
{
	local TDialogueBoxData Data;
	local CoopAssignGive Prompt;
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(UnitID));
	if (Unit == none || `PRESBASE == none)
	{
		return false;
	}
	Prompt = new class'CoopAssignGive';
	Prompt.UnitID = UnitID;
	Prompt.Slot = Slot;
	Data.eType = eDialog_Normal;
	Data.strTitle = class'CoopSlotGive'.static.Title(Unit, Slot);
	Data.strText = Text(Slot, class'CoopSharedTurn'.static.ControllerOfUnit(Unit), class'CoopMissionAssign'.static.PendingOwner(UnitID));
	Data.strAccept = "Give";
	Data.strCancel = "Keep";
	Data.fnCallback = Prompt.OnAnswer;
	`log("assign prompt: soldier" @ UnitID @ "to player" @ Slot,, 'CoopMenu');
	`PRESBASE.UIRaiseDialog(Data);
	class'CoopHUDScreen'.static.PlayUISound("Play_MenuOpenSmall");
	return true;
}

function OnAnswer(Name eAction)
{
	local bool bGive;

	bGive = eAction == 'eUIAction_Accept';
	`log("assign prompt answered:" @ (bGive ? "given" : "kept"),, 'CoopMenu');
	if (bGive && class'CoopMissionAssign'.static.Queue(UnitID, Slot))
	{
		class'CoopAssignScreen'.static.ShowSoldiers();
	}
}
