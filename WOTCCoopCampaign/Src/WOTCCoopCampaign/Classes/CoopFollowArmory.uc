//---------------------------------------------------------------------------------------
//  FILE:    CoopFollowArmory.uc
//  PURPOSE: The Armory screens for follow mode (CoopFollowScreens): the soldier view, the loadout, promotion
//           (normal, faction hero, Psi Operative), PCS and weapon upgrades. ObjectID is the soldier on each
//           screen. The other FollowEntry fields:
//             UIArmory_MainMenu        none
//             UIArmory_Loadout         Tab: the slot row; Extra: the open list (0 the slots, 1 the slot's item
//                                      list); SelectedID, SelectedTemplate: the highlighted item of the item list
//             UIArmory_Promotion,      Tab: the highlighted rank row of the list (-1: the class row above it);
//             UIArmory_PromotionPsiOp  Extra: the highlighted ability of that row (0 left, 1 right)
//             UIArmory_PromotionHero   Tab: the rank column of the highlighted ability; Extra: its row
//             UIInventory_Implants     SelectedID, SelectedTemplate: the highlighted PCS
//             UIArmory_WeaponUpgrade   Tab: the slot row; Extra: the open list (0 the slots, 1 the slot's upgrade
//                                      list); SelectedTemplate: the highlighted upgrade of the upgrade list
//           The Armory menu opens UIInventory_Implants for PCS. UIArmory_Implants has no caller in the base game
//           (its opener writes a "View PCS" frame) and is not mirrored.
//           The follower opens, selects, redraws and closes these screens without writes. The game's promotion
//           opener promotes a soldier with a rank-up pending, so Open pushes the promotion screens directly; their
//           PopulateData writes a frame for a popup the game shows once (PromotionWrites), and the follower
//           neither opens nor redraws them then. Weapon upgrade previews build a change and discard it
//           (UIArmory_WeaponUpgrade.PreviewUpgrade). The weapon colour and pattern show once the holder's frame
//           arrives.
//           Holder harness steps (Drive), one "fdrive:" line each:
//             fopen armory [n]  the Armory main menu of soldier n of XComHQ.GetSoldiers() (default 0)
//             fopen loadout|promotion|implants|weaponupgrade|customize
//                               the main menu's choice for its soldier (the main menu of soldier 0 first when none
//                               is open)
//             fselect n         an open item or upgrade list, the PCS list: row n; promotion: rank row n; hero
//                               promotion: ability row n of the highlighted column; otherwise soldier n, through
//                               the top screen's own soldier cycle
//             ftab n            loadout, weapon upgrade: slot row n's item list; promotion: ability n of the
//                               highlighted row; hero promotion: column n
//             fequip            loadout: equips another item in the selected slot, as a click in its item list
//             fupgrade          weapon upgrade: attaches the first upgrade of the first slot, as the confirmed click does
//---------------------------------------------------------------------------------------
class CoopFollowArmory extends Object;

const LIST_SLOTS = 0;
const LIST_ITEMS = 1;

static function bool Handles(name ScreenClass)
{
	switch (ScreenClass)
	{
	case 'UIArmory_MainMenu':
	case 'UIArmory_Loadout':
	case 'UIArmory_Promotion':
	case 'UIArmory_PromotionHero':
	case 'UIArmory_PromotionPsiOp':
	case 'UIInventory_Implants':
	case 'UIArmory_WeaponUpgrade':
		return true;
	}
	return false;
}

