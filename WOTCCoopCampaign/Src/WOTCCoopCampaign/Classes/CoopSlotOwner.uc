//---------------------------------------------------------------------------------------
//  FILE:    CoopSlotOwner.uc
//  PURPOSE: The owner of one soldier's slot in Squad Select: the player's name in the player's colour on a framed
//           backing, a child of the slot's list item (UISquadSelect_ListItem), a tab under the card's stat bars at
//           the card's left edge, so that it stands with the soldier it belongs to. The tab is narrower than the card:
//           the game's Build Items button stands under the first card and its Launch button under the last, when
//           six slots show. The slot is the item's own squad index (SlotIndex), whatever place
//           the screen gives it.
//           The host's strip is a choice, "< ANN >": a click on the left half gives the slot to the previous player
//           and a click on the right half to the next one (CoopHostActions.AssignSquadSlot, one ordinary frame). The
//           host's keys, Page Up and Page Down and the pad's right stick, act on the focused slot (CoopHeadquartersInput,
//           Step): the slot list reads Left and Right itself to move between the soldiers. A guest sees the name alone.
//           Made and kept by UIScreenListener_CoopSquadAssign.
//---------------------------------------------------------------------------------------
class CoopSlotOwner extends UIPanel;

const STRIP_Y = 358;       // item-relative: under the card's stat bars
const STRIP_W = 186;
const STRIP_H = 26;
const NAME_Y = -1;
const NAME_SIZE = 18;
const ARROW_COLOUR = "9ACBCB";    // the panel header's cyan (CoopPanelStyle.LABEL_COLOUR)
const HOVER_COLOUR = "FFFFFF";
const HINT = "Click an arrow, or press Page Up or Page Down, to change who plays this soldier.";

var int SquadIndex;
var UIBGBox Back;
var UIText NameText;
var UIPanel PrevHit, NextHit;     // the host's click areas: the strip's left and right halves, drawn by nothing
var bool bHost, bPrevHover, bNextHover;

simulated function CoopSlotOwner InitStrip(int Index)
{
	SquadIndex = Index;
	InitPanel(name("CoopSlotOwner" $ Index));
	SetPosition(0, STRIP_Y);
	Back = class'CoopPanelStyle'.static.Frame(self, name("CoopSlotBack" $ Index), 0, 0, STRIP_W, STRIP_H);
	NameText = Spawn(class'UIText', self);
	NameText.bAnimateOnInit = false;
	NameText.bIsNavigable = false;
	NameText.InitText(name("CoopSlotName" $ Index));
	NameText.SetPosition(0, NAME_Y);
	NameText.SetWidth(STRIP_W);
	NameText.AddOnInitDelegate(OnNameInited);
	bHost = class'CoopRole'.static.IsHost();
	if (bHost)
	{
		PrevHit = HitArea(name("CoopSlotPrev" $ Index), 0, STRIP_W / 2, OnPrevMouse);
		NextHit = HitArea(name("CoopSlotNext" $ Index), STRIP_W / 2, STRIP_W / 2, OnNextMouse);
		PrevHit.SetTooltipText(HINT,,, 10,,,, 0.0f);
		NextHit.SetTooltipText(HINT,,, 10,,,, 0.0f);
	}
	return self;
}

// A click area of the strip at X, W wide: a clear pixel of the game's clip that takes the mouse.
simulated function UIPanel HitArea(name AreaName, float X, float W, delegate<UIPanel.OnMouseEventDelegate> Mouse)
{
	local UIPanel Area;

	Area = Spawn(class'UIPanel', self);
	Area.bAnimateOnInit = false;
	Area.bIsNavigable = false;
	Area.InitPanel(AreaName, class'UIUtilities_Controls'.const.MC_GenericPixel);
	Area.SetPosition(X, 0);
	Area.SetSize(W, STRIP_H);
	Area.SetAlpha(0);
	Area.ProcessMouseEvents(Mouse);
	return Area;
}

// The next (Dir 1) or the previous (Dir -1) player of Players, going round.
static function int Step(int Current, int Dir, int Players)
{
	Players = Clamp(Players, 1, class'XComGameState_CoopCampaign'.const.MAX_PLAYERS);
	return ((Current + Dir) % Players + Players) % Players;
}

