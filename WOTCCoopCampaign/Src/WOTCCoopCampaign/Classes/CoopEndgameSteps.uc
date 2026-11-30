//---------------------------------------------------------------------------------------
//  FILE:    CoopEndgameSteps.uc
//  PURPOSE: Harness commands for the end of a campaign (tests/test_endgame.py). @finale plays the game's end
//           sequence after the final mission as a player does: the end-game stats pages (UIEndGameStats), the
//           credits it opens (UICredits), their Back button, which ends the game and goes to the main menu. The
//           wait holds the harness's step list (CoopHarness.WaitKind, as CoopSoakSteps does), and the step runs
//           again on each new map until the copy is on the main menu after the credits. @victory logs the
//           campaign's end flags; @transfer goes on to the next leg of a multi-part mission. Result lines use the
//           'CoopEndgame' tag.
//---------------------------------------------------------------------------------------
class CoopEndgameSteps extends Actor config(CoopHarness);

const STAGE_NONE = 0;
const STAGE_STATS = 1;      // the end-game stats were up
const STAGE_CREDITS = 2;    // the credits were up
const STAGE_LEFT = 3;       // the credits' Back button ended the game

const CREDITS_SECONDS = 5;  // how long the credits roll before the bot presses Back

// carried across map loads (config only so the default may be written; never saved)
var config int FinaleStage;
var config bool bFinaleWon;

var CoopHarness Harness;
var float WaitLeft;
var float CreditsLeft;
var name LastScreen;

static function CoopEndgameSteps EnsureSpawned(Actor Spawner)
{
	local CoopEndgameSteps Steps;

	foreach Spawner.AllActors(class'CoopEndgameSteps', Steps)
	{
		return Steps;
	}
	return Spawner.Spawn(class'CoopEndgameSteps');
}

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local WorldInfo World;
	local CoopHarness StepHarness;

	World = class'WorldInfo'.static.GetWorldInfo();
	if (Cmd ~= "finale")
	{
		// either side, after the final mission: the end-game stats, the credits and the main menu, as a player
		// clicks through them
		EnsureSpawned(World).StartFinale();
	}
	else if (Cmd ~= "victory")
	{
		LogVictory("victory");
	}
	else if (Cmd ~= "transfer" || Cmd ~= "transfer spent")
	{
		// "@transfer" (host or guest, on its turn): the next leg of a multi-part mission, by the map's own kismet
		// action Transfer To New Mission (the final mission's lead-up goes on to the showdown this way). Its kismet
		// frame's visualization calls XComPlayerController.TransferToNewMission (X2Action_TransferToNewMission);
		// CoopTacticalController's override hands a guest's transfer to the host. The next map's harness goes on
		// with the next step (a @waitmapchange step would run there and wait for another change); a guest's next
		// map is the main menu, where it waits for the host's build.
		// "@transfer spent": the turn's last action completes the lead-up, so its soldiers have no action left.
		StepHarness = class'CoopHarness'.static.EnsureSpawned(World);
		StepHarness.StartWait('MapChange', 0);
		StepHarness.WaitLeft = 900;
		if (Cmd ~= "transfer spent")
		{
			SpendTurnActionPoints();
		}
		KismetTransfer();
	}
	else if (Cmd ~= "doomloss")
	{
		// host, on the Avenger: the campaign lost on the Geoscape, by the action the alien AI runs once the doom
		// timer has run out (X2StrategyElement_DefaultAlienAI.PlayerLossAction)
		LogVictory("doomloss before");
		class'X2StrategyElement_DefaultAlienAI'.static.PlayerLossAction();
	}
	else if (Cmd ~= "kismetvars")
	{
		// tactical: the mission's own counters (named kismet ints and floats) and its UI timers, to compare a timed
		// mission's state per round between copies and against single player
		LogKismetVars();
	}
	else if (Left(Cmd, 10) ~= "kismetset ")
	{
		// "@kismetset NAME VALUE" (tactical, this machine's turn): sets the map's named kismet ints, as a kismet
		// action of that turn would
		KismetSet(Mid(Cmd, 10));
	}
	else if (Left(Cmd, 13) ~= "forcemission ")
	{
		// "@forcemission TYPE" (strategy, before @spawnmission): the next mission generated for a source and
		// reward whose families include TYPE's is of that type. Strategy takes the first matching family off the
		// 'MissionFamilies' card deck and the first type of that family off 'MissionTypes'
		// (XComTacticalMissionManager.GetMissionDefinitionForSourceReward), so the cards above them go to the
		// bottom.
		ForceMission(Mid(Cmd, 13));
	}
	else if (Left(Cmd, 10) ~= "forceplot ")
	{
		// "@forceplot MAP" (strategy, after @spawnmission): the newest mission site gets plot MAP. Its sitreps lose
		// those its previous plot's type forced and get those of MAP's plot type (XComGameState_MissionSite
		// .GenerateMission). MAP must suit the mission's type.
		ForcePlot(Mid(Cmd, 10));
	}
	else if (Left(Cmd, 10) ~= "forceseed ")
	{
		// "@forceseed N" (strategy, after @spawnmission): the newest mission site's map is generated from level seed N
		// (XComParcelManager.GenerateMap seeds the game's random numbers with it)
		ForceSeed(int(Mid(Cmd, 10)));
	}
	else if (Left(Cmd, 12) ~= "forceparcel ")
	{
		// "@forceparcel MAP" (strategy, before the launch): the next map's layout tries parcel MAP first in every
		// parcel slot. XComParcelManager.GetRandomizedParcelDefinitions orders the parcel definitions by the
		// 'Parcels' card deck.
		ForceCard('Parcels', Mid(Cmd, 12));
	}
	else
	{
		return false;
	}
	return true;
}