static function bool Read(UIScreen Screen, out CoopFollow.FollowEntry Entry)
{
	local UIArmory_Loadout Loadout;
	local UIArmory_Promotion Promotion;
	local UIArmory_PromotionHero Hero;
	local UIArmory_WeaponUpgrade Upgrade;
	local UIArmory_PromotionItem Row;
	local UIArmory_LoadoutItem Item;
	local UIInventory_ListItem Implant;
	local UIArmory_WeaponUpgradeItem UpgradeItem;
	local int Column, AbilityRow;

	if (!Handles(Screen.Class.Name))
	{
		return false;
	}
	Entry = class'CoopFollow'.static.NewEntry(Screen.Class.Name);
	Entry.ObjectID = SoldierOf(Screen);
	Loadout = UIArmory_Loadout(Screen);
	Promotion = UIArmory_Promotion(Screen);
	Hero = UIArmory_PromotionHero(Screen);
	Upgrade = UIArmory_WeaponUpgrade(Screen);
	if (Loadout != none)
	{
		Entry.Tab = Loadout.EquippedList.SelectedIndex;
		Entry.Extra = LIST_SLOTS;
		if (Loadout.ActiveList == Loadout.LockerList)
		{
			Entry.Extra = LIST_ITEMS;
			Item = UIArmory_LoadoutItem(Loadout.LockerList.GetSelectedItem());
			if (Item != none)
			{
				Entry.SelectedID = Item.ItemRef.ObjectID;
				Entry.SelectedTemplate = Item.ItemTemplate != none ? Item.ItemTemplate.DataName : '';
			}
		}
	}
	else if (Hero != none)
	{
		if (HeroHighlight(Hero, Column, AbilityRow))
		{
			Entry.Tab = Column;
			Entry.Extra = AbilityRow;
		}
	}
	else if (Promotion != none)
	{
		Entry.Tab = Promotion.List.SelectedIndex;
		Row = Entry.Tab >= 0 ? UIArmory_PromotionItem(Promotion.List.GetSelectedItem()) : Promotion.ClassRowItem;
		if (Row != none && Row.AbilityIcon1.bIsFocused)
		{
			Entry.Extra = 0;
		}
		else if (Row != none && Row.AbilityIcon2.bIsFocused)
		{
			Entry.Extra = 1;
		}
	}
	else if (Upgrade != none)
	{
		Entry.Tab = Upgrade.SlotsList.SelectedIndex;
		Entry.Extra = LIST_SLOTS;
		if (Upgrade.ActiveList == Upgrade.UpgradesList)
		{
			Entry.Extra = LIST_ITEMS;
			UpgradeItem = UIArmory_WeaponUpgradeItem(Upgrade.UpgradesList.GetSelectedItem());
			if (UpgradeItem != none && UpgradeItem.UpgradeTemplate != none)
			{
				Entry.SelectedTemplate = UpgradeItem.UpgradeTemplate.DataName;
			}
		}
	}
	else if (UIInventory_Implants(Screen) != none)
	{
		Implant = UIInventory_ListItem(UIInventory_Implants(Screen).List.GetSelectedItem());
		if (Implant != none)
		{
			Entry.SelectedID = Implant.ItemRef.ObjectID;
			Entry.SelectedTemplate = Implant.ItemTemplate != none ? Implant.ItemTemplate.DataName : '';
		}
	}
	return true;
}

static function UIScreen Open(const out CoopFollow.FollowEntry Entry)
{
	local XComHQPresentationLayer Pres;
	local XComGameState_Unit Unit;
	local UIArmory_MainMenu MainMenu;
	local class<UIArmory_Promotion> PromotionClass;
	local UIArmory_Promotion Promotion;
	local UIScreen Screen;

	Pres = `HQPRES;
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Entry.ObjectID));
	if (Pres == none || Unit == none || StackScreen(Entry.ScreenClass) != none)
	{
		return none;
	}
	MainMenu = UIArmory_MainMenu(Pres.ScreenStack.GetScreen(class'UIArmory_MainMenu'));
	switch (Entry.ScreenClass)
	{
	case 'UIArmory_MainMenu':
		Pres.UIArmory_MainMenu(Unit.GetReference());
		break;
	case 'UIArmory_Loadout':
		Pres.UIArmory_Loadout(Unit.GetReference());
		break;
	case 'UIArmory_Promotion':
		PromotionClass = class'UIArmory_Promotion';
		break;
	case 'UIArmory_PromotionHero':
		PromotionClass = class'UIArmory_PromotionHero';
		break;
	case 'UIArmory_PromotionPsiOp':
		PromotionClass = class'UIArmory_PromotionPsiOp';
		break;
	case 'UIInventory_Implants':
		// the PCS list takes its soldier from the Armory main menu below it
		if (MainMenu == none || MainMenu.UnitReference.ObjectID != Entry.ObjectID)
		{
			return none;
		}
		Pres.UIInventory_Implants();
		break;
	case 'UIArmory_WeaponUpgrade':
		// the main menu releases its soldier's model before it opens the screen (UIArmory_MainMenu.OnAccept)
		if (MainMenu != none)
		{
			MainMenu.ReleasePawn();
		}
		Pres.UIArmory_WeaponUpgrade(Unit.GetReference());
		break;
	}
	if (PromotionClass != none)
	{
		if (PromotionWrites(Entry.ScreenClass, Unit, `XCOMHQ))
		{
			return none;
		}
		// as XComHQPresentationLayer.ShowPromotionUI pushes it
		Promotion = UIArmory_Promotion(Pres.ScreenStack.Push(Pres.Spawn(PromotionClass, Pres), Pres.Get3DMovie()));
		Promotion.InitPromotion(Unit.GetReference());
	}
	Screen = StackScreen(Entry.ScreenClass);
	if (Screen != none)
	{
		Select(Screen, Entry);
	}
	return Screen;
}

