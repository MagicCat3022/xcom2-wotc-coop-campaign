//---------------------------------------------------------------------------------------
//  FILE:    CoopSquadSplit.uc
//  PURPOSE: Host, in a mission: the soldiers of a campaign that became a co-op one inside its first mission belong to
//           nobody (the host played them alone). When a guest watches the mission and every soldier in play is still
//           unowned, the squad splits at the next XCom turn: the soldiers go round the players in order, the host
//           first (soldier 1 to the host, 2 to the first guest, ...), as one frame of owners. That turn's begin waits for
//           every guest on its way to the mission, a guest that joined it and loads it included
//           (CoopTacticalRuleset.StartHoldKind, TurnPhase_CoopStartHold), so the split counts it. The same turn's regroup
//           (CoopTactical.RegroupOwnedUnits) then moves each guest's soldiers into the guest's own group, so no soldier
//           acts twice in a round. Everyone gets a notice that names who plays whom (CoopDropWait.NoteSquadSplit). The
//           owners are unit values that never clean up: the soldiers keep them on the Avenger.
//           A mission whose soldiers have an owner already (a launch from the Avenger of a co-op campaign) never
//           splits, and a guest who joins a split squad gets no soldiers here: the host gives them (Squad Select).
//---------------------------------------------------------------------------------------
class CoopSquadSplit extends Object;

// Every soldier unowned, at least two of them, and a guest to give some to.
static function bool ShouldSplit(array<int> SoldierOwners, int Guests)
{
	local int Owner;

	if (Guests < 1 || SoldierOwners.Length < 2)
	{
		return false;
	}
	foreach SoldierOwners(Owner)
	{
		if (Owner != class'CoopOwnership'.const.NO_OWNER)
		{
			return false;
		}
	}
	return true;
}

// The player of soldier Index (0 is the first): the players in order, round and round.
static function int PlayerOfSoldier(int Index, array<int> Players)
{
	return Players[Index % Players.Length];
}

// The soldiers in play and their owners, in the same order.
static function Squad(out array<XComGameState_Unit> Soldiers, out array<int> Owners)
{
	local XComGameStateHistory History;
	local XComGameState_Unit Unit;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetTeam() == eTeam_XCom && Unit.IsSoldier() && Unit.IsAlive() && !Unit.bRemovedFromPlay)
		{
			Soldiers.AddItem(Unit);
			Owners.AddItem(class'CoopOwnership'.static.OwnerOf(Unit));
		}
	}
}

// Host, each XCom turn's begin before the regroup: split the squad when ShouldSplit says so. Returns the soldiers given.
static function int Apply()
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local array<XComGameState_Unit> Soldiers;
	local array<int> Players, Owners;
	local array<string> Lines;
	local string Text;
	local int Slot, i, Player;

	for (Slot = 1; Slot < class'XComGameState_CoopCampaign'.const.MAX_PLAYERS; Slot++)
	{
		if (class'CoopDropWait'.static.IsReady(Slot))
		{
			Players.AddItem(Slot);
		}
	}
	if (Players.Length == 0)
	{
		return 0;
	}
	Squad(Soldiers, Owners);
	if (!ShouldSplit(Owners, Players.Length))
	{
		return 0;
	}
	Players.InsertItem(0, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: split the squad between the players");
	Lines.Length = Players.Length;
	for (i = 0; i < Soldiers.Length; i++)
	{
		Player = PlayerOfSoldier(i, Players);
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Soldiers[i].ObjectID));
		class'CoopOwnership'.static.SetOwner(Unit, Player);
		Slot = Players.Find(Player);
		Lines[Slot] $= (Lines[Slot] == "" ? "" : ", ") $ SoldierName(Unit);
		`log("squad split: soldier" @ Unit.ObjectID @ SoldierName(Unit) @ "-> player" @ Player,, 'CoopHost');
	}
	`TACTICALRULES.SubmitGameState(NewGameState);
	for (i = 0; i < Players.Length; i++)
	{
		if (Lines[i] != "")
		{
			Text $= (Text == "" ? "" : " ") $ class'CoopRoster'.static.ShortName(Players[i]) @ "plays" @ Lines[i] $ ".";
		}
	}
	`log("squad split:" @ Soldiers.Length @ "soldiers between" @ Players.Length @ "players",, 'CoopHost');
	class'CoopDropWait'.static.NoteSquadSplit("Squad split: " $ Text);
	return Soldiers.Length;
}

static function string SoldierName(XComGameState_Unit Unit)
{
	return Unit.GetNickName(true) != "" ? Unit.GetNickName(true) : Unit.GetLastName();
}
