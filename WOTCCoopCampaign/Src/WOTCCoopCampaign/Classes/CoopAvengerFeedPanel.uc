//---------------------------------------------------------------------------------------
//  FILE:    CoopAvengerFeedPanel.uc
//  PURPOSE: On the Avenger and the Geoscape, the lines of CoopAvengerFeed: what the other players did, oldest on top,
//           each for LINE_SECONDS, in the mission feed's box and colour (CoopHUDScreen). Above the lines, while
//           another player holds control and this player looks around the Avenger, the "Follow <name>" button: when
//           on, this machine's camera goes to the room that player's facility screen is in (CoopActivity's room), as
//           a click on the room moves it, and back to the whole Avenger when that player leaves the room. No screen
//           opens here. The choice lasts across game restarts (XComCoopFollow.ini); it is off at first.
//           Its timer also sends this machine's loadout lines when their time is up (CoopAvengerFeed.Tick).
//           A child of CoopHUDScreen on the Avenger's map; that screen never takes the focus and passes it clicks.
//---------------------------------------------------------------------------------------
class CoopAvengerFeedPanel extends UIPanel config(CoopFollow);

const MAX_ROWS = 4;           // lines shown at once; a new line pushes the oldest out
const LINE_SECONDS = 8.0;
const FEED_X = 40;
const FEED_Y = 560;
const ROW_W = 640;
const ROW_CHARS = 70;         // characters on one line of a row
const ROW_LINE_H = 22;
const ROWS_Y = 44;            // below the follow button
const ROW_GAP = 4;

var config bool bFollowHolder;    // the player's choice: the camera follows the player with control

var UIButton FollowButton;
var int ButtonSlot;               // the player the button names
var array<UIPanel> Rows;          // MAX_ROWS + 1: a row that leaves keeps its place until it is hidden
var array<UIText> RowTexts;
var array<UIBGBox> RowBoxes;
var array<int> RowHeights;
var array<float> RowUntil;
var array<int> Order;             // the rows that show a line, oldest first
var int CameraRoom;               // the room the follow camera looks at, -1 for the whole Avenger

simulated function CoopAvengerFeedPanel InitFeed()
{
	local UIPanel Row;
	local UIBGBox Box;
	local UIText Text;
	local int i;

	InitPanel('CoopAvengerFeed');
	AnchorTopLeft();
	SetPosition(FEED_X, FEED_Y);
	FollowButton = Spawn(class'UIButton', self);
	FollowButton.InitButton('CoopFollowButton', "", OnFollowClicked);
	FollowButton.SetPosition(0, 0);
	FollowButton.Hide();
	ButtonSlot = -1;
	for (i = 0; i <= MAX_ROWS; i++)
	{
		Row = Spawn(class'UIPanel', self);
		Row.InitPanel(name("CoopFeedRow" $ i));
		Row.SetPosition(0, ROWS_Y);
		Box = Spawn(class'UIBGBox', Row);
		Box.InitBG(name("CoopFeedBox" $ i), 0, 0, ROW_W, ROW_LINE_H + 12, eUIState_Normal);
		Text = Spawn(class'UIText', Row);
		Text.InitText(name("CoopFeedText" $ i), "");
		Text.SetPosition(12, 6);
		Text.SetWidth(ROW_W - 24);
		Row.Hide();
		Rows.AddItem(Row);
		RowBoxes.AddItem(Box);
		RowTexts.AddItem(Text);
		RowHeights.AddItem(ROW_LINE_H + 12);
		RowUntil.AddItem(0);
	}
	CameraRoom = -1;
	class'CoopAvengerFeed'.static.Init();
	SetTimer(0.25f, true, nameof(FeedTick));
	return self;
}

simulated function FeedTick()
{
	local UIScreen Top;
	local float Now;

	Now = WorldInfo.RealTimeSeconds;
	class'CoopAvengerFeed'.static.Tick(Now);
	Top = KnownTopScreen();
	SetVisible(Top != none && (Top.IsA('UIFacilityGrid') || Top.IsA('UIAvengerHUD') || Top.IsA('UIStrategyMap')));
	ExpireRows(Now);
	ShowLines(Now);
	FollowTick(Top != none && (Top.IsA('UIFacilityGrid') || Top.IsA('UIAvengerHUD')));
}

// The screen the player looks at: the first one from the top of the stack that CoopActivity names.
simulated function UIScreen KnownTopScreen()
{
	local UIScreenStack Stack;
	local int i;

	Stack = Movie.Pres.ScreenStack;
	for (i = 0; i < Stack.Screens.Length; i++)
	{
		if (class'CoopActivity'.static.TextFor(Stack.Screens[i]) != "")
		{
			return Stack.Screens[i];
		}
	}
	return none;
}

simulated function ExpireRows(float Now)
{
	local int i;

	for (i = Order.Length - 1; i >= 0; i--)
	{
		if (Now >= RowUntil[Order[i]] || Now < RowUntil[Order[i]] - LINE_SECONDS)
		{
			Rows[Order[i]].Hide();
			Order.Remove(i, 1);
		}
	}
	if (!AnyRowLeaving())
	{
		LayoutRows();
	}
}

