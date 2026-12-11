//---------------------------------------------------------------------------------------
//  FILE:    CoopSlotOwner.uc
//  PURPOSE: The owner of one soldier's slot in Squad Select: the player's name in the player's colour on a framed
//           backing, a child of the slot's list item (UISquadSelect_ListItem), a tab under the card's stat bars at
//           the card's left edge, so that it stands with the soldier it belongs to. The tab is narrower than the card:
//           the game's Build Items button stands under the first card and its Launch button under the last, when
//           six slots show. The slot is the item's own squad index (SlotIndex), whatever place
//           the screen gives it.
//           A slot that holds a soldier reads the soldier's owner (the one the mission and the guests' edits go by); a
//           slot that holds nobody reads whose soldier may fill it (the slot's owner, CoopHostActions.AssignSquadSlot).
//           The host's strip is a choice, "< ANN >": a click on the left half and a click on the right half step to the
//           previous and the next player, and so do the host's keys, Page Up and Page Down and the pad's right stick, on
//           the focused slot (CoopHeadquartersInput, Step): the slot list reads Left and Right itself to move between the
//           soldiers. On an empty slot the step is the change. On a slot with a soldier the step only previews the player
//           (the strip reads "< BOB GIVE >", "< BOB A: GIVE >" with a pad), and nothing
//           changes until the host confirms in the game's dialog (CoopSlotGive): a click on the middle of the strip, Enter
//           or A asks, Escape or B drops the preview. Then the soldier and the slot go to the player in one frame
//           (CoopHostActions.HandOverSlot), so a host that cycles through three or four players hands nobody over on the
//           way. The button under the last card (Launch, or Next Squad before the last squad of a mission of two) and
//           the pad's X ask that question first for each strip that still previews a player, left to right, and act
//           once the host has answered each (PressLaunch): no preview ends unanswered when the squad leaves.
//           A guest sees the name alone.
//           Made and kept by UIScreenListener_CoopSquadAssign.
//---------------------------------------------------------------------------------------
class CoopSlotOwner extends UIPanel;

const STRIP_Y = 358;       // item-relative: under the card's stat bars
const STRIP_W = 186;
const STRIP_H = 26;
const NAME_Y = -1;
const NAME_SIZE = 18;
const ARROW_W = 32;        // a preview narrows the arrows' click areas to this much of each end: the middle asks to give
const GIVE_COLOUR = "FDCE2B";    // the game's warning yellow (eUIState_Warning)
const ARROW_COLOUR = "9ACBCB";    // the panel header's cyan (CoopPanelStyle.LABEL_COLOUR)
const HOVER_COLOUR = "FFFFFF";
const HINT = "Click an arrow, or press Page Up or Page Down, to change who plays this soldier. A soldier changes hands only once you confirm.";

var int SquadIndex;
var int Preview;                  // the player the host stepped to on a slot with a soldier, -1 while none: nothing has changed yet
var int PreviewUnit;              // the soldier the preview is for
var UIBGBox Back;
var UIText NameText;
var UIPanel PrevHit, NextHit, GiveHit;     // the host's click areas: the strip's left and right halves (a preview: its two ends, and the middle asks to give); drawn by nothing
var bool bHost, bPrevHover, bNextHover;

