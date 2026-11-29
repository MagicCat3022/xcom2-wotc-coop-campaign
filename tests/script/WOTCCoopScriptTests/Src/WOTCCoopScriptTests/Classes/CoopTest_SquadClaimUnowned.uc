// An unowned soldier placed into a guest's squad slot stays there and becomes that guest's in the same pending
// frame (CoopSquadRules.CheckAndClaim, CoopOwnership.ClaimForSquadSlot).
// Break: CheckAndClaim keeps the placement without claiming the soldier, or claims it for the player who placed it.
class CoopTest_SquadClaimUnowned extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Soldier;
	local array<XComGameState> Pending;

	class'CoopRole'.default.LocalSlotOverride = class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	Frame = NewFrame();
	XComHQ = AddSquadCampaign(Frame);
	Soldier = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Submit(Frame);

	Pending.AddItem(PlaceInSquad(XComHQ, 1, Soldier));
	ExpectInt("undone placements", class'CoopSquadRules'.static.CheckAndClaim(Pending), 0);
	ExpectInt("the unit in squad slot 1", SquadSlotUnit(Pending[0], 1), Soldier.ObjectID);
	ExpectInt("the soldier's owner in the pending frame",
		class'CoopOwnership'.static.OwnerOf(XComGameState_Unit(Pending[0].GetGameStateForObjectID(Soldier.ObjectID))),
		class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
}
