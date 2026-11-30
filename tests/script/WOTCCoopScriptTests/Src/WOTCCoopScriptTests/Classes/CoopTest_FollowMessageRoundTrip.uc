// The follow message of the player with control reaches a receiver whole: sender, want, room, the text of the screen
// no family mirrors, and every field of every entry, in order.
// Break: CoopFollow.OnRemoteCommand reads an entry's Extra before its Tab.
class CoopTest_FollowMessageRoundTrip extends CoopScriptTest;

function Run()
{
	local array<CoopFollow.FollowEntry> Chain;
	local CoopFollow.FollowEntry Entry;
	local CoopFollow Listener;

	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = 0;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopFollow'.default.bFollowing = false;
	class'CoopFollow'.default.bHasLatest = false;
	class'CoopFollow'.default.LatestChain.Length = 0;

	Entry = class'CoopFollow'.static.NewEntry('UIArmory_MainMenu');
	Entry.ObjectID = 42;
	Chain.AddItem(Entry);
	Entry = class'CoopFollow'.static.NewEntry('UIArmory_Loadout');
	Entry.ObjectID = 42;
	Entry.SelectedID = 77;
	Entry.SelectedTemplate = 'AssaultRifle_CV';
	Entry.Tab = 2;
	Entry.Extra = 5;
	Chain.AddItem(Entry);
	Listener = new class'CoopFollow';
	Listener.OnRemoteCommand("CoopFollow", class'CoopFollow'.static.Pack(1, 1234, 7, "Reading an alert", Chain));

	Expect(class'CoopFollow'.default.bHasLatest, "the message was not kept");
	ExpectInt("sender", class'CoopFollow'.default.LatestSlot, 1);
	ExpectInt("want", class'CoopFollow'.default.LatestWant, 1234);
	ExpectInt("room", class'CoopFollow'.default.LatestRoom, 7);
	ExpectStr("unmirrored text", class'CoopFollow'.default.LatestUnmirrored, "Reading an alert");
	Chain = class'CoopFollow'.default.LatestChain;
	ExpectStr("chain", class'CoopFollow'.static.ChainString(Chain),
		"UIArmory_MainMenu{obj=42,sel=0,tpl=None,tab=-1,x=-1} > UIArmory_Loadout{obj=42,sel=77,tpl=AssaultRifle_CV,tab=2,x=5}");
}
