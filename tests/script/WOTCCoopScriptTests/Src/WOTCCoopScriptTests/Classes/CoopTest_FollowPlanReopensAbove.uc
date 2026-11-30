// When the holder's chain changes in the middle, the follower keeps the screens below the change and reopens from
// there up: the soldier list stays, the Armory menu and the loadout give way to the promotion screen.
// Break: CoopFollow.Plan keeps entries past the first one of another screen class.
class CoopTest_FollowPlanReopensAbove extends CoopScriptTest;

function Run()
{
	local array<CoopFollow.FollowEntry> Shown, Wanted;
	local CoopFollow.FollowEntry Entry;
	local array<int> Reselect, NoEntries;

	Entry = class'CoopFollow'.static.NewEntry('UIPersonnel_Armory');
	Entry.SelectedID = 5;
	Shown.AddItem(Entry);
	Wanted.AddItem(Entry);
	Entry = class'CoopFollow'.static.NewEntry('UIArmory_MainMenu');
	Entry.ObjectID = 5;
	Shown.AddItem(Entry);
	Entry = class'CoopFollow'.static.NewEntry('UIArmory_Loadout');
	Entry.ObjectID = 5;
	Shown.AddItem(Entry);
	Entry = class'CoopFollow'.static.NewEntry('UIArmory_Promotion');
	Entry.ObjectID = 5;
	Wanted.AddItem(Entry);
	Wanted.AddItem(Entry);

	ExpectInt("entries kept", class'CoopFollow'.static.Plan(Shown, Wanted, Reselect), 1);
	ExpectInts("kept entries to select again", Reselect, NoEntries);
}
