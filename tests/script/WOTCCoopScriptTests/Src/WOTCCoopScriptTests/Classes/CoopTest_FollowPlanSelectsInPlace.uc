// When only the selections change (another soldier in the list, the Armory on that soldier), the follower keeps
// every screen and selects again on each changed one, bottom up.
// Break: CoopFollow.Plan stops keeping screens at the first entry whose selection differs.
class CoopTest_FollowPlanSelectsInPlace extends CoopScriptTest;

function Run()
{
	local array<CoopFollow.FollowEntry> Shown, Wanted;
	local CoopFollow.FollowEntry Entry;
	local array<int> Reselect;

	Entry = class'CoopFollow'.static.NewEntry('UIPersonnel_Armory');
	Entry.SelectedID = 5;
	Shown.AddItem(Entry);
	Entry.SelectedID = 6;
	Wanted.AddItem(Entry);
	Entry = class'CoopFollow'.static.NewEntry('UIArmory_MainMenu');
	Entry.ObjectID = 5;
	Shown.AddItem(Entry);
	Entry.ObjectID = 6;
	Wanted.AddItem(Entry);
	Entry = class'CoopFollow'.static.NewEntry('UIArmory_Loadout');
	Entry.ObjectID = 6;
	Entry.Tab = 1;
	Shown.AddItem(Entry);
	Wanted.AddItem(Entry);

	ExpectInt("entries kept", class'CoopFollow'.static.Plan(Shown, Wanted, Reselect), 3);
	ExpectInts("kept entries to select again", Reselect, Ints(0, 1));
}