static function bool Select(UIScreen Screen, const out CoopFollow.FollowEntry Entry)
{
	local UIArmory_Promotion Promotion;
	local UIInventory_Implants Implants;
	local int Row;

	if (XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Entry.ObjectID)) == none)
	{
		return false;
	}
	switch (Entry.ScreenClass)
	{
	case 'UIArmory_MainMenu':
		return Retarget(UIArmory(Screen), Entry.ObjectID);
	case 'UIArmory_Loadout':
		if (!Retarget(UIArmory(Screen), Entry.ObjectID))
		{
			return false;
		}
		SelectLoadout(UIArmory_Loadout(Screen), Entry);
		return true;
	case 'UIArmory_WeaponUpgrade':
		if (!Retarget(UIArmory(Screen), Entry.ObjectID))
		{
			return false;
		}
		SelectUpgrade(UIArmory_WeaponUpgrade(Screen), Entry);
		return true;
	case 'UIArmory_Promotion':
	case 'UIArmory_PromotionPsiOp':
		// UIArmory_Promotion.CycleToSoldier reopens the screen through the opener that promotes
		Promotion = UIArmory_Promotion(Screen);
		if (Promotion.UnitReference.ObjectID != Entry.ObjectID)
		{
			return false;
		}
		HighlightPromotion(Promotion, Entry.Tab, Entry.Extra);
		return true;
	case 'UIArmory_PromotionHero':
		if (UIArmory(Screen).UnitReference.ObjectID != Entry.ObjectID)
		{
			return false;
		}
		HighlightHero(UIArmory_PromotionHero(Screen), Entry.Tab, Entry.Extra);
		return true;
	case 'UIInventory_Implants':
		if (SoldierOf(Screen) != Entry.ObjectID)
		{
			return false;
		}
		Implants = UIInventory_Implants(Screen);
		Row = ListRow(Implants.List, Entry.SelectedID, '');
		if (Row != INDEX_NONE)
		{
			// forced: the stats in the soldier header follow the main menu's soldier, which a retarget can change
			Implants.List.SetSelectedIndex(Row, true);
		}
		return true;
	}
	return false;
}

static function Redraw(UIScreen Screen, const out CoopFollow.FollowEntry Entry, const out array<int> Changed)
{
	local XComGameState_Unit Unit;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Item Weapon;
	local StateObjectReference ItemRef;
	local array<int> Gear, Shown;
	local UIArmory Armory;
	local UIArmory_MainMenu MainMenu;
	local UIArmory_Loadout Loadout;
	local UIArmory_Promotion Promotion;
	local UIArmory_WeaponUpgrade Upgrade;
	local Rotator Rotation;
	local string Objects;
	local bool bGear;
	local int i;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SoldierOf(Screen)));
	XComHQ = `XCOMHQ;
	if (Unit == none)
	{
		return;
	}
	Gear.AddItem(Unit.ObjectID);
	foreach Unit.InventoryItems(ItemRef)
	{
		Gear.AddItem(ItemRef.ObjectID);
	}
	bGear = ShownChanges(Gear, XComHQ.ObjectID, Changed, Shown);
	if (Shown.Length == 0)
	{
		return;
	}
	Armory = UIArmory(Screen);
	MainMenu = UIArmory_MainMenu(Screen);
	Loadout = UIArmory_Loadout(Screen);
	Promotion = UIArmory_Promotion(Screen);
	Upgrade = UIArmory_WeaponUpgrade(Screen);
	// hidden under another Armory screen, the main menu redraws when it gets the focus back
	// (UIArmory_MainMenu.OnReceiveFocus)
	if ((MainMenu != none && !MainMenu.bIsVisible)
		|| (Promotion != none && PromotionWrites(Entry.ScreenClass, Unit, XComHQ)))
	{
		return;
	}
	if (bGear && (MainMenu != none || Loadout != none))
	{
		// the reload UIArmory_Loadout.UpdateData makes after an armour change, which also changes the body
		if (Armory.ActorPawn != none)
		{
			Rotation = Armory.ActorPawn.Rotation;
		}
		Armory.ReleasePawn(true);
		Armory.CreateSoldierPawn(Rotation);
	}
	if (MainMenu != none)
	{
		MainMenu.PopulateData();
		MainMenu.Header.PopulateData(Unit);
	}
	else if (Loadout != none)
	{
		Loadout.UpdateLockerList();
		Loadout.UpdateEquippedList();
		Loadout.Header.PopulateData(Unit);
		if (Loadout.ActiveList == Loadout.LockerList)
		{
			// locks the rebuilt slot row again, as the open item list has it
			Loadout.ChangeActiveList(Loadout.LockerList, true);
		}
		SelectLoadout(Loadout, Entry);
	}
	else if (Promotion != none)
	{
		Promotion.Header.PopulateData(Unit);
		Promotion.PopulateData();
		Select(Screen, Entry);
	}
	else if (Upgrade != none)
	{
		// the refresh after an upgrade (UIArmory_WeaponUpgrade.EquipUpgradeCallback); it makes the weapon's model again
		Weapon = XComGameState_Item(`XCOMHISTORY.GetGameStateForObjectID(Upgrade.WeaponRef.ObjectID));
		Upgrade.UpdateSlots();
		Upgrade.WeaponStats.PopulateData(Weapon);
		Upgrade.ChangeActiveList(Upgrade.SlotsList, true);
		Upgrade.UpdateOwnerSoldier();
		if (Upgrade.CustomizeList.bIsInited)
		{
			Upgrade.UpdateCustomization(none);
		}
		SelectUpgrade(Upgrade, Entry);
	}
	else
	{
		UIInventory_Implants(Screen).PopulateData();
		Select(Screen, Entry);
	}
	for (i = 0; i < Shown.Length; i++)
	{
		Objects $= (i > 0 ? "," : "") $ Shown[i];
	}
	`log("follow: redraw" @ Entry.ScreenClass @ "objects=" $ Objects,, 'CoopFollow');
}

static function Close(UIScreen Screen)
{
	// the weapon lighting goes off as the screen closes (UIArmory_WeaponUpgrade.OnCancel)
	if (UIArmory_WeaponUpgrade(Screen) != none)
	{
		`XCOMGRI.DoRemoteEvent(UIArmory(Screen).DisableWeaponLightingEvent);
	}
	Screen.Movie.Stack.Pop(Screen);
}

