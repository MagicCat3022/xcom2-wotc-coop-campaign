//---------------------------------------------------------------------------------------
//  FILE:    CoopLootRecoveredView.uc
//  PURPOSE: Guest: the game's loot recovered screen after the line-up (CoopAfterActionView), read-only, with the
//           host's loot. The game's screen writes: it opens the caches in the loot, plays and marks the loot's
//           narratives, triggers the loot's events, puts the loot in the inventory (AddLootToInventory, which empties
//           XComHQ.LootRecovered) and submits "Post Mission Loot UI Sequence Hook" at its close. Here the list comes from
//           the host's campaign (LootHQ): the newest XComHQ since the return that still holds the loot, so the caches show
//           opened once the host opened them. The close opens the rewards recap (CoopRewardsRecapView) where the host's
//           game opens it, else ends the sequence (CoopDebrief.Finish); the research the loot unlocks is the host's
//           screen.
//---------------------------------------------------------------------------------------
class CoopLootRecoveredView extends UIInventory_LootRecovered;

// UIInventory_LootRecovered.PopulateData's list, with nothing written
simulated function PopulateData()
{
	local XComGameState_HeadquartersXCom Loot;
	local XComGameState_BattleData BattleData;
	local XComGameState_Item ItemState;
	local X2ItemTemplate ItemTemplate;
	local UIInventory_ListItem ListItem;
	local UIInventory_HeaderListItem HeaderListItem;
	local array<XComGameState_Item> ObjectiveItems, Artifacts, LootItems, AutoLoot;
	local StateObjectReference Ref;
	local int i;

	List.ClearItems();
	PopulateItemCard();
	XComHQ = class'CoopDebrief'.static.ReturnHQ();    // the mission, for the VIP panel (InitScreen)
	Loot = LootHQ();
	BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	foreach Loot.LootRecovered(Ref)
	{
		ItemState = XComGameState_Item(History.GetGameStateForObjectID(Ref.ObjectID));
		if (ItemState == none || ItemState.GetMyTemplate().HideInLootRecovered)
		{
			continue;
		}
		ItemTemplate = ItemState.GetMyTemplate();
		if ((ItemTemplate.ItemCat == 'goldenpath' || ItemTemplate.ItemCat == 'quest') && X2EquipmentTemplate(ItemTemplate) == none)
		{
			ObjectiveItems.AddItem(ItemState);
		}
		else if (ItemTemplate.IsObjectiveItemFn != none && ItemTemplate.IsObjectiveItemFn())
		{
			ObjectiveItems.AddItem(ItemState);
		}
		else if (BattleData.CarriedOutLootBucket.Find(ItemState.GetMyTemplateName()) != INDEX_NONE)
		{
			LootItems.AddItem(ItemState);
		}
		else if (BattleData.AutoLootBucket.Find(ItemState.GetMyTemplateName()) != INDEX_NONE)
		{
			AutoLoot.AddItem(ItemState);
		}
		else
		{
			Artifacts.AddItem(ItemState);
		}
	}
	if (ObjectiveItems.Length > 0)
	{
		HeaderListItem = Spawn(class'UIInventory_HeaderListItem', List.ItemContainer);
		HeaderListItem.InitHeaderItem(class'UIUtilities_Image'.const.LootIcon_Objectives, m_strObjectiveItemsRecovered);
		HeaderListItem.DisableNavigation();
		foreach ObjectiveItems(ItemState)
		{
			AddLootItem(ItemState);
		}
	}
	if (LootItems.Length > 0)
	{
		HeaderListItem = Spawn(class'UIInventory_HeaderListItem', List.ItemContainer);
		HeaderListItem.InitHeaderItem(class'UIUtilities_Image'.const.LootIcon_Loot, m_strLootRecovered);
		HeaderListItem.DisableNavigation();
		foreach LootItems(ItemState)
		{
			AddLootItem(ItemState);
		}
	}
	foreach AutoLoot(ItemState)
	{
		Artifacts.AddItem(ItemState);
	}
	if (Artifacts.Length > 0)
	{
		HeaderListItem = Spawn(class'UIInventory_HeaderListItem', List.ItemContainer);
		HeaderListItem.InitHeaderItem(class'UIUtilities_Image'.const.LootIcon_Artifacts, m_strArtifactRecovered,
			BattleData.AllTacticalObjectivesCompleted() ? m_strArtifactRecoveredSweep : m_strArtifactRecoveredEvac);
		HeaderListItem.DisableNavigation();
		foreach Artifacts(ItemState)
		{
			AddLootItem(ItemState);
		}
	}
	SetCategory(List.ItemCount == 0 ? m_strNoLoot : "");
	for (i = 0; i < List.ItemCount; i++)
	{
		ListItem = UIInventory_ListItem(List.GetItem(i));
		if (ListItem != none && ListItem.bIsNavigable)
		{
			List.SetSelectedItem(ListItem);
			PopulateItemCard(ListItem.ItemTemplate, ListItem.ItemRef);
			break;
		}
	}
	`XSTRATEGYSOUNDMGR.PlaySoundEvent("LootMenu_LootPickup");
	`log("loot: up from XComHQ of frame" @ Loot.GetParentGameState().HistoryIndex $ ":" @ ListText(self),, 'CoopDebrief');
}

