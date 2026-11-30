// A follower's Armory screen redraws for the changed objects it shows, and reloads the soldier's model only when the
// soldier or one of its items changed (CoopFollowArmory.ShownChanges): a weapon upgrade changes the rifle and
// XComHQ; an item built in Engineering changes XComHQ alone.
// Break: ShownChanges leaves out the soldier's items or XComHQ, or reloads the model for a change of XComHQ alone.
class CoopTest_FollowArmoryShownChanges extends CoopScriptTest;

function Run()
{
	local array<int> Gear, Changed, Shown;
	local bool bGear;

	// the soldier 40, its rifle 41 and its armour 42; XComHQ is 3, another soldier 7
	Gear = Ints(40, 41, 42);
	Changed = Ints(7, 41, 3);
	bGear = class'CoopFollowArmory'.static.ShownChanges(Gear, 3, Changed, Shown);
	ExpectInts("the objects a weapon upgrade changed that the screen shows", Shown, Ints(41, 3));
	Expect(bGear, "a weapon upgrade reloads the soldier's model");

	Changed = Ints(3, 9);
	bGear = class'CoopFollowArmory'.static.ShownChanges(Gear, 3, Changed, Shown);
	ExpectInts("the objects an item built changed that the screen shows", Shown, Ints(3));
	Expect(!bGear, "an item built keeps the soldier's model");
}
