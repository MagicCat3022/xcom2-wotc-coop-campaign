// A guest who puts a soldier into the host's squad slot has the placement undone in the pending frame
// (CoopSquadRules.CheckAndClaim): a guest fills only the slots the host gave them, even with an unowned soldier.
// Break: CheckAndClaim checks only the soldier's owner, not whose slot it is.
class CoopTest_SquadGuestIntoHostSlot extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Soldier;
	local array<XComGameState> Pending;

	class'CoopRole'.default.LocalSlotOverride = class'XComGameState_CoopCampaign'.const.SLOT_GUEST;
	Frame = NewFrame();
	XComHQ = AddSquadCampaign(Frame);
	Soldier = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Submit(Frame);

	Pending.AddItem(PlaceInSquad(XComHQ, 0, Soldier));
	ExpectInt("undone placements", class'CoopSquadRules'.static.CheckAndClaim(Pending), 1);
	ExpectInt("the unit in squad slot 0", SquadSlotUnit(Pending[0], 0), 0);
}
