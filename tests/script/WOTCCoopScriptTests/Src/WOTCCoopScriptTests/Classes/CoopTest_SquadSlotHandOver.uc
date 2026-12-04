// The host gives the soldier of a Squad Select slot to another player (CoopHostActions.HandOverSlot): the soldier's owner,
// the slot's owner and the strip's text all become that player, and the relay of the guests' edits then takes the new
// owner's edit and refuses the old owner's. Stepping the strip through every player first (CoopSlotOwner.PreviewAfter)
// writes no frame and changes nobody's soldier, and a step round to the soldier's own owner previews nothing. A frame
// for a slot with no soldier, another soldier than the one asked about or a player the campaign has not, is not built.
// A slot that holds a soldier reads the soldier's owner, even where the slot's own owner is another player's.
// Break: BuildHandOver sets the slot's owner and not the soldier's (or the soldier's and not the slot's), does not check the
// soldier asked about, or PreviewAfter goes to the owner it already shows or leaves the players; or CoopSlotOwner.ShownOwner
// reads the slot's owner for a soldier somebody owns.
class CoopTest_SquadSlotHandOver extends CoopSquadEditFixture;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local int Why, History, Shown, i;

	Build();
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	class'CoopRoster'.default.PlayerNames.AddItem("Cid");
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 3;
	Coop.SquadSlotOwner = Ints(0, 1, 2);
	Submit(Frame);
	ExpectInt("Bob's slot reads Bob's player", class'CoopSlotOwner'.static.OwnerOfSlot(1), 1);

	// the host cycles Bob's slot through all three players and back: only previews, no frame
	History = `XCOMHISTORY.GetNumGameStates();
	Shown = 1;
	for (i = 0; i < 3; i++)
	{
		Shown = class'CoopSlotOwner'.static.PreviewAfter(1, Shown, 1, 3);
		if (i == 0)
		{
			ExpectInt("the first step previews the next player", Shown, 2);
		}
		if (i == 1)
		{
			ExpectInt("the second step previews the host", Shown, 0);
		}
	}
	ExpectInt("a step round to the soldier's own owner previews nothing", Shown, -1);
	ExpectInt("no frame written by the previews", `XCOMHISTORY.GetNumGameStates(), History);
	ExpectInt("Bob's soldier is still Bob's", class'CoopOwnership'.static.OwnerOf(Bob), 1);
	ExpectInts("the slot owners are as they were", class'XComGameState_CoopCampaign'.static.Get().SquadSlotOwner, Ints(0, 1, 2));

	// no frame for a slot with no soldier, another soldier than the one asked about, or a player the campaign cannot have
	Expect(class'CoopHostActions'.static.BuildHandOver(5, 2) == none, "a frame for a slot with no soldier");
	Expect(class'CoopHostActions'.static.BuildHandOver(1, 2, Ann.ObjectID) == none, "a frame for another soldier than the one asked about");
	Expect(class'CoopHostActions'.static.BuildHandOver(1, class'XComGameState_CoopCampaign'.const.MAX_PLAYERS) == none, "a frame for a fifth player");

	// the host confirms: Bob's soldier goes to Cid, with its slot
	Frame = class'CoopHostActions'.static.BuildHandOver(1, 2, Bob.ObjectID);
	Expect(Frame != none, "no frame for the hand-over");
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);
	Bob = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Bob.ObjectID));
	ExpectInt("the soldier's owner", class'CoopOwnership'.static.OwnerOf(Bob), 2);
	ExpectInts("the slot owners", class'XComGameState_CoopCampaign'.static.Get().SquadSlotOwner, Ints(0, 2, 2));
	ExpectInt("the slot reads the new owner", class'CoopSlotOwner'.static.OwnerOfSlot(1), 2);
	ExpectStr("the host's strip", class'CoopSlotOwner'.static.Plain(class'CoopSlotOwner'.static.OwnerOfSlot(1), true), "&lt; CID &gt;");
	ExpectStr("the guest's strip", class'CoopSlotOwner'.static.Plain(class'CoopSlotOwner'.static.OwnerOfSlot(1), false), "CID");
	ExpectStr("the guest's squad panel names the soldier's owner", class'CoopRoster'.static.DisplayName(class'CoopOwnership'.static.OwnerOf(Bob)), "Cid");

	// the relay: the old owner's edit of the soldier is refused, the new owner's is applied
	Frame = class'CoopSquadEdit'.static.BuildEquip(PrimaryEdit(1, Bob, Rifle.ObjectID, PrimaryOf(Bob)), Why);
	Expect(Frame == none, "Bob's player edits the soldier it gave away");
	ExpectInt("why that edit is refused", Why, class'CoopSquadEdit'.const.REFUSE_NOT_OWNER);
	Frame = class'CoopSquadEdit'.static.BuildEquip(PrimaryEdit(2, Bob, Rifle.ObjectID, PrimaryOf(Bob)), Why);
	Expect(Frame != none, "the new owner's edit is refused: why=" $ Why);

	// a slot whose owner is another player's reads its soldier's owner
	ExpectInt("a soldier's owner over the slot's", class'CoopSlotOwner'.static.ShownOwner(Ann, 2), 0);
	ExpectInt("the slot's owner for a soldier nobody owns", class'CoopSlotOwner'.static.ShownOwner(none, 2), 2);
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
