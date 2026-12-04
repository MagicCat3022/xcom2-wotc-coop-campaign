//---------------------------------------------------------------------------------------
//  FILE:    CoopOwnerHook.uc
//  PURPOSE: Stands between the Armory's list and the screen for the owner row (CoopOwnerRow): the list calls its
//           OnItemClicked and OnSelectionChanged delegates, which UIArmory_MainMenu sets once when the screen starts and
//           keeps through every rebuild of the rows. One hook per list keeps the screen's own delegates and calls them
//           for every row but the owner row. A click on the owner row gives the soldier to the next owner. Selecting it
//           writes its description, which the screen's own handler would blank (it knows only its own eight rows).
//           A plain Object; the list's delegates keep it alive.
//---------------------------------------------------------------------------------------
class CoopOwnerHook extends Object;

var UIList List;
var delegate<UIList.OnItemSelectedCallback> ScreenClicked;
var delegate<UIList.OnItemSelectedCallback> ScreenSelected;

// Puts a hook between Armory's list and the screen's own handlers.
static function CoopOwnerHook Install(UIArmory_MainMenu Armory)
{
	local CoopOwnerHook Hook;

	Hook = new class'CoopOwnerHook';
	Hook.List = Armory.List;
	Hook.ScreenClicked = Armory.List.OnItemClicked;
	Hook.ScreenSelected = Armory.List.OnSelectionChanged;
	Armory.List.OnItemClicked = Hook.OnClicked;
	Armory.List.OnSelectionChanged = Hook.OnSelected;
	return Hook;
}

function bool IsOwnerRow(int ItemIndex)
{
	return List != none && ItemIndex >= 0 && CoopOwnerRow(List.GetItem(ItemIndex)) != none;
}

function OnClicked(UIList ContainerList, int ItemIndex)
{
	if (IsOwnerRow(ItemIndex))
	{
		CoopOwnerRow(List.GetItem(ItemIndex)).Change(1);
		return;
	}
	if (ScreenClicked != none)
	{
		ScreenClicked(ContainerList, ItemIndex);
	}
}

function OnSelected(UIList ContainerList, int ItemIndex)
{
	local UIArmory Armory;

	if (IsOwnerRow(ItemIndex))
	{
		Armory = UIArmory(List.Screen);
		if (Armory != none)
		{
			Armory.MC.ChildSetString("descriptionText", "htmlText",
				class'UIUtilities_Text'.static.AddFontInfo(class'CoopOwnerRow'.static.Describe(class'CoopRole'.static.IsHost()), Armory.bIsIn3D));
		}
		return;
	}
	if (ScreenSelected != none)
	{
		ScreenSelected(ContainerList, ItemIndex);
	}
}