// A row that left Order and is still drawn (its slide out runs).
simulated function bool AnyRowLeaving()
{
	local int i;

	for (i = 0; i < Rows.Length; i++)
	{
		if (Rows[i].bIsVisible && Order.Find(i) == INDEX_NONE)
		{
			return true;
		}
	}
	return false;
}

simulated function LayoutRows()
{
	local int i, Y;

	Y = ROWS_Y;
	for (i = 0; i < Order.Length; i++)
	{
		if (Rows[Order[i]].Y != Y)
		{
			Rows[Order[i]].SetY(Y);
		}
		Y += RowHeights[Order[i]] + ROW_GAP;
	}
}

// The lines CoopAvengerFeed received, each in a free row below the others.
simulated function ShowLines(float Now)
{
	local string Line;
	local int Row, Last, i;

	while (class'CoopAvengerFeed'.default.Waiting.Length > 0)
	{
		if (Order.Length >= MAX_ROWS)
		{
			Rows[Order[0]].Hide();
			Order.Remove(0, 1);
		}
		Row = INDEX_NONE;
		for (i = 0; i < Rows.Length && Row == INDEX_NONE; i++)
		{
			if (!Rows[i].bIsVisible && Order.Find(i) == INDEX_NONE)
			{
				Row = i;
			}
		}
		if (Row == INDEX_NONE)
		{
			return;    // every free row still slides out; the line waits for the next tick
		}
		Line = class'CoopAvengerFeed'.default.Waiting[0];
		class'CoopAvengerFeed'.default.Waiting.Remove(0, 1);
		RowTexts[Row].SetHTMLText("<font size='17' color='#FDCE2B'>" $ Line $ "</font>");
		RowHeights[Row] = (1 + (Len(Line) - 1) / ROW_CHARS) * ROW_LINE_H + 12;
		RowBoxes[Row].SetHeight(RowHeights[Row]);
		RowUntil[Row] = Now + LINE_SECONDS;
		if (Order.Length == 0)
		{
			Rows[Row].SetY(ROWS_Y);
		}
		else
		{
			Last = Order[Order.Length - 1];
			Rows[Row].SetY(Rows[Last].Y + RowHeights[Last] + ROW_GAP);
		}
		Order.AddItem(Row);
		Rows[Row].Show();
		`log("feed shown:" @ Line,, 'CoopAvengerFeed');
	}
}

// The follow button, and the camera on the room of the player with control while the button is on. OnBase: this
// player looks around the Avenger (no screen of its own open).
simulated function FollowTick(bool bOnBase)
{
	local int Holder, Room;

	Holder = class'CoopActivity'.static.ControlSlot();
	if (class'CoopSession'.default.bHasBaton || Holder == class'CoopRoster'.static.MySlot())
	{
		Holder = -1;
	}
	FollowButton.SetVisible(Holder >= 0 && bOnBase);
	if (Holder >= 0 && Holder != ButtonSlot)
	{
		ButtonSlot = Holder;
		LabelButton();
	}
	if (!bOnBase)
	{
		CameraRoom = -1;    // the player's own screen moves the camera; back on the Avenger the game shows all of it
		return;
	}
	Room = (default.bFollowHolder && Holder >= 0) ? class'CoopActivity'.static.RoomOf(Holder) : -1;
	if (Room == CameraRoom)
	{
		return;
	}
	if (Room >= 0)
	{
		LookAtRoom(Room, Holder);
	}
	else
	{
		`HQPRES.CAMLookAtNamedLocation("Base", `HQINTERPTIME);
		`log("follow: camera back to the whole Avenger",, 'CoopAvengerFeed');
	}
	CameraRoom = Room;
}

// The camera a click on the room moves to: the facility screen's own camera, else the room's.
simulated function LookAtRoom(int MapIndex, int Holder)
{
	local XComGameState_HeadquartersRoom Room;
	local XComGameState_FacilityXCom Facility;
	local string Tag;

	Room = `XCOMHQ.GetRoom(MapIndex);
	if (Room == none)
	{
		return;
	}
	Facility = Room.GetFacility();
	if (Facility != none && Facility.GetMyTemplate().UIFacilityClass != none)
	{
		Tag = Facility.GetMyTemplate().UIFacilityClass.default.CameraTag;
	}
	if (Tag != "")
	{
		`HQPRES.CAMLookAtNamedLocation(Tag, `HQINTERPTIME);
	}
	else
	{
		`HQPRES.CAMLookAtRoom(Room, `HQINTERPTIME);
	}
	class'CoopAvengerFeed'.default.FollowMoves++;
	`log("follow: camera to room" @ MapIndex @ "(" $ (Facility != none ? Facility.GetMyTemplate().DisplayName : "no facility") $ ") of player" @ Holder,, 'CoopAvengerFeed');
}

simulated function LabelButton()
{
	FollowButton.SetText("Follow" @ class'CoopRoster'.static.DisplayName(ButtonSlot) $ ":" @ (default.bFollowHolder ? "on" : "off"));
}

simulated function OnFollowClicked(UIButton Button)
{
	default.bFollowHolder = !default.bFollowHolder;
	StaticSaveConfig();
	LabelButton();
	`log("follow:" @ (default.bFollowHolder ? "on" : "off"),, 'CoopAvengerFeed');
}