static function bool Drive(string Cmd)
{
	local array<string> Parts;
	local UIScreen Top;
	local string Failure;

	Parts = SplitString(Cmd, " ", true);
	if (Parts.Length == 0 || `HQPRES == none)
	{
		return false;
	}
	Top = `SCREENSTACK.GetCurrentScreen();
	if (Parts[0] ~= "fopen" && Parts.Length > 1 && Parts[1] ~= "armory")
	{
		Failure = OpenArmory(Parts.Length > 2 ? int(Parts[2]) : 0);
	}
	else if (Parts[0] ~= "fopen" && Parts.Length > 1
		&& InStr("|loadout|promotion|implants|weaponupgrade|customize|", "|" $ Locs(Parts[1]) $ "|") != INDEX_NONE)
	{
		Failure = OpenFromMenu(Locs(Parts[1]));
	}
	else if (Parts[0] ~= "fselect" && Parts.Length > 1 && Top != none && Handles(Top.Class.Name))
	{
		Failure = DriveSelect(Top, int(Parts[1]));
	}
	else if (Parts[0] ~= "ftab" && Parts.Length > 1 && Parts[1] ~= "utility" && UIArmory_Loadout(Top) != none)
	{
		Failure = DriveTab(Top, UtilityRow(UIArmory_Loadout(Top)));
	}
	else if (Parts[0] ~= "ftab" && Parts.Length > 1 && Top != none && Handles(Top.Class.Name))
	{
		Failure = DriveTab(Top, int(Parts[1]));
	}
	else if (Parts[0] ~= "fequip" && Top != none && Top.Class == class'UIArmory_Loadout')
	{
		Failure = Equip(UIArmory_Loadout(Top));
	}
	else if (Parts[0] ~= "fupgrade" && UIArmory_WeaponUpgrade(Top) != none)
	{
		Failure = Upgrade(UIArmory_WeaponUpgrade(Top));
	}
	else
	{
		return false;
	}
	if (Failure != "")
	{
		`log("fdrive:" @ Cmd @ "failed:" @ Failure,, 'CoopFollow');
	}
	else
	{
		`log("fdrive:" @ Cmd @ "top=" $ `SCREENSTACK.GetCurrentScreen().Class.Name,, 'CoopFollow');
	}
	return true;
}

// True when PopulateData of the promotion screen ScreenClass writes a frame for Unit: it shows a popup once and
// flags it as seen (the new class popup, AWC abilities, the hero promotion screen, combat intelligence, the Psi
// Operative intro)
static function bool PromotionWrites(name ScreenClass, XComGameState_Unit Unit, XComGameState_HeadquartersXCom XComHQ)
{
	switch (ScreenClass)
	{
	case 'UIArmory_Promotion':
		return Unit.bNeedsNewClassPopup || Unit.NeedsAWCAbilityPopup();
	case 'UIArmory_PromotionHero':
		return (Unit.IsResistanceHero() && !XComHQ.bHasSeenHeroPromotionScreen)
			|| (Unit.GetRank() >= 2 && Unit.ComInt >= eComInt_Gifted && !XComHQ.bHasSeenCombatIntelligenceIntroPopup);
	case 'UIArmory_PromotionPsiOp':
		return Unit.GetRank() == 1 && !XComHQ.bHasSeenPsiOperativeIntroPopup;
	}
	return false;
}

// Fills Shown with the objects of Changed a soldier's Armory screen shows: the soldier and its items (Gear) and
// XComHQ (the items to equip, PCS, upgrades, shared ability points). True when the soldier or one of its items changed.
static function bool ShownChanges(const out array<int> Gear, int HQID, const out array<int> Changed,
	out array<int> Shown)
{
	local bool bGear;
	local int i;

	Shown.Length = 0;
	for (i = 0; i < Changed.Length; i++)
	{
		if (Gear.Find(Changed[i]) != INDEX_NONE)
		{
			bGear = true;
			Shown.AddItem(Changed[i]);
		}
		else if (Changed[i] == HQID)
		{
			Shown.AddItem(Changed[i]);
		}
	}
	return bGear;
}

// The soldier Screen shows: the PCS list shows the soldier of the Armory main menu below it
static function int SoldierOf(UIScreen Screen)
{
	local UIArmory_MainMenu MainMenu;

	if (UIArmory(Screen) != none)
	{
		return UIArmory(Screen).UnitReference.ObjectID;
	}
	MainMenu = UIArmory_MainMenu(`SCREENSTACK.GetScreen(class'UIArmory_MainMenu'));
	return MainMenu != none ? MainMenu.UnitReference.ObjectID : 0;
}

// The topmost screen of the stack whose class is ScreenClass
static function UIScreen StackScreen(name ScreenClass)
{
	local UIScreen Screen;

	foreach `SCREENSTACK.Screens(Screen)
	{
		if (Screen.Class.Name == ScreenClass)
		{
			return Screen;
		}
	}
	return none;
}

// Moves the Armory screens of the stack to soldier UnitID, as a soldier cycle on the topmost one does; false when
// only a reopen can. UIArmory.CycleToSoldier fills every Armory screen again: the main menu and the loadout take it
// (UIArmory_Loadout's own cycle adds only the re-equip of soldiers stripped on that screen, and the follower strips
// none). The weapon upgrade screen has its own cycle, as the base one would put a soldier's model on it. A promotion
// screen cycles through the opener that promotes.
static function bool Retarget(UIArmory Screen, int UnitID)
{
	local UIScreen Other;
	local StateObjectReference UnitRef;
	local bool bUpgrade;

	if (Screen.UnitReference.ObjectID == UnitID)
	{
		return true;
	}
	foreach `SCREENSTACK.Screens(Other)
	{
		if (Other.Class == class'UIArmory_WeaponUpgrade')
		{
			bUpgrade = true;
		}
		else if (UIArmory(Other) != none && Other.Class != class'UIArmory_MainMenu'
			&& Other.Class != class'UIArmory_Loadout')
		{
			return false;
		}
	}
	UnitRef.ObjectID = UnitID;
	if (bUpgrade)
	{
		class'UIArmory_WeaponUpgrade'.static.CycleToSoldier(UnitRef);
	}
	else
	{
		class'UIArmory'.static.CycleToSoldier(UnitRef);
	}
	return true;
}

static function SelectLoadout(UIArmory_Loadout Loadout, const out CoopFollow.FollowEntry Entry)
{
	local int Row;

	if (Entry.Tab != Loadout.EquippedList.SelectedIndex && Entry.Tab >= 0 && Entry.Tab < Loadout.EquippedList.ItemCount)
	{
		if (Loadout.ActiveList == Loadout.LockerList)
		{
			Loadout.ChangeActiveList(Loadout.EquippedList, true);
		}
		Loadout.EquippedList.SetSelectedIndex(Entry.Tab);
	}
	if (Entry.Extra == LIST_ITEMS && Loadout.ActiveList != Loadout.LockerList)
	{
		// a click on the slot (UIArmory_Loadout.OnItemClicked)
		Loadout.UpdateLockerList();
		Loadout.ChangeActiveList(Loadout.LockerList);
	}
	else if (Entry.Extra != LIST_ITEMS && Loadout.ActiveList == Loadout.LockerList)
	{
		// back out of the item list (UIArmory_Loadout.OnCancel)
		Loadout.ChangeActiveList(Loadout.EquippedList);
		Loadout.OnSelectionChanged(Loadout.EquippedList, Loadout.EquippedList.SelectedIndex);
	}
	if (Entry.Extra == LIST_ITEMS && Entry.SelectedID != 0)
	{
		Row = ListRow(Loadout.LockerList, Entry.SelectedID, '');
		if (Row != INDEX_NONE)
		{
			Loadout.LockerList.SetSelectedIndex(Row);
		}
	}
}

static function SelectUpgrade(UIArmory_WeaponUpgrade Upgrade, const out CoopFollow.FollowEntry Entry)
{
	local int Row;

	if (Upgrade.ActiveList == Upgrade.UpgradesList
		&& (Entry.Extra != LIST_ITEMS || Entry.Tab != Upgrade.SlotsList.SelectedIndex))
	{
		// back out of the upgrade list (UIArmory_WeaponUpgrade.OnCancel)
		Upgrade.ChangeActiveList(Upgrade.SlotsList);
	}
	if (Entry.Tab >= 0 && Entry.Tab < Upgrade.SlotsList.ItemCount)
	{
		Upgrade.SlotsList.SetSelectedIndex(Entry.Tab);
	}
	if (Entry.Extra == LIST_ITEMS && Upgrade.ActiveList != Upgrade.UpgradesList)
	{
		// a click on the slot (UIArmory_WeaponUpgrade.OnItemClicked)
		Upgrade.UpdateUpgrades();
		Upgrade.ChangeActiveList(Upgrade.UpgradesList);
	}
	if (Entry.Extra == LIST_ITEMS && Entry.SelectedTemplate != '')
	{
		Row = ListRow(Upgrade.UpgradesList, 0, Entry.SelectedTemplate);
		if (Row != INDEX_NONE)
		{
			Upgrade.UpgradesList.SetSelectedIndex(Row);
		}
	}
}

// Highlights rank row ListRow (-1: the class row) and its ability Ability (0 left, 1 right, -1 none), as the mouse
// over them does
static function HighlightPromotion(UIArmory_Promotion Promotion, int ListRow, int Ability)
{
	local UIArmory_PromotionItem Row;

	if (ListRow < 0)
	{
		// UIArmory_Promotion.OnClassRowMouseEvent
		Promotion.ClassRowItem.OnReceiveFocus();
		Promotion.PreviewRow(Promotion.List, INDEX_NONE);
		Row = Promotion.ClassRowItem;
	}
	else if (ListRow < Promotion.List.ItemCount)
	{
		Promotion.List.SetSelectedIndex(ListRow);
		Row = UIArmory_PromotionItem(Promotion.List.GetSelectedItem());
	}
	if (Row != none)
	{
		Row.SetSelectedAbility(Ability);
	}
}

// The column and row of the ability the hero promotion screen highlights; false when it highlights none
static function bool HeroHighlight(UIArmory_PromotionHero Hero, out int Column, out int Row)
{
	for (Column = 0; Column < Hero.Columns.Length; Column++)
	{
		for (Row = 0; Row < Hero.Columns[Column].AbilityIcons.Length; Row++)
		{
			if (Hero.Columns[Column].AbilityIcons[Row].bIsFocused)
			{
				return true;
			}
		}
	}
	Column = -1;
	Row = -1;
	return false;
}

// Highlights and previews the ability in Column and Row (-1: none), as the controller's column and ability moves do
// (UIArmory_PromotionHeroColumn.FocusIcon)
static function HighlightHero(UIArmory_PromotionHero Hero, int Column, int Row)
{
	local int i, j;

	for (i = 0; i < Hero.Columns.Length; i++)
	{
		for (j = 0; j < Hero.Columns[i].AbilityIcons.Length; j++)
		{
			if (Hero.Columns[i].AbilityIcons[j].bIsFocused && (i != Column || j != Row))
			{
				Hero.Columns[i].UnfocusIcon(j);
			}
		}
	}
	if (Column >= 0 && Column < Hero.Columns.Length && Row >= 0 && Row < Hero.Columns[Column].AbilityIcons.Length
		&& !Hero.Columns[Column].AbilityIcons[Row].bIsFocused)
	{
		Hero.m_iCurrentlySelectedColumn = Column;
		Hero.Columns[Column].m_iPanelIndex = Row;
		Hero.Columns[Column].FocusIcon(Row);
	}
}

// The row of List that shows item ItemID (loadout items, PCS) or upgrade Template; INDEX_NONE when no row does
static function int ListRow(UIList List, int ItemID, name Template)
{
	local UIArmory_LoadoutItem Item;
	local UIInventory_ListItem Implant;
	local UIArmory_WeaponUpgradeItem Upgrade;
	local int i;

	for (i = 0; i < List.ItemCount; i++)
	{
		Item = UIArmory_LoadoutItem(List.GetItem(i));
		Implant = UIInventory_ListItem(List.GetItem(i));
		Upgrade = UIArmory_WeaponUpgradeItem(List.GetItem(i));
		if ((Item != none && Item.ItemRef.ObjectID == ItemID) || (Implant != none && Implant.ItemRef.ObjectID == ItemID)
			|| (Upgrade != none && Upgrade.UpgradeTemplate != none && Upgrade.UpgradeTemplate.DataName == Template))
		{
			return i;
		}
	}
	return INDEX_NONE;
}

// "fopen armory n": the Armory main menu of soldier n, as a pick in the Armory's soldier list opens it
static function string OpenArmory(int Index)
{
	local array<XComGameState_Unit> Soldiers;

	if (`SCREENSTACK.GetScreen(class'UIArmory_MainMenu') != none)
	{
		return "UIArmory_MainMenu is open";
	}
	Soldiers = `XCOMHQ.GetSoldiers();
	if (Index < 0 || Index >= Soldiers.Length)
	{
		return "no soldier" @ Index;
	}
	`HQPRES.UIArmory_MainMenu(Soldiers[Index].GetReference());
	return "";
}

// "fopen <key>": what the main menu's choice opens for its soldier (UIArmory_MainMenu.OnAccept). The menu greys PCS
// and weapon upgrades out until the GTS and Modular Weapons; the steps open them regardless.
static function string OpenFromMenu(string Key)
{
	local XComHQPresentationLayer Pres;
	local UIArmory_MainMenu MainMenu;
	local XComGameState_Unit Unit;
	local array<XComGameState_Unit> Soldiers;

	Pres = `HQPRES;
	MainMenu = UIArmory_MainMenu(Pres.ScreenStack.GetScreen(class'UIArmory_MainMenu'));
	if (MainMenu == none)
	{
		Soldiers = `XCOMHQ.GetSoldiers();
		if (Soldiers.Length == 0)
		{
			return "no soldier";
		}
		Pres.UIArmory_MainMenu(Soldiers[0].GetReference());
		MainMenu = UIArmory_MainMenu(Pres.ScreenStack.GetScreen(class'UIArmory_MainMenu'));
	}
	if (Pres.ScreenStack.GetCurrentScreen() != MainMenu)
	{
		return "top is" @ Pres.ScreenStack.GetCurrentScreen().Class.Name;
	}
	Unit = MainMenu.GetUnit();
	switch (Key)
	{
	case "loadout":
		Pres.UIArmory_Loadout(MainMenu.UnitReference);
		break;
	case "promotion":
		// the menu's condition: the promotion screen needs a rank, a rank-up or an ability to pick
		if (Unit.GetRank() < 1 && !Unit.CanRankUpSoldier() && !Unit.HasAvailablePerksToAssign())
		{
			return "soldier" @ Unit.ObjectID @ "cannot be promoted";
		}
		Pres.UIArmory_Promotion(MainMenu.UnitReference);
		break;
	case "implants":
		Pres.UIInventory_Implants();
		break;
	case "weaponupgrade":
		MainMenu.ReleasePawn();
		Pres.UIArmory_WeaponUpgrade(MainMenu.UnitReference);
		break;
	case "customize":
		Pres.UICustomize_Menu(Unit, MainMenu.ActorPawn);
		break;
	}
	return "";
}

// "fselect n" on the holder's top screen
static function string DriveSelect(UIScreen Top, int N)
{
	local UIArmory_Loadout Loadout;
	local UIArmory_WeaponUpgrade Upgrade;
	local UIArmory_Promotion Promotion;
	local UIArmory_PromotionHero Hero;
	local UIList List;
	local array<XComGameState_Unit> Soldiers;
	local int Column, Row;

	Loadout = UIArmory_Loadout(Top);
	Upgrade = UIArmory_WeaponUpgrade(Top);
	Promotion = UIArmory_Promotion(Top);
	Hero = UIArmory_PromotionHero(Top);
	if (Hero != none)
	{
		HeroHighlight(Hero, Column, Row);
		Column = Max(Column, 0);
		if (N < 0 || N >= Hero.Columns[Column].AbilityIcons.Length)
		{
			return "no ability row" @ N;
		}
		HighlightHero(Hero, Column, N);
		return "";
	}
	if (Promotion != none)
	{
		if (N < 0 || N >= Promotion.List.ItemCount)
		{
			return "no rank row" @ N;
		}
		HighlightPromotion(Promotion, N, Promotion.SelectedAbilityIndex);
		return "";
	}
	if (Loadout != none && Loadout.ActiveList == Loadout.LockerList)
	{
		List = Loadout.LockerList;
	}
	else if (Upgrade != none && Upgrade.ActiveList == Upgrade.UpgradesList)
	{
		List = Upgrade.UpgradesList;
	}
	else if (UIInventory_Implants(Top) != none)
	{
		List = UIInventory_Implants(Top).List;
	}
	if (List != none)
	{
		if (N < 0 || N >= List.ItemCount)
		{
			return "no row" @ N;
		}
		List.SetSelectedIndex(N);
		return "";
	}
	Soldiers = `XCOMHQ.GetSoldiers();
	if (N < 0 || N >= Soldiers.Length)
	{
		return "no soldier" @ N;
	}
	// the screen's own cycle, as its next and previous soldier buttons call it
	UIArmory(Top).CycleToSoldier(Soldiers[N].GetReference());
	return "";
}

// "ftab utility": the loadout's first utility slot, wherever the soldier's rank puts it (a rookie has no secondary
// weapon slot); -1 when it has none
static function int UtilityRow(UIArmory_Loadout Loadout)
{
	local UIArmory_LoadoutItem Item;
	local int i;

	if (Loadout.ActiveList == Loadout.LockerList)
	{
		Loadout.OnCancel();
	}
	for (i = 0; i < Loadout.EquippedList.ItemCount; i++)
	{
		Item = UIArmory_LoadoutItem(Loadout.EquippedList.GetItem(i));
		if (Item != none && Item.EquipmentSlot == eInvSlot_Utility)
		{
			return i;
		}
	}
	return -1;
}

// "ftab n" on the holder's top screen
static function string DriveTab(UIScreen Top, int N)
{
	local UIArmory_Loadout Loadout;
	local UIArmory_WeaponUpgrade Upgrade;
	local UIArmory_Promotion Promotion;
	local UIArmory_PromotionHero Hero;
	local int Column, Row;

	Loadout = UIArmory_Loadout(Top);
	Upgrade = UIArmory_WeaponUpgrade(Top);
	Promotion = UIArmory_Promotion(Top);
	Hero = UIArmory_PromotionHero(Top);
	if (Loadout != none)
	{
		if (Loadout.ActiveList == Loadout.LockerList)
		{
			Loadout.OnCancel();
		}
		if (N < 0 || N >= Loadout.EquippedList.ItemCount)
		{
			return "no slot" @ N;
		}
		Loadout.EquippedList.SetSelectedIndex(N);
		Loadout.OnItemClicked(Loadout.EquippedList, N);
		return Loadout.ActiveList == Loadout.LockerList ? "" : "slot" @ N @ "cannot be edited";
	}
	if (Upgrade != none)
	{
		if (Upgrade.ActiveList == Upgrade.UpgradesList)
		{
			Upgrade.OnCancel();
		}
		if (N < 0 || N >= Upgrade.SlotsList.ItemCount)
		{
			return "no slot" @ N;
		}
		Upgrade.SlotsList.SetSelectedIndex(N);
		Upgrade.OnItemClicked(Upgrade.SlotsList, N);
		return Upgrade.ActiveList == Upgrade.UpgradesList ? "" : "slot" @ N @ "cannot be upgraded";
	}
	if (Hero != none)
	{
		HeroHighlight(Hero, Column, Row);
		if (N < 0 || N >= Hero.Columns.Length)
		{
			return "no column" @ N;
		}
		HighlightHero(Hero, N, Max(Row, 0));
		return "";
	}
	if (Promotion != none)
	{
		if (N != 0 && N != 1)
		{
			return "no ability" @ N;
		}
		HighlightPromotion(Promotion, Promotion.List.SelectedIndex, N);
		return "";
	}
	return "no tabs on" @ Top.Class.Name;
}

// "fupgrade": the first slot's list of upgrades opens, and its first upgrade is attached as a click and a "Yes" on the
// confirm dialog do (UIArmory_WeaponUpgrade.OnItemClicked, EquipUpgradeCallback)
static function string Upgrade(UIArmory_WeaponUpgrade Screen)
{
	if (Screen.ActiveList == Screen.SlotsList)
	{
		Screen.SlotsList.SetSelectedIndex(0);
		Screen.OnItemClicked(Screen.SlotsList, 0);
	}
	if (Screen.ActiveList != Screen.UpgradesList)
	{
		return "slot 0 cannot be upgraded";
	}
	if (Screen.UpgradesList.ItemCount == 0)
	{
		return "no upgrade in the list";
	}
	Screen.UpgradesList.SetSelectedIndex(0);
	Screen.EquipUpgradeCallback('eUIAction_Accept');
	return "";
}

// "fequip": in the selected slot, the first item of its list with another template than the equipped one (else the
// first one) the player can pick, picked as a click on it does (UIArmory_Loadout.OnItemClicked)
static function string Equip(UIArmory_Loadout Loadout)
{
	local UIArmory_LoadoutItem Item;
	local X2ItemTemplate Equipped;
	local int i, Row;

	if (Loadout.ActiveList != Loadout.LockerList)
	{
		Loadout.OnItemClicked(Loadout.EquippedList, Loadout.EquippedList.SelectedIndex);
	}
	if (Loadout.ActiveList != Loadout.LockerList)
	{
		return "slot" @ Loadout.EquippedList.SelectedIndex @ "cannot be edited";
	}
	Item = UIArmory_LoadoutItem(Loadout.EquippedList.GetSelectedItem());
	Equipped = Item != none ? Item.ItemTemplate : none;
	Row = INDEX_NONE;
	for (i = 0; i < Loadout.LockerList.ItemCount; i++)
	{
		Item = UIArmory_LoadoutItem(Loadout.LockerList.GetItem(i));
		if (Item == none || Item.IsDisabled)
		{
			continue;
		}
		if (Item.ItemTemplate != Equipped)
		{
			Row = i;
			break;
		}
		if (Row == INDEX_NONE)
		{
			Row = i;
		}
	}
	if (Row == INDEX_NONE)
	{
		Loadout.OnCancel();
		return "no other item for slot" @ Loadout.EquippedList.SelectedIndex;
	}
	Loadout.LockerList.SetSelectedIndex(Row);
	Loadout.OnItemClicked(Loadout.LockerList, Row);
	return "";
}