static function KismetSet(string Args)
{
	local array<SequenceObject> Found;
	local SequenceObject Entry;
	local name VarName;
	local int Value, Count;

	VarName = name(Left(Args, InStr(Args, " ")));
	Value = int(Mid(Args, InStr(Args, " ") + 1));
	class'WorldInfo'.static.GetWorldInfo().GetGameSequence().FindSeqObjectsByClass(class'SeqVar_Int', true, Found);
	foreach Found(Entry)
	{
		if (SeqVar_Int(Entry).VarName == VarName)
		{
			SeqVar_Int(Entry).IntValue = Value;
			Count++;
		}
	}
	`log("kismetset" @ VarName $ "=" $ Value @ "in" @ Count @ "variables",, 'CoopEndgame');
}

static function ForceMission(string MissionType)
{
	local MissionDefinition MissionDef;
	local string Family;
	local int Moved;

	if (!`TACTICALMISSIONMGR.GetMissionDefinitionForType(MissionType, MissionDef))
	{
		`log("forcemission: no mission type" @ MissionType,, 'CoopEndgame');
		return;
	}
	Family = MissionDef.MissionFamily != "" ? MissionDef.MissionFamily : MissionDef.sType;
	Moved = ForceCard('MissionFamilies', Family) + ForceCard('MissionTypes', MissionDef.sType);
	`log("forcemission" @ MissionDef.sType @ "family=" $ Family @ "cards moved=" $ Moved,, 'CoopEndgame');
}

static function ForcePlot(string MapName)
{
	local XComParcelManager ParcelMgr;
	local XComGameState NewGameState;
	local XComGameState_MissionSite Mission, Newest;
	local PlotTypeDefinition OldType, NewType;
	local BiomeDefinition NoBiome;
	local name SitRep;
	local int Index;

	ParcelMgr = `PARCELMGR;
	Index = ParcelMgr.arrPlots.Find('MapName', MapName);
	Newest = NewestMission();
	if (Index == INDEX_NONE || Newest == none)
	{
		`log("forceplot: plot found=" $ class'CoopHarness'.static.BoolStr(Index != INDEX_NONE) @ "mission site found="
			$ class'CoopHarness'.static.BoolStr(Newest != none),, 'CoopEndgame');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("CoopTest: force plot");
	Mission = XComGameState_MissionSite(NewGameState.ModifyStateObject(class'XComGameState_MissionSite', Newest.ObjectID));
	OldType = ParcelMgr.GetPlotTypeDefinition(Mission.GeneratedMission.Plot.strType);
	NewType = ParcelMgr.GetPlotTypeDefinition(ParcelMgr.arrPlots[Index].strType);
	foreach OldType.ForcedSitReps(SitRep)
	{
		Mission.GeneratedMission.SitReps.RemoveItem(SitRep);
	}
	foreach NewType.ForcedSitReps(SitRep)
	{
		if (Mission.GeneratedMission.SitReps.Find(SitRep) == INDEX_NONE)
		{
			Mission.GeneratedMission.SitReps.AddItem(SitRep);
		}
	}
	`log("forceplot" @ MapName @ "mission=" $ Mission.ObjectID @ "type=" $ Mission.GeneratedMission.Mission.sType
		@ "was=" $ Mission.GeneratedMission.Plot.MapName,, 'CoopEndgame');
	Mission.GeneratedMission.Plot = ParcelMgr.arrPlots[Index];
	if (Mission.GeneratedMission.Plot.ValidBiomes.Length == 0)
	{
		Mission.GeneratedMission.Biome = NoBiome;
	}
	else if (Mission.GeneratedMission.Plot.ValidBiomes.Find(Mission.GeneratedMission.Biome.strType) == INDEX_NONE)
	{
		Mission.GeneratedMission.Biome = ParcelMgr.GetBiomeDefinition(Mission.GeneratedMission.Plot.ValidBiomes[0]);
	}
	`GAMERULES.SubmitGameState(NewGameState);
}

