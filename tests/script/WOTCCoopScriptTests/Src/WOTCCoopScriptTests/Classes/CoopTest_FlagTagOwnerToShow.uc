// A unit flag's tag names the owner of an XCom unit in a co-op campaign, and nothing else: no tag in a campaign
// without co-op, none on an alien, a Lost or a civilian, none for a unit without an owner.
// Break: CoopUnitFlag.OwnerToShow ignores the team, or the co-op campaign.
class CoopTest_FlagTagOwnerToShow extends CoopScriptTest;

function Run()
{
	local int NoOwner;

	NoOwner = class'CoopOwnership'.const.NO_OWNER;
	ExpectInt("Bob's soldier", class'CoopUnitFlag'.static.OwnerToShow(true, eTeam_XCom, 1), 1);
	ExpectInt("a robot Ann hacked, now on XCom's team", class'CoopUnitFlag'.static.OwnerToShow(true, eTeam_XCom, 0), 0);
	ExpectInt("the same robot back with the aliens", class'CoopUnitFlag'.static.OwnerToShow(true, eTeam_Alien, 0), NoOwner);
	ExpectInt("a soldier that no player owns", class'CoopUnitFlag'.static.OwnerToShow(true, eTeam_XCom, NoOwner), NoOwner);
	ExpectInt("a campaign without co-op", class'CoopUnitFlag'.static.OwnerToShow(false, eTeam_XCom, 1), NoOwner);
	ExpectInt("a civilian", class'CoopUnitFlag'.static.OwnerToShow(true, eTeam_Neutral, 1), NoOwner);
}