// "2 items: Sectoid Corpse x1, Alien Alloys x4" (the list's items, the headers left out) for the log: tests/test_debrief.py
// compares a guest's line with the host's (CoopExperiments.AfterAction)
static function string ListText(UIInventory_LootRecovered Loot)
{
	local UIInventory_ListItem Item;
	local string Out;
	local int i, Count;

	for (i = 0; i < Loot.List.ItemCount; i++)
	{
		Item = UIInventory_ListItem(Loot.List.GetItem(i));
		if (Item != none && Item.ItemTemplate != none)
		{
			Out $= (Count == 0 ? "" : ", ") $ Item.ItemTemplate.GetItemFriendlyName() @ "x" $ Item.Quantity;
			Count++;
		}
	}
	return Count @ "items" $ (Count > 0 ? ":" @ Out : "");
}

// The newest XComHQ since the return's strategy start that still holds the mission's loot: the host's game opens the
// caches in it and then empties it into the inventory. The oldest one since the start when no later one holds any.
// Each older version is read by its history index: GetPreviousGameStateForObject gave none on guests, whose history
// is the host's campaign (it does not cross the history's archive boundary, SDK/XComGameStateHistory.uc:399-405; runs of
// 2026-12-08: "Accessed None 'HQ' in CoopLootRecoveredView:LootHQ").
static function XComGameState_HeadquartersXCom LootHQ()
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom HQ, Older;
	local int Start;

	History = `XCOMHISTORY;
	Start = History.FindStartStateIndex();
	HQ = `XCOMHQ;
	while (HQ.LootRecovered.Length == 0 && HQ.GetParentGameState() != none && HQ.GetParentGameState().HistoryIndex > Start)
	{
		Older = XComGameState_HeadquartersXCom(History.GetGameStateForObjectID(HQ.ObjectID,, HQ.GetParentGameState().HistoryIndex - 1));
		if (Older == none)
		{
			break;
		}
		HQ = Older;
	}
	return HQ;
}

// UIInventory_LootRecovered.CloseScreen, less its frame and the research screen
simulated function CloseScreen()
{
	local XComHQPresentationLayer Pres;
	local SkeletalMeshActor Dropship;

	Pres = `HQPRES;
	super(UIInventory).CloseScreen();
	if (VIPPanel != none)
	{
		VIPPanel.Cleanup();
	}
	`XCOMGRI.DoRemoteEvent('CIN_UnhideArmoryStaff');
	foreach AllActors(class'SkeletalMeshActor', Dropship)
	{
		if (Dropship.Tag == 'AvengerSideView_Dropship')
		{
			Dropship.SetHidden(false);
		}
	}
	`log("loot: closed by the player",, 'CoopDebrief');
	if (class'CoopRewardsRecapView'.static.Follows(XComGameState_MissionSite(History.GetGameStateForObjectID(XComHQ.MissionRef.ObjectID))))
	{
		Pres.ScreenStack.Push(Pres.Spawn(class'CoopRewardsRecapView', Pres), Pres.Get3DMovie());
	}
	else
	{
		class'CoopDebrief'.static.Finish("loot recovered");
	}
}