// The strip's text as Flash HTML: the owner's name in capitals and in their colour, with the arrows of a choice
// at the host (HoverDir -1 or 1: the arrow under the mouse is white).
static function string NameHtml(int Slot, bool bChoice, int HoverDir)
{
	local string Shown, Html;

	Shown = class'CoopChat'.static.Escape(Caps(class'CoopRoster'.static.ShortName(Slot)));
	Html = "<font color='#" $ class'CoopUnitFlag'.static.OwnerColor(Slot) $ "'>" $ Shown $ "</font>";
	if (bChoice)
	{
		Html = "<font color='#" $ (HoverDir < 0 ? HOVER_COLOUR : ARROW_COLOUR) $ "'>&lt;</font>  " $ Html
			$ "  <font color='#" $ (HoverDir > 0 ? HOVER_COLOUR : ARROW_COLOUR) $ "'>&gt;</font>";
	}
	return class'CoopPanelStyle'.static.Styled(Html, NAME_SIZE, "FFFFFF", true, "CENTER");
}

simulated function int OwnerSlot()
{
	local XComGameState_CoopCampaign Coop;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	return Coop != none ? Coop.OwnerOfSquadSlot(SquadIndex) : class'XComGameState_CoopCampaign'.const.SLOT_HOST;
}

// What the strip reads as a player does: "ANN" for a guest, "< ANN >" for the host (Flash HTML).
static function string Plain(int Slot, bool bChoice)
{
	local string Shown;

	Shown = class'CoopChat'.static.Escape(Caps(class'CoopRoster'.static.ShortName(Slot)));
	return bChoice ? "&lt; " $ Shown $ " &gt;" : Shown;
}

simulated function string Describe()
{
	return Plain(OwnerSlot(), bHost);
}

simulated function OnNameInited(UIPanel Panel)
{
	Refresh();
}

// Writes the owner's name, once the text's clip exists.
simulated function Refresh()
{
	local int Hover;

	if (!NameText.bIsInited)
	{
		return;
	}
	Hover = bPrevHover ? -1 : (bNextHover ? 1 : 0);
	NameText.SetHtmlText(NameHtml(OwnerSlot(), bHost, Hover));
}

// The slot goes to the next (Dir 1) or the previous (Dir -1) player. Only the host changes it.
simulated function Change(int Dir)
{
	local XComGameState_CoopCampaign Coop;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	if (Coop == none || !bHost)
	{
		return;
	}
	if (class'CoopHostActions'.static.AssignSquadSlot(SquadIndex, Step(Coop.OwnerOfSquadSlot(SquadIndex), Dir, Coop.PlayerCount)))
	{
		Refresh();
	}
}

simulated function OnPrevMouse(UIPanel Panel, int Cmd)
{
	HandleMouse(Cmd, -1);
}

simulated function OnNextMouse(UIPanel Panel, int Cmd)
{
	HandleMouse(Cmd, 1);
}

simulated function HandleMouse(int Cmd, int Dir)
{
	switch (Cmd)
	{
	case class'UIUtilities_Input'.const.FXS_L_MOUSE_UP:
		Change(Dir);
		break;
	case class'UIUtilities_Input'.const.FXS_L_MOUSE_IN:
	case class'UIUtilities_Input'.const.FXS_L_MOUSE_OVER:
		SetHover(Dir, true);
		break;
	case class'UIUtilities_Input'.const.FXS_L_MOUSE_OUT:
	case class'UIUtilities_Input'.const.FXS_L_MOUSE_DRAG_OUT:
		SetHover(Dir, false);
		break;
	}
}

simulated function SetHover(int Dir, bool bOn)
{
	if (Dir < 0)
	{
		bPrevHover = bOn;
	}
	else
	{
		bNextHover = bOn;
	}
	Refresh();
}

// True while the host is in Squad Select with its cursor on a slot that has a strip, and no text field takes keys.
static function bool CanChangeFocused()
{
	return class'CoopRole'.static.IsHost() && !class'CoopChat'.static.IsTyping() && FocusedStrip() != none;
}

// The strip of the slot the cursor is on, in the Squad Select on top of the screen stack.
static function CoopSlotOwner FocusedStrip()
{
	local UISquadSelect Screen;

	if (`HQPRES == none || `HQPRES.ScreenStack == none)
	{
		return none;
	}
	Screen = UISquadSelect(`HQPRES.ScreenStack.GetCurrentScreen());
	return class'UIScreenListener_CoopSquadAssign'.static.FocusedStrip(Screen);
}

static function ChangeFocused(int Dir)
{
	local CoopSlotOwner Strip;

	Strip = FocusedStrip();
	if (Strip != none)
	{
		Strip.Change(Dir);
	}
}
