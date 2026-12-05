// A campaign that became co-op inside its first mission splits its squad when a guest watches the mission, but only
// when every soldier in play is unowned and there are at least two to share. Soldiers with owners (a mission launched
// from the Avenger of a co-op campaign) and a lone soldier stay as they are.
// Break: CoopSquadSplit.ShouldSplit ignores a soldier's owner, the guest count or the soldier count.
class CoopTest_SquadSplitOnlyUnowned extends CoopScriptTest;

function Run()
{
	local array<int> Owners;
	local int Nobody;

	Nobody = class'CoopOwnership'.const.NO_OWNER;
	Owners.AddItem(Nobody);
	Owners.AddItem(Nobody);
	Owners.AddItem(Nobody);
	Owners.AddItem(Nobody);
	Expect(class'CoopSquadSplit'.static.ShouldSplit(Owners, 1), "four unowned soldiers and a guest did not split");
	Expect(!class'CoopSquadSplit'.static.ShouldSplit(Owners, 0), "a squad split with no guest to give soldiers to");
	Owners[3] = 1;
	Expect(!class'CoopSquadSplit'.static.ShouldSplit(Owners, 1), "a squad with a guest's soldier split again");
	Owners[3] = 0;
	Expect(!class'CoopSquadSplit'.static.ShouldSplit(Owners, 1), "a squad with a host-owned soldier split again");
	Owners.Length = 1;
	Owners[0] = Nobody;
	Expect(!class'CoopSquadSplit'.static.ShouldSplit(Owners, 1), "a lone soldier was given away");
}
