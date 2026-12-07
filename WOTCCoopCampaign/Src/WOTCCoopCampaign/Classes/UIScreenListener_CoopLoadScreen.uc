//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopLoadScreen.uc
//  PURPOSE: The Load screen tags each save of a co-op campaign with "CO-OP" and the players who joined it
//           (CoopSaveTags). An entry fills its text once its Flash clip is ready (UISaveLoadGameListItem.OnInit), and
//           the list is built again after a delete, so a timer on the screen tags each entry once it is ready. Only the
//           text an entry shows changes: the screen loads the save from its own list.
//           A listener is its class's default object, which outlives every map: the screen and its entries are
//           actors of the map, so they are dropped when the map unloads (ForgetWorld), or the map is never collected.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopLoadScreen extends UIScreenListener;

var UILoadGame LoadScreen;
var array<UISaveLoadGameListItem> Done;

event OnInit(UIScreen Screen)
{
	if (UILoadGame(Screen) == none)
	{
		return;
	}
	LoadScreen = UILoadGame(Screen);
	Done.Length = 0;
	Screen.SetTimer(0.2f, true, nameof(TagEntries), self);
}

event OnRemoved(UIScreen Screen)
{
	if (Screen == LoadScreen)
	{
		LoadScreen = none;
		Done.Length = 0;
	}
}

// CoopWorldCleanup: the map unloads, the Load screen of a load started from it among others. Returns how many of the
// map's actors this listener held.
function int ForgetWorld()
{
	local int Held;

	Held = Done.Length + (LoadScreen != none ? 1 : 0);
	LoadScreen = none;
	Done.Length = 0;
	return Held;
}

function TagEntries()
{
	local UISaveLoadGameListItem Item;
	local OnlineSaveGame Save;
	local string Description;

	if (LoadScreen == none)
	{
		return;
	}
	foreach LoadScreen.m_arrListItems(Item)
	{
		if (Item == none || !Item.bIsInited || Done.Find(Item) != INDEX_NONE)
		{
			continue;
		}
		Done.AddItem(Item);
		Save = Item.SaveGame;
		if (Save.SaveGames.Length == 0)
		{
			continue;
		}
		Description = class'CoopSaveTags'.static.TaggedDescription(class'CoopSaveTags'.default.Campaigns,
			class'CoopSaveTags'.default.CoopSaves, Save.Filename, Save.SaveGames[0].SaveGameHeader);
		if (Description == "")
		{
			continue;
		}
		Save.SaveGames[0].SaveGameHeader.Description = Description;
		Item.UpdateData(Save);
		// UpdateData clears the entry's highlight
		if (Item.Index == LoadScreen.m_iCurrentSelection)
		{
			Item.ShowHighlight();
		}
		`log("load screen: tagged" @ Save.Filename $ ":" @ Repl(Description, "\n", " | "),, 'CoopMenu');
	}
}

defaultproperties
{
	ScreenClass = none;
}