static function XComGameState_MissionSite NewestMission()
{
	local XComGameState_MissionSite Mission, Newest;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		if (Newest == none || Mission.ObjectID > Newest.ObjectID)
		{
			Newest = Mission;
		}
	}
	return Newest;
}

static function ForceSeed(int Seed)
{
	local XComGameState NewGameState;
	local XComGameState_MissionSite Mission;

	Mission = NewestMission();
	if (Mission == none)
	{
		`log("forceseed: no mission site",, 'CoopEndgame');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("CoopTest: force level seed");
	Mission = XComGameState_MissionSite(NewGameState.ModifyStateObject(class'XComGameState_MissionSite', Mission.ObjectID));
	`log("forceseed" @ Seed @ "mission=" $ Mission.ObjectID @ "was=" $ Mission.GeneratedMission.LevelSeed,, 'CoopEndgame');
	Mission.GeneratedMission.LevelSeed = Seed;
	`GAMERULES.SubmitGameState(NewGameState);
}

// Puts Card on top of its card deck: every card above it goes to the bottom. A deck holds only the cards the game has
// added so far (the 'Parcels' deck fills at the first map generation), so the parcel deck gets its missing maps
// first. Returns the number of cards moved.
static function int ForceCard(name Deck, string Card)
{
	local X2CardManager Cards;
	local XComParcelManager ParcelMgr;
	local array<string> InDeck, Known;
	local ParcelDefinition Parcel;
	local string Label;
	local int i, Moved, Pass;

	Cards = class'X2CardManager'.static.GetCardManager();
	Cards.GetAllCardsInDeck(Deck, InDeck);
	ParcelMgr = `PARCELMGR;
	if (Deck == 'Parcels')
	{
		foreach ParcelMgr.arrAllParcelDefinitions(Parcel)
		{
			Known.AddItem(Parcel.MapName);
		}
	}
	foreach Known(Label)
	{
		if (InDeck.Find(Label) == INDEX_NONE)
		{
			Cards.AddCardToDeck(Deck, Label);
		}
	}
	// Marking a card used can shuffle the deck (X2CardManager: "a cross between a shuffle bag and a card deck"), so the
	// marking repeats until Card is on top.
	for (Pass = 0; Pass < 4; Pass++)
	{
		InDeck.Length = 0;
		Cards.GetAllCardsInDeck(Deck, InDeck);
		if (InDeck.Length == 0 || InDeck[0] == Card)
		{
			break;
		}
		for (i = 0; i < InDeck.Length && InDeck[i] != Card; i++)
		{
			Cards.MarkCardUsed(Deck, InDeck[i]);
			Moved++;
		}
	}
	InDeck.Length = 0;
	Cards.GetAllCardsInDeck(Deck, InDeck);
	`log("forcecard" @ Deck @ Card @ "moved=" $ Moved @ "passes=" $ Pass @ "top=" $ (InDeck.Length > 0 ? InDeck[0] : "none"),,
		'CoopEndgame');
	return Moved;
}

// The campaign's end flags (XGGeoscape opens the end-game screens on the Avenger when one is set).
static function LogVictory(string Prefix)
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersAlien AlienHQ;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	AlienHQ = XComGameState_HeadquartersAlien(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersAlien', true));
	`log(Prefix @ "xcomVictory=" $ class'CoopHarness'.static.BoolStr(XComHQ != none && XComHQ.bXComFullGameVictory)
		@ "alienVictory=" $ class'CoopHarness'.static.BoolStr(AlienHQ != none && AlienHQ.bAlienFullGameVictory)
		@ "map=" $ class'WorldInfo'.static.GetWorldInfo().GetMapName()
		@ "frames=" $ `XCOMHISTORY.GetNumGameStates(),, 'CoopEndgame');
}

static function LogKismetVars()
{
	local WorldInfo World;
	local array<SequenceObject> Found;
	local SequenceObject Entry;
	local SeqVar_Int IntVar;
	local SeqVar_Float FloatVar;
	local XComGameState_UITimer Timer;
	local XComGameState_BattleData BattleData;
	local string Line;

	World = class'WorldInfo'.static.GetWorldInfo();
	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	Line = "kismetvars turn=" $ (BattleData != none ? string(BattleData.TacticalTurnCount) : "?") $ ":";
	if (World.GetGameSequence() != none)
	{
		World.GetGameSequence().FindSeqObjectsByClass(class'SeqVar_Int', true, Found);
		foreach Found(Entry)
		{
			IntVar = SeqVar_Int(Entry);
			if (IntVar.VarName != '')
			{
				Line @= IntVar.VarName $ "=" $ IntVar.IntValue;
			}
		}
		Found.Length = 0;
		World.GetGameSequence().FindSeqObjectsByClass(class'SeqVar_Float', true, Found);
		foreach Found(Entry)
		{
			FloatVar = SeqVar_Float(Entry);
			if (FloatVar.VarName != '')
			{
				Line @= FloatVar.VarName $ "=" $ FloatVar.FloatValue;
			}
		}
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_UITimer', Timer)
	{
		Line @= "| uitimer" @ Timer.ObjectID $ "=" $ Timer.TimerValue @ "show=" $ class'CoopHarness'.static.BoolStr(Timer.ShouldShow)
			@ "state=" $ Timer.UiState;
	}
	`log(Line,, 'CoopEndgame');
}

// The soldiers of the group whose turn it is lose their action points, in the frame before the transfer's kismet
// frame: the ruleset checks for actions left only after the visualizer has shown both frames.
static function SpendTurnActionPoints()
{
	local X2TacticalGameRuleset Rules;
	local XComGameState_AIGroup Group;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;

	Rules = `TACTICALRULES;
	Group = XComGameState_AIGroup(`XCOMHISTORY.GetGameStateForObjectID(Rules.CachedUnitActionInitiativeRef.ObjectID));
	if (Group == none)
	{
		`log("transfer: no group has the turn; action points left as they are",, 'CoopEndgame');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("CoopEndgame: turn's action points spent");
	foreach Group.m_arrMembers(Ref)
	{
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Ref.ObjectID));
		Unit.ActionPoints.Length = 0;
	}
	`log("transfer: action points spent for" @ Group.m_arrMembers.Length @ "soldiers of group" @ Group.ObjectID,, 'CoopEndgame');
	Rules.SubmitGameState(NewGameState);
}

// The first Transfer To New Mission in the map's kismet (the lead-up's is in its objective map's sequence) runs as
// a gameplay kismet stream runs each op it reaches (SeqEvent_X2GameState.BuildContextForSeqOp): its input
// activated, in a kismet context submitted to the ruleset. The context's visualization calls TransferToNewMission
// with the action's own mission type (CoopTacticalController logs it). Gameplay kismet does not run through the
// usual kismet ticks (SeqEvent_X2GameState), so an input impulse alone (ForceActivateInput) does nothing.
static function KismetTransfer()
{
	local Sequence Root, Sub;
	local array<SequenceObject> Found, InSub;
	local SequenceObject Obj;
	local SequenceOp Op;
	local XComGameStateContext_Kismet Context;

	Root = class'WorldInfo'.static.GetWorldInfo().GetGameSequence();
	if (Root != none)
	{
		Root.FindSeqObjectsByClass(class'SeqAct_TransferToNewMission', true, Found);
		foreach Root.NestedSequences(Sub)
		{
			InSub.Length = 0;
			Sub.FindSeqObjectsByClass(class'SeqAct_TransferToNewMission', true, InSub);
			foreach InSub(Obj)
			{
				if (Found.Find(Obj) == INDEX_NONE)
				{
					Found.AddItem(Obj);
				}
			}
		}
	}
	`log("transfer: Transfer To New Mission actions in the kismet:" @ Found.Length,, 'CoopEndgame');
	if (Found.Length == 0)
	{
		return;
	}
	Op = SequenceOp(Found[0]);
	`log("transfer: kismet action" @ PathName(Op) @ "frames=" $ `XCOMHISTORY.GetNumGameStates()
		@ "checkpoint serializing=" $ class'CoopHarness'.static.BoolStr(`ONLINEEVENTMGR.CheckpointIsSerializing)
		@ "writing=" $ class'CoopHarness'.static.BoolStr(`ONLINEEVENTMGR.CheckpointIsWritingToDisk),, 'CoopEndgame');
	Op.InputLinks[0].bHasImpulse = true;
	Context = new class'XComGameStateContext_Kismet';
	Context.SetSequenceOp(Op);
	`XCOMGAME.GameRuleset.SubmitGameStateContext(Context);
}

function StartFinale()
{
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	// the step runs again on the next map (the credits' Back button loads the main menu)
	Harness.NextStep--;
	class'CoopHarness'.default.NextStep = Harness.NextStep;
	Harness.WaitKind = 'Finale';
	WaitLeft = 900;
	`log("finale stage=" $ default.FinaleStage @ "shell=" $ class'CoopHarness'.static.BoolStr(XComShell(WorldInfo.Game) != none)
		@ "map=" $ WorldInfo.GetMapName(),, 'CoopEndgame');
	if (XComHeadquartersGame(WorldInfo.Game) != none)
	{
		LogVictory("finale on the Avenger:");
	}
	SetTimer(1.0f, true, nameof(PollFinale));
}

function PollFinale()
{
	local bool bMet;

	if (XComShell(WorldInfo.Game) != none)
	{
		bMet = default.FinaleStage >= STAGE_LEFT;
	}
	else if (XComHeadquartersGame(WorldInfo.Game) != none)
	{
		ClickThrough();
	}
	WaitLeft -= 1.0f;
	if (bMet || WaitLeft <= 0)
	{
		ClearTimer(nameof(PollFinale));
		if (bMet)
		{
			`log("finale: on the main menu after the credits won=" $ class'CoopHarness'.static.BoolStr(default.bFinaleWon)
				@ "frames=" $ `XCOMHISTORY.GetNumGameStates(),, 'CoopEndgame');
		}
		Harness.NextStep++;
		class'CoopHarness'.default.NextStep = Harness.NextStep;
		`log("wait Finale" @ (bMet ? "met" : "TIMEOUT"),, 'CoopHarness');
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", "Finale") $ "," $ class'CoopHarness'.static.JStr("result", bMet ? "met" : "timeout"));
		Harness.WaitKind = '';
		Harness.ScheduleNext();
	}
}

// One stage per call, as a player clicks: script warnings away, the stats' "fetching world stats" dialog
// cancelled, the next stats page, then the credits' Back button after a few seconds of credits.
function ClickThrough()
{
	local UIScreen Screen;
	local UIEndGameStats Stats;
	local UICredits Credits;

	Screen = `SCREENSTACK.GetCurrentScreen();
	while (UIRedScreen(Screen) != none)
	{
		Screen.CloseScreen();
		Screen = `SCREENSTACK.GetCurrentScreen();
	}
	if (Screen == none)
	{
		return;
	}
	if (Screen.Class.Name != LastScreen)
	{
		LastScreen = Screen.Class.Name;
		`log("finale screen=" $ Screen.Class.Name,, 'CoopEndgame');
	}
	Stats = UIEndGameStats(`SCREENSTACK.GetFirstInstanceOf(class'UIEndGameStats'));
	Credits = UICredits(Screen);
	if (UIProgressDialogue(Screen) != none && Stats != none)
	{
		// its Cancel button: the stats show without the world numbers
		UIProgressDialogue(Screen).OnCancel();
	}
	else if (Screen == Stats)
	{
		if (default.FinaleStage < STAGE_STATS)
		{
			default.FinaleStage = STAGE_STATS;
			default.bFinaleWon = Stats.bGameWon;
			`log("finale: end-game stats won=" $ class'CoopHarness'.static.BoolStr(Stats.bGameWon) @ "(shot)",, 'CoopEndgame');
			// the engine's screenshot (XComGame\ScreenShots\PCConsole); the first page stays up this poll
			GetALocalPlayerController().ConsoleCommand("shot");
			return;
		}
		// the Continue button: the next page; after the last one the screen closes and opens the credits
		Stats.OnContinue();
		`log("finale: stats page" @ Stats.CurrentPage,, 'CoopEndgame');
	}
	else if (Credits != none)
	{
		if (default.FinaleStage < STAGE_CREDITS)
		{
			default.FinaleStage = STAGE_CREDITS;
			CreditsLeft = CREDITS_SECONDS;
			`log("finale: credits gameOver=" $ class'CoopHarness'.static.BoolStr(Credits.m_bGameOver) @ "(shot)",, 'CoopEndgame');
			GetALocalPlayerController().ConsoleCommand("shot");
		}
		CreditsLeft -= 1.0f;
		if (CreditsLeft <= 0 && default.FinaleStage < STAGE_LEFT)
		{
			// the Back button (UICredits.OnCancel): with m_bGameOver it ends the game and disconnects to the main menu
			default.FinaleStage = STAGE_LEFT;
			`log("finale: credits Back",, 'CoopEndgame');
			Credits.OnCancel();
		}
	}
}

