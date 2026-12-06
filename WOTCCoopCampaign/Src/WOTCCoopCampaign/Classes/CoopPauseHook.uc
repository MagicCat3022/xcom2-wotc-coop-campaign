//---------------------------------------------------------------------------------------
//  FILE:    CoopPauseHook.uc
//  PURPOSE: The pause menu's "Co-op" item (UIScreenListener_CoopPauseMenu.AddCoopItem). The menu picks its items by
//           index (UIPauseMenu.OnChildClicked, a switch over its m_opt indices), so the item is one more row of its
//           list, its indices past the row moved down by one, and a hook between the list and the menu: the list calls
//           its OnItemClicked (a click) and OnItemDoubleClicked (a double click) delegates, which the menu sets once
//           when it starts. The hook keeps the menu's own delegates and calls them for every row but the Co-op one,
//           which opens the co-op screen (CoopLobbyScreen).
//           Enter, Space and the pad's A go to the menu's OnUnrealCommand, which calls its OnChildClicked with the
//           selected index before the list hears of the key: on the Co-op row its switch finds no item and warns
//           "Pause menu cannot accept an unexpected index". The hook takes those keys first, as the input's raw handler
//           (XComInputBase.RawInputListener, which sees a key before the UI does), while the menu is the top screen with
//           the Co-op row selected. The handler it stands in for (the chat window's) gets every other key, and gets
//           its place back when the menu goes (UIPanel.AddOnRemovedDelegate).
//           A plain Object; the list's delegates and the input's handler keep it alive.
//---------------------------------------------------------------------------------------
class CoopPauseHook extends Object;

const ITEM_NAME = 'CoopPauseItem';

var UIPauseMenu Menu;
var delegate<UIList.OnItemSelectedCallback> MenuClicked;
var delegate<UIList.OnItemSelectedCallback> MenuDoubleClicked;
var XComInputBase Input;
var delegate<XComInputBase.RawInputHandler> OtherKeys;    // the input's raw handler before the hook's

// The "Co-op" row of Menu's list, before Exit (the game's Exit to Main Menu): the row goes in last and every row after
// it moves under it; then the menu's indices from there on move down by one.
static function AddCoopItem(UIPauseMenu Menu)
{
	local CoopPauseHook Hook;
	local UIListItemString Item;
	local int At, Moves;

	if (IndexIn(Menu.List) != INDEX_NONE)
	{
		return;
	}
	At = Menu.m_optExitGame >= 0 ? Menu.m_optExitGame : Menu.List.GetItemCount();
	Item = UIListItemString(Menu.List.CreateItem());
	Item.InitPanel(ITEM_NAME);
	Item.SetText("Co-op");
	for (Moves = Menu.List.GetItemCount() - 1 - At; Moves > 0; Moves--)
	{
		Menu.List.MoveItemToBottom(Menu.List.GetItem(At));
	}
	Shift(Menu.m_optSave, At);
	Shift(Menu.m_optLoad, At);
	Shift(Menu.m_optRestart, At);
	Shift(Menu.m_optChangeDifficulty, At);
	Shift(Menu.m_optViewSecondWave, At);
	Shift(Menu.m_optControllerMap, At);
	Shift(Menu.m_optOptions, At);
	Shift(Menu.m_optExitGame, At);
	Shift(Menu.m_optQuitGame, At);
	Menu.MAX_OPTIONS++;     // the arrows go round the menu's MAX_OPTIONS rows

	Hook = new class'CoopPauseHook';
	Hook.Menu = Menu;
	Hook.MenuClicked = Menu.List.OnItemClicked;
	Hook.MenuDoubleClicked = Menu.List.OnItemDoubleClicked;
	Menu.List.OnItemClicked = Hook.OnClicked;
	Menu.List.OnItemDoubleClicked = Hook.OnDoubleClicked;
	Hook.TakeKeys();
	`log("pause menu: Co-op item added at" @ At $ ", rows" @ Menu.List.GetItemCount(),, 'CoopMenu');
}

// An index of the menu past the new row's place moves down by one; an item the menu does not have (-1) stays.
static function Shift(out int Option, int At)
{
	if (Option >= At)
	{
		Option++;
	}
}

// The Co-op row's index in List; INDEX_NONE when it has none.
static function int IndexIn(UIList List)
{
	local int i;

	for (i = 0; i < List.GetItemCount(); i++)
	{
		if (List.GetItem(i).MCName == ITEM_NAME)
		{
			return i;
		}
	}
	return INDEX_NONE;
}

// The test harness (@pausepick Co-op) and a click: true when ItemIndex is the Co-op row, which opened the screen.
function bool PickCoop(UIList ContainerList, int ItemIndex)
{
	if (ItemIndex == INDEX_NONE || ItemIndex != IndexIn(ContainerList))
	{
		return false;
	}
	Menu.Movie.Pres.PlayUISound(eSUISound_MenuSelect);
	Menu.SetSelected(ContainerList, ItemIndex);
	`log("pause menu: Co-op picked",, 'CoopMenu');
	class'CoopLobbyScreen'.static.Open();
	return true;
}

function OnClicked(UIList ContainerList, int ItemIndex)
{
	if (!PickCoop(ContainerList, ItemIndex) && MenuClicked != none)
	{
		MenuClicked(ContainerList, ItemIndex);
	}
}

function OnDoubleClicked(UIList ContainerList, int ItemIndex)
{
	if (!PickCoop(ContainerList, ItemIndex) && MenuDoubleClicked != none)
	{
		MenuDoubleClicked(ContainerList, ItemIndex);
	}
}

// The input's raw handler while the menu lives: OnRawKey in place of the one there (OtherKeys), until the menu goes.
function TakeKeys()
{
	Input = XComInputBase(Menu.PC.PlayerInput);
	if (Input == none)
	{
		return;
	}
	OtherKeys = Input.RawInputListener;
	Input.RawInputListener = OnRawKey;
	Menu.AddOnRemovedDelegate(OnMenuRemoved);
}

// The menu goes: the handler that was there before gets its place back, unless another one took it since.
function OnMenuRemoved(UIPanel Panel)
{
	local delegate<XComInputBase.RawInputHandler> Mine;

	Mine = OnRawKey;
	if (Input != none && Input.RawInputListener == Mine)
	{
		Input.RawInputListener = OtherKeys;
	}
}

// Enter, Space and the pad's A on the Co-op row while the menu is the top screen: the press and the release are the
// hook's (the menu acts on the release, and a press it never sees would leave the input waiting for its release), and
// the release opens the co-op screen. Every other key goes to the handler that was there before.
function bool OnRawKey(Name Key, int ActionMask, bool bCtrl, bool bAlt, bool bShift)
{
	if ((Key == 'Enter' || Key == 'SpaceBar' || Key == 'XboxTypeS_A') && Menu != none
		&& Menu.Movie.Stack.GetCurrentScreen() == Menu && Menu.m_iCurrentSelection == IndexIn(Menu.List))
	{
		if ((ActionMask & class'UIUtilities_Input'.const.FXS_ACTION_RELEASE) != 0)
		{
			`log("pause menu: the Co-op item took" @ Key,, 'CoopMenu');
			PickCoop(Menu.List, Menu.m_iCurrentSelection);
		}
		return true;
	}
	return OtherKeys != none && OtherKeys(Key, ActionMask, bCtrl, bAlt, bShift);
}
