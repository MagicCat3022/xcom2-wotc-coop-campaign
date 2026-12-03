//---------------------------------------------------------------------------------------
//  FILE:    CoopAvengerFeedPanel.uc
//  PURPOSE: On the Avenger and the Geoscape, the lines of CoopAvengerFeed: what the other players did, oldest on top,
//           each for LINE_SECONDS, sliding in and out (CoopMotion), in the mission feed's box and colour
//           (CoopHUDScreen). Above the lines, while another player holds control, its follow messages arrive and this
//           player looks around the Avenger, the "Follow <name>" button: a click starts follow mode (CoopFollow), and
//           CoopFollowBar takes over.
//           Its timer also sends this machine's loadout lines when their time is up (CoopAvengerFeed.Tick).
//           A child of CoopHUDScreen on the Avenger's map, shown where the player panel shows
//           (CoopHUDScreen.PanelScreen); that screen never takes the focus and passes it clicks.
//---------------------------------------------------------------------------------------
class CoopAvengerFeedPanel extends UIPanel;

const MAX_ROWS = 4;           // lines shown at once; a new line pushes the oldest out
const LINE_SECONDS = 8.0;
const FEED_X = 40;
const FEED_Y = 560;
const SQUAD_GAP = 12;         // between the squad view's box (CoopHUDScreen) and the feed under it
const ROW_W = 640;
const ROW_CHARS = 70;         // characters on one line of a row
const ROW_LINE_H = 22;
const ROWS_Y = 44;            // below the follow button
const ROW_GAP = 4;

var UIButton FollowButton;
var int ButtonSlot;               // the player the button names
var array<UIPanel> Rows;          // MAX_ROWS + 1: a row that leaves keeps its place until it is hidden
var array<UIText> RowTexts;
var array<UIBGBox> RowBoxes;
var array<int> RowHeights;
var array<float> RowUntil;
var array<int> Order;             // the rows that show a line, oldest first

// The feed's top: FEED_Y, or SQUAD_GAP under the squad view's box when that ends lower (SquadBottom, 0 for no box). The
// guest's squad view and this feed show together on the Avenger's map; a tall squad view must not cover the Follow
// button or the first row.
static function int TopFor(int SquadBottom)
{
	return Max(FEED_Y, SquadBottom + SQUAD_GAP);
}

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
	Spawn(class'CoopFollowBar', Screen).InitFollowBar();
	class'CoopAvengerFeed'.static.Init();
	class'CoopFollow'.static.Init();
	SetTimer(0.25f, true, nameof(FeedTick));
	return self;
}

simulated function FeedTick()
{
	local UIScreen Top;
	local float Now;

	Now = WorldInfo.RealTimeSeconds;
	class'CoopAvengerFeed'.static.Tick(Now);
	Top = class'CoopHUDScreen'.static.PanelScreen(Movie.Pres.ScreenStack);
	SetVisible(Top != none);
	ExpireRows(Now);
	ShowLines(Now);
	FollowTick(Top != none && (Top.IsA('UIFacilityGrid') || Top.IsA('UIAvengerHUD')));
}

simulated function ExpireRows(float Now)
{
	local int i;

	for (i = Order.Length - 1; i >= 0; i--)
	{
		if (Now >= RowUntil[Order[i]] || Now < RowUntil[Order[i]] - LINE_SECONDS)
		{
			class'CoopMotion'.static.SlideOut(Rows[Order[i]]);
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
			class'CoopMotion'.static.SlideOut(Rows[Order[0]]);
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
		class'CoopMotion'.static.SlideIn(Rows[Row]);
		`log("feed shown:" @ Line,, 'CoopAvengerFeed');
	}
}

// The follow button. OnBase: this player looks around the Avenger (no screen of its own open).
simulated function FollowTick(bool bOnBase)
{
	local int Holder;

	Holder = class'CoopFollow'.static.FollowableSlot();
	FollowButton.SetVisible(bOnBase && Holder >= 0 && !class'CoopFollow'.static.IsFollowing());
	if (Holder >= 0 && Holder != ButtonSlot)
	{
		ButtonSlot = Holder;
		LabelButton();
	}
}

// The camera a click on the room moves to: the facility screen's own camera, else the room's.
static function LookAtRoom(int MapIndex, int Holder)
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
	`log("follow: camera to room" @ MapIndex @ "(" $ (Facility != none ? Facility.GetMyTemplate().DisplayName : "no facility") $ ") of player" @ Holder,, 'CoopAvengerFeed');
}

simulated function LabelButton()
{
	FollowButton.SetText("Follow" @ class'CoopRoster'.static.ShortName(ButtonSlot));
}

simulated function OnFollowClicked(UIButton Button)
{
	class'CoopFollow'.static.Start(ButtonSlot);
}
