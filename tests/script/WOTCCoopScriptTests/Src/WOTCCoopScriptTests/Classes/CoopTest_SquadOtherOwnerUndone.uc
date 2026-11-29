// The host who puts a guest's soldier into the host's squad slot has the placement undone in the pending frame
// (CoopSquadRules.CheckAndClaim): a slot takes only its player's soldiers and unowned ones.
// Break: CheckAndClaim lets the host place any soldier (no CoopOwnership.CanUse check).
class CoopTest_SquadOtherOwnerUndone extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Soldier;
	local array<XComGameState> Pending;

	class'CoopRole'.default.LocalSlotOverride = class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	Frame = NewFrame();
	XComHQ = AddSquadCampaign(Frame);
	Soldier = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
	Submit(Frame);

	Pending.AddItem(PlaceInSquad(XComHQ, 0, Soldier));
	ExpectInt("undone placements", class'CoopSquadRules'.static.CheckAndClaim(Pending), 1);
	ExpectInt("the unit in squad slot 0", SquadSlotUnit(Pending[0], 0), 0);
}
