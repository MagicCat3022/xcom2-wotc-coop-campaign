//---------------------------------------------------------------------------------------
//  FILE:    CoopAfterActionView.uc
//  PURPOSE: Guest: the game's after-action line-up on the Avenger, read-only: the squad walks up in the game's matinee
//           and each soldier's card shows its rank, status, days to heal, promotion mark, missions and kills, with its
//           player on a tab (CoopLineupOwner). The squad and the mission are XComHQ's at the return's strategy start
//           (CoopDebrief.ReturnHQ): the host's own Continue may have taken the dead out of the squad and its sequence's
//           end clears the mission. Nothing is written: the walk-up's events ("After Action Walk Up Event" and the
//           mission's comments, WalkUpEvent) and the Continue's "After Action" frame are the host's, and the cards
//           offer no promotion, memorial or bond (their buttons go: each opens a screen that writes). The Continue
//           ends the line-up the way the game's does on the screen (the matinee's exit, the cap hidden) and opens the
//           loot recovered (CoopLootRecoveredView). Pushed by CoopDebrief.Tick.
//---------------------------------------------------------------------------------------
class CoopAfterActionView extends UIAfterAction;

simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	local int i, ListWidth;

	super.InitScreen(InitController, InitMovie, InitName);
	// UIAfterAction.InitScreen centres the list on the squad of the newest XComHQ before UpdateData reads the return's
	for (i = 0; i < XComHQ.Squad.Length; i++)
	{
		if (XComHQ.Squad[i].ObjectID > 0)
		{
			ListWidth += class'UIAfterAction_ListItem'.default.width + m_kSlotList.itemPadding;
		}
	}
	m_kSlotList.SetX(Clamp((Movie.UI_RES_X / 2) - (ListWidth / 2), 100, Movie.UI_RES_X / 2));
	`log("line-up: up for mission" @ XComHQ.MissionRef.ObjectID @ "with" @ m_kSlotList.ItemCount @ "soldiers",, 'CoopDebrief');
}

// The cards, from the squad at the return's strategy start, with nothing on them that opens a screen
simulated function UpdateData()
{
	XComHQ = class'CoopDebrief'.static.ReturnHQ();
	super.UpdateData();
	ReadOnlyCards();
	class'CoopLineupOwner'.static.ShowAll(self);
}

// UIAfterAction_ListItem.UpdateData gives a card a promotion button (UIArmory_Promotion) or, for the dead, a memorial
// button (the photo booth), and its bond icon opens the bond screen, whose confirm writes a bond. The card keeps its
// "PROMOTE" mark, which only says the soldier can be promoted. A card that is not navigable takes no Enter or A
// (UIAfterAction_ListItem.OnUnrealCommand would open the bond screen).
simulated function ReadOnlyCards()
{
	local UIAfterAction_ListItem Item;
	local int i;

	for (i = 0; i < m_kSlotList.ItemCount; i++)
	{
		Item = UIAfterAction_ListItem(m_kSlotList.GetItem(i));
		if (Item.PromoteButton != none)
		{
			Item.PromoteButton.Remove();
			Item.PromoteButton = none;
		}
		Item.m_bCanPromote = false;
		Item.bIsNavigable = false;
		Item.BondIcon.OnClickedDelegate = none;
	}
	m_kSlotList.SetSelectedIndex(-1);
}

// The game's Continue less its frames ("After Action", RemoveInvalidSoldiersFromSquad's) and its loot screen
simulated function OnContinue()
{
	local XComHQPresentationLayer Pres;

	Pres = `HQPRES;
	`XCOMGRI.DoRemoteEvent('CIN_ExitRooftopLineup');
	`GAME.GetGeoscape().m_kBase.SetAvengerCapVisibility(false);
	CloseScreen();
	`log("line-up: continue",, 'CoopDebrief');
	Pres.ScreenStack.Push(Pres.Spawn(class'CoopLootRecoveredView', Pres), Pres.Get3DMovie());
}

state Cinematic_PawnsWalkingUp
{
	// the walk-up's events and the mission's comments: the host's line-up submits and plays them
	function WalkUpEvent()
	{
	}
}