simulated function CoopSlotOwner InitStrip(int Index)
{
	SquadIndex = Index;
	InitPanel(name("CoopSlotOwner" $ Index));
	SetPosition(0, STRIP_Y);
	Preview = -1;
	Back = class'CoopPanelStyle'.static.Frame(self, name("CoopSlotBack" $ Index), 0, 0, STRIP_W, STRIP_H);
	bHost = class'CoopRole'.static.IsHost();
	NameText = Spawn(class'UIText', self);
	NameText.bAnimateOnInit = false;
	NameText.bIsNavigable = false;
	NameText.InitText(name("CoopSlotName" $ Index));
	NameText.SetPosition(0, NAME_Y);
	NameText.SetWidth(STRIP_W);
	NameText.AddOnInitDelegate(OnNameInited);
	if (bHost)
	{
		PrevHit = HitArea(name("CoopSlotPrev" $ Index), 0, STRIP_W / 2, OnPrevMouse);
		NextHit = HitArea(name("CoopSlotNext" $ Index), STRIP_W / 2, STRIP_W / 2, OnNextMouse);
		GiveHit = HitArea(name("CoopSlotGive" $ Index), ARROW_W, STRIP_W - 2 * ARROW_W, OnGiveMouse);
		GiveHit.Hide();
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

// The player a slot with a soldier previews after a step: the next (Dir 1) or the previous (Dir -1) from the one it shows
// now (Shown), -1 when that is the soldier's own owner (Owner) again, so there is nothing to give.
static function int PreviewAfter(int Owner, int Shown, int Dir, int Players)
{
	local int Next;

	Next = Step(Shown, Dir, Players);
	return Next == Owner ? -1 : Next;
}

// The next (Dir 1) or the previous (Dir -1) player of Players, going round.
static function int Step(int Current, int Dir, int Players)
{
	Players = Clamp(Players, 1, class'XComGameState_CoopCampaign'.const.MAX_PLAYERS);
	return ((Current + Dir) % Players + Players) % Players;
}

// The strip's text as Flash HTML: the owner's name in capitals and in their colour, with the arrows of a choice
// at the host (HoverDir -1 or 1: the arrow under the mouse is white), and, while the host previews a player for a
// soldier, the word that asks to give it (Give: "GIVE", "A: GIVE" with a pad) in warning yellow after the name. A
// long name or a preview shrinks the text so that it fits the strip.
static function string NameHtml(int Slot, bool bChoice, int HoverDir, optional string Give)
{
	local string Shown, Html;
	local int Chars, Size;

	Shown = Caps(class'CoopRoster'.static.ShortName(Slot));
	Chars = Len(Shown) + (Give != "" ? 1 + Len(Give) : 0);
	Size = Chars <= 9 ? NAME_SIZE : (Chars <= 14 ? 14 : 12);
	Html = "<font color='#" $ class'CoopUnitFlag'.static.OwnerColor(Slot) $ "'>" $ class'CoopChat'.static.Escape(Shown) $ "</font>";
	if (Give != "")
	{
		Html $= " <font color='#" $ GIVE_COLOUR $ "'>" $ class'CoopChat'.static.Escape(Give) $ "</font>";
	}
	if (bChoice)
	{
		Html = "<font color='#" $ (HoverDir < 0 ? HOVER_COLOUR : ARROW_COLOUR) $ "'>&lt;</font>  " $ Html
			$ "  <font color='#" $ (HoverDir > 0 ? HOVER_COLOUR : ARROW_COLOUR) $ "'>&gt;</font>";
	}
	return class'CoopPanelStyle'.static.Styled(Html, Size, "FFFFFF", true, "CENTER");
}

// The soldier in squad slot SquadIndex, or none for an empty slot.
static function XComGameState_Unit UnitOfSlot(int SquadIndex)
{
	local XComGameState_HeadquartersXCom XComHQ;

	XComHQ = `XCOMHQ;
	if (XComHQ == none || SquadIndex < 0 || SquadIndex >= XComHQ.Squad.Length || XComHQ.Squad[SquadIndex].ObjectID == 0)
	{
		return none;
	}
	return XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.Squad[SquadIndex].ObjectID));
}

// The player a slot reads as: its soldier's owner, and the slot's own owner when it holds nobody's soldier (an empty
// slot, or a soldier no player owns yet).
static function int ShownOwner(XComGameState_Unit Unit, int SlotOwner)
{
	local int Owner;

	Owner = class'CoopOwnership'.static.OwnerOf(Unit);
	return Owner != class'CoopOwnership'.const.NO_OWNER ? Owner : SlotOwner;
}

// The player squad slot SquadIndex reads as on every machine.
static function int OwnerOfSlot(int SquadIndex)
{
	local XComGameState_CoopCampaign Coop;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	return ShownOwner(UnitOfSlot(SquadIndex), Coop != none ? Coop.OwnerOfSquadSlot(SquadIndex) : class'XComGameState_CoopCampaign'.const.SLOT_HOST);
}

simulated function int OwnerSlot()
{
	return OwnerOfSlot(SquadIndex);
}

// What the strip shows: the previewed player until the host asks to give, else the owner.
simulated function int ShownSlot()
{
	return Preview >= 0 ? Preview : OwnerSlot();
}

// What the strip reads as a player does: "ANN" for a guest, "< ANN >" for the host, "< ANN GIVE >" while the host
// previews a player for a soldier (Flash HTML).
static function string Plain(int Slot, bool bChoice, optional string Give)
{
	local string Shown;

	Shown = class'CoopChat'.static.Escape(Caps(class'CoopRoster'.static.ShortName(Slot)));
	if (Give != "")
	{
		Shown @= class'CoopChat'.static.Escape(Give);
	}
	return bChoice ? "&lt; " $ Shown $ " &gt;" : Shown;
}

// The word in the strip that asks to give the previewed soldier, or "" while nothing is previewed.
simulated function string GiveWord()
{
	if (Preview < 0)
	{
		return "";
	}
	return `ISCONTROLLERACTIVE ? "A: GIVE" : "GIVE";
}

simulated function string Describe()
{
	return Plain(ShownSlot(), bHost, GiveWord());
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
	DropStalePreview();
	Hover = bPrevHover ? -1 : (bNextHover ? 1 : 0);
	NameText.SetHtmlText(NameHtml(ShownSlot(), bHost, Hover, GiveWord()));
	ShowGive(Preview >= 0);
}

// True while a strip's preview waits for the host's answer: the previewed player (Player, -1: none) is not the owner of
// the soldier in squad slot Index, and that soldier is the one the preview is for (UnitID). Launch asks about each open
// preview first (PressLaunch).
static function bool PreviewOpen(int Index, int Player, int UnitID)
{
	local XComGameState_Unit Unit;

	Unit = UnitOfSlot(Index);
	return Player >= 0 && Unit != none && Unit.ObjectID == UnitID && Player != OwnerOfSlot(Index);
}

// A preview ends once no answer waits for it: the slot's soldier is another one or already the previewed player's (the
// host gave it from somewhere else, or a frame from the guests changed it).
simulated function DropStalePreview()
{
	if (Preview >= 0 && !PreviewOpen(SquadIndex, Preview, PreviewUnit))
	{
		Preview = -1;
	}
}

// While a preview shows, the middle of the strip asks to give the soldier and the arrows keep the two ends; else each
// arrow has its half.
simulated function ShowGive(bool bShow)
{
	if (GiveHit == none)
	{
		return;
	}
	PrevHit.SetSize(bShow ? ARROW_W : STRIP_W / 2, STRIP_H);
	NextHit.SetSize(bShow ? ARROW_W : STRIP_W / 2, STRIP_H);
	NextHit.SetPosition(bShow ? STRIP_W - ARROW_W : STRIP_W / 2, 0);
	GiveHit.SetVisible(bShow);
}

// The strip steps to the next (Dir 1) or the previous (Dir -1) player. Only the host steps. An empty slot goes to that
// player at once; a slot with a soldier only previews the player.
simulated function Change(int Dir)
{
	local XComGameState_CoopCampaign Coop;
	local XComGameState_Unit Unit;

	Coop = class'XComGameState_CoopCampaign'.static.Get();
	if (Coop == none || !bHost)
	{
		return;
	}
	Unit = UnitOfSlot(SquadIndex);
	if (Unit == none)
	{
		if (class'CoopHostActions'.static.AssignSquadSlot(SquadIndex, Step(ShownSlot(), Dir, Coop.PlayerCount)))
		{
			Refresh();
		}
		return;
	}
	Preview = PreviewAfter(OwnerSlot(), ShownSlot(), Dir, Coop.PlayerCount);
	PreviewUnit = Unit.ObjectID;
	`log("squad slot" @ SquadIndex @ "preview:" @ (Preview >= 0 ? "player" @ Preview : "none") @ "soldier" @ Unit.ObjectID,, 'CoopSquad');
	Refresh();
}

// The host asks to give the soldier to the previewed player: the game's dialog (CoopSlotGive).
simulated function AskGive()
{
	if (bHost && Preview >= 0)
	{
		class'CoopSlotGive'.static.Ask(SquadIndex, Preview);
	}
}

// The host drops the preview: nothing changed.
simulated function CancelPreview()
{
	if (Preview >= 0)
	{
		Preview = -1;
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

simulated function OnGiveMouse(UIPanel Panel, int Cmd)
{
	if (Cmd == class'UIUtilities_Input'.const.FXS_L_MOUSE_UP)
	{
		AskGive();
	}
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

// The Squad Select on top of the screen stack, or none.
static function UISquadSelect TopSquadSelect()
{
	if (`HQPRES == none || `HQPRES.ScreenStack == none)
	{
		return none;
	}
	return UISquadSelect(`HQPRES.ScreenStack.GetCurrentScreen());
}

// The strip of the slot the cursor is on, in the Squad Select on top of the screen stack.
static function CoopSlotOwner FocusedStrip()
{
	return class'UIScreenListener_CoopSquadAssign'.static.FocusedStrip(TopSquadSelect());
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

// True while the host's cursor is on a slot whose strip previews a player: Enter and A ask to give, Escape and B drop it.
static function bool PreviewFocused()
{
	local CoopSlotOwner Strip;

	if (!class'CoopRole'.static.IsHost() || class'CoopChat'.static.IsTyping())
	{
		return false;
	}
	Strip = FocusedStrip();
	return Strip != none && Strip.Preview >= 0;
}

// Bool Give: Enter or A on the focused strip's preview; else Escape or B.
static function AnswerFocused(bool bGive)
{
	local CoopSlotOwner Strip;

	Strip = FocusedStrip();
	if (Strip == none)
	{
		return;
	}
	if (bGive)
	{
		Strip.AskGive();
	}
	else
	{
		Strip.CancelPreview();
	}
}

// The strip of squad slot Index drops its preview: the host answered the question for its soldier.
static function EndPreview(int Index)
{
	local CoopSlotOwner Strip;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopSlotOwner', Strip)
	{
		if (Strip.SquadIndex == Index)
		{
			Strip.CancelPreview();
		}
	}
}

// The first strip of SquadSelect, left to right, whose preview waits for the host's answer (PreviewOpen), or none.
static function CoopSlotOwner OpenPreview(UISquadSelect SquadSelect)
{
	local array<UISquadSelect_ListItem> Items;
	local UISquadSelect_ListItem Item;
	local CoopSlotOwner Strip;

	Items = class'UIScreenListener_CoopSquadAssign'.static.ShownItems(SquadSelect, class'UIScreenListener_CoopSquadAssign'.static.SquadSize());
	foreach Items(Item)
	{
		Strip = class'UIScreenListener_CoopSquadAssign'.static.FindStrip(Item);
		if (Strip != none && PreviewOpen(Strip.SquadIndex, Strip.Preview, Strip.PreviewUnit))
		{
			return Strip;
		}
	}
	return none;
}

// True when the button under the last card of SquadSelect moves on to the next squad (a mission of two squads, before
// its last squad); false when it launches the mission (UISquadSelect.CreateOrUpdateLaunchButton).
static function bool NextSquad(UISquadSelect SquadSelect)
{
	return SquadSelect.XComHQ.AllSquads.Length < SquadSelect.SquadCount - 1;
}

// The host presses the button under the last card of SquadSelect (Launch, or Next Squad) or the pad's X. A strip whose
// preview waits for an answer asks its question first (CoopSlotGive), and the answer presses again (LaunchAgain); with
// no preview left, what the button does.
static function PressLaunch(UISquadSelect SquadSelect)
{
	local CoopSlotOwner Strip;
	local bool bNextSquad;

	Strip = OpenPreview(SquadSelect);
	if (Strip != none && class'CoopSlotGive'.static.Ask(Strip.SquadIndex, Strip.Preview, true))
	{
		return;
	}
	bNextSquad = NextSquad(SquadSelect);
	`log("squad select" @ (bNextSquad ? "next squad" : "launch") $ ": no preview waits for an answer",, 'CoopSquad');
	if (bNextSquad)
	{
		SquadSelect.OnNextSquad(SquadSelect.LaunchButton);
	}
	else
	{
		SquadSelect.OnLaunchMission(SquadSelect.LaunchButton);
	}
}

// After the answer to a question that Launch asked: Launch again in the Squad Select on top. While another screen is
// over it, nothing: the host presses Launch again.
static function LaunchAgain()
{
	local UISquadSelect SquadSelect;

	SquadSelect = TopSquadSelect();
	if (SquadSelect != none)
	{
		PressLaunch(SquadSelect);
	}
}

// The host's Squad Select on top when the pad's X would press its button under the last card there and that press
// would act (UISquadSelect.OnUnrealCommand, OnNextSquad, OnLaunchMission) while a strip previews a player: X then asks
// first, as a click on the button does. Else none.
static function UISquadSelect LaunchKeyScreen()
{
	local UISquadSelect SquadSelect;

	if (!class'CoopRole'.static.IsHost() || class'CoopChat'.static.IsTyping())
	{
		return none;
	}
	SquadSelect = TopSquadSelect();
	if (SquadSelect == none || !SquadSelect.bIsVisible || !SquadSelect.bReceivedWalkupEvent || SquadSelect.bLaunched
		|| SquadSelect.IsTimerActive('GoToBuildItemScreen')
		|| !(NextSquad(SquadSelect) ? SquadSelect.CurrentSquadHasEnoughSoldiers() : SquadSelect.CanLaunchMission())
		|| OpenPreview(SquadSelect) == none)
	{
		return none;
	}
	return SquadSelect;
}
