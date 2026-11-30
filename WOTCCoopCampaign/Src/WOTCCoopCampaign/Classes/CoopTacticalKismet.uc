//---------------------------------------------------------------------------------------
//  FILE:    CoopTacticalKismet.uc
//  PURPOSE: The mission's kismet state travels with the turn. Kismet runs only on the machine that plays
//           the turn: its own actions and turn rules fire the map's events there, while a watching machine
//           replays frames, which fire none. Kismet variables and event counts live outside the history,
//           so without this the guest's kismet keeps the map's defaults: on an Avenger defense the guest's
//           RNF.OnslaughtMaxWaves stayed 3 (host 20), Mission.Objective 0 (host 2348), XCom.Squad.UnitsDeployed
//           0 (host 4) (run 20261128-102321-test_missiontimer_coop).
//           The machine that hands the turn over sends, ahead of the switch: every kismet int, float, bool and
//           game-state object variable, every event's trigger count and enabled flag, and every gate's open
//           flag. The receiver applies them before it begins its turn. Both machines load the same maps, and the
//           objects sorted by a key line up; a count and a key-length sum check that. The key is the object's path
//           name, except for a parcel the game streams in as a copy of its map: that level's name carries an
//           instance number each process counts for itself (lg_Factory_03_153 on the host, lg_Factory_03_259 on
//           a guest, run 20261129-190949-test_kismetrelay; a host that loaded a mid-mission save has two-digit
//           ones), so the key names such a level by its map and its offset on the plot.
//           Not carried, counted and named by class in the "kismet state sent" line: latent actions still
//           running when the turn passes (SeqAct_Latent: their actors live on the sender's map), object
//           variables holding actors other than units (map actors, pawns), and state kept inside other actions
//           rather than in a variable.
//---------------------------------------------------------------------------------------
class CoopTacticalKismet extends Object config(CoopCampaign);

const CHUNK = 200;    // values per remote command

struct KismetObject
{
	var string Key;
	var SequenceObject Object;
};

var config array<int> Incoming;      // receiver: values of the transfer so far
var config int IncomingTotal;        // receiver: values the transfer has in all
var config int IncomingObjects, IncomingCheck;

function int SortByKey(KismetObject A, KismetObject B)
{
	return A.Key < B.Key ? 1 : -1;
}

// The kismet objects whose state travels, in an order both machines share.
function array<KismetObject> Collect()
{
	local array<SequenceObject> All, Found;
	local array<KismetObject> Empty;
	local array<Object> Levels;
	local array<string> LevelKeys;
	local WorldInfo World;
	local LevelStreaming Streaming;
	local Sequence Root;
	local SequenceObject Entry;

	World = class'WorldInfo'.static.GetWorldInfo();
	Root = World.GetGameSequence();
	if (Root == none)
	{
		return Empty;
	}
	Root.FindSeqObjectsByClass(class'SeqVar_Int', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	Found.Length = 0;
	Root.FindSeqObjectsByClass(class'SeqVar_Float', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	Found.Length = 0;
	Root.FindSeqObjectsByClass(class'SeqVar_Bool', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	Found.Length = 0;
	Root.FindSeqObjectsByClass(class'SeqVar_Object', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	Found.Length = 0;
	Root.FindSeqObjectsByClass(class'SequenceEvent', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	Found.Length = 0;
	Root.FindSeqObjectsByClass(class'SeqAct_Gate', true, Found);
	foreach Found(Entry) All.AddItem(Entry);
	// a map streamed in as itself keeps its package's name and the level name PersistentLevel
	foreach World.StreamingLevels(Streaming)
	{
		if (Streaming.LoadedLevel != none && Streaming.LoadedLevel.Name != 'PersistentLevel')
		{
			Levels.AddItem(Streaming.LoadedLevel);
			LevelKeys.AddItem(LevelKey(Streaming.LoadedLevel.Name, Streaming.Offset));
		}
	}
	return Order(All, Levels, LevelKeys);
}

// Objects sorted by key. LevelKeys[i] stands for Levels[i]'s path name in the key of each object inside that level.
function array<KismetObject> Order(array<SequenceObject> Objects, array<Object> Levels, array<string> LevelKeys)
{
	local array<KismetObject> Keyed;
	local KismetObject Item;
	local SequenceObject Entry;
	local Object Holder;
	local int Index;

	foreach Objects(Entry)
	{
		Item.Object = Entry;
		Item.Key = PathName(Entry);
		for (Holder = Entry.Outer; Holder != none; Holder = Holder.Outer)
		{
			Index = Levels.Find(Holder);
			if (Index != INDEX_NONE)
			{
				Item.Key = LevelKeys[Index] $ Mid(Item.Key, Len(PathName(Holder)));
				break;
			}
		}
		Keyed.AddItem(Item);
	}
	Keyed.Sort(SortByKey);
	return Keyed;
}

// A level streamed in as a copy of map M is named M_<instance number>: the key is M and the level's offset
static function string LevelKey(name LevelName, vector Offset)
{
	local string Map, Suffix;
	local int Cut;

	Map = string(LevelName);
	Cut = InStr(Map, "_", true);
	Suffix = Mid(Map, Cut + 1);
	if (Cut != INDEX_NONE && string(int(Suffix)) == Suffix)
	{
		Map = Left(Map, Cut);
	}
	return Map $ "@" $ Round(Offset.X) $ "," $ Round(Offset.Y) $ "," $ Round(Offset.Z);
}

static function int KeyCheck(array<KismetObject> Objects)
{
	local KismetObject Item;
	local int Sum;

	foreach Objects(Item)
	{
		Sum += Len(Item.Key);    // the sort lines the keys up; the sum checks both have the same ones
	}
	return Sum;
}

// A game-state object by its id, a unit's visualizer by -(its unit's id) - 1; 0 = none, -1 = an object that
// cannot travel (the receiver keeps its own).
static function int ObjectCode(Object Value)
{
	if (Value == none)
	{
		return 0;
	}
	if (XComGameState_BaseObject(Value) != none)
	{
		return XComGameState_BaseObject(Value).ObjectID;
	}
	if (XGUnit(Value) != none)
	{
		return -XGUnit(Value).ObjectID - 1;
	}
	return -1;
}

static function Send()
{
	local CoopTacticalKismet Kismet;
	local array<KismetObject> Objects;
	local KismetObject Item;
	local array<int> Values;
	local array<byte> Params;
	local SequenceObject Entry;
	local array<SequenceObject> Latent;
	local int Offset, i, Actors, Running;
	local string ActorClasses, LatentClasses;

	Kismet = new class'CoopTacticalKismet';
	ActorClasses = "";
	Objects = Kismet.Collect();
	foreach Objects(Item)
	{
		Entry = Item.Object;
		if (SeqVar_Int(Entry) != none)
		{
			Values.AddItem(SeqVar_Int(Entry).IntValue);
		}
		else if (SeqVar_Float(Entry) != none)
		{
			Values.AddItem(Round(SeqVar_Float(Entry).FloatValue * 1000.0f));
		}
		else if (SeqVar_Bool(Entry) != none)
		{
			Values.AddItem(SeqVar_Bool(Entry).bValue);
		}
		else if (SeqVar_Object(Entry) != none)
		{
			Values.AddItem(ObjectCode(SeqVar_Object(Entry).GetObjectValue()));
			if (Values[Values.Length - 1] == -1)
			{
				Actors++;
				if (InStr(ActorClasses, " " $ SeqVar_Object(Entry).GetObjectValue().Class.Name $ " ") == INDEX_NONE)
				{
					ActorClasses $= " " $ SeqVar_Object(Entry).GetObjectValue().Class.Name $ " ";
				}
			}
		}
		else if (SeqAct_Gate(Entry) != none)
		{
			Values.AddItem(SeqAct_Gate(Entry).bOpen ? 1 : 0);
		}
		else
		{
			Values.AddItem(SequenceEvent(Entry).TriggerCount);
			Values.AddItem(SequenceEvent(Entry).bEnabled ? 1 : 0);
		}
	}
	class'WorldInfo'.static.GetWorldInfo().GetGameSequence().FindSeqObjectsByClass(class'SeqAct_Latent', true, Latent);
	foreach Latent(Entry)
	{
		if (SeqAct_Latent(Entry).LatentActors.Length > 0)
		{
			Running++;
			LatentClasses $= " " $ Entry.Class.Name;
		}
	}
	for (Offset = 0; Offset < Values.Length || Offset == 0; Offset += CHUNK)
	{
		Params.Length = 0;
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Values.Length, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Objects.Length, Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(KeyCheck(Objects), Params);
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Offset, Params);
		for (i = Offset; i < Min(Values.Length, Offset + CHUNK); ++i)
		{
			class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Values[i], Params);
		}
		`XCOMNETMANAGER.SendRemoteCommand("CoopKismet", Params);
	}
	`log("kismet state sent:" @ Objects.Length @ "objects," @ Values.Length @ "values; not carried:" @ Actors
		@ "object variables holding other actors (" $ Repl(ActorClasses, "  ", " ") $ ")," @ Running
		@ "latent actions running (" $ LatentClasses @ ")",, 'CoopHandoff');
}

// "CoopKismet"(total, objects, key check, offset, values...): applied once every chunk is in.
static function Receive(array<byte> Params)
{
	local int Total, Offset, i;

	Total = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	default.IncomingObjects = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	default.IncomingCheck = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	Offset = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params);
	if (Offset == 0)
	{
		default.Incoming.Length = 0;
		default.IncomingTotal = Total;
	}
	for (i = Offset; i < Min(Total, Offset + CHUNK); ++i)
	{
		default.Incoming.AddItem(class'XComGameStateNetworkManager'.static.GetCommandParam_Int(Params));
	}
	if (default.Incoming.Length >= default.IncomingTotal)
	{
		Apply();
	}
}

static function Apply()
{
	local array<KismetObject> Objects;
	local KismetObject Item;
	local SequenceObject Entry;
	local CoopTacticalKismet Kismet;
	local int i, Code, Changed;

	Kismet = new class'CoopTacticalKismet';
	Objects = Kismet.Collect();
	if (Objects.Length != default.IncomingObjects || KeyCheck(Objects) != default.IncomingCheck)
	{
		`log("WARNING kismet state not applied: this map has" @ Objects.Length @ "objects (key check" @ KeyCheck(Objects)
			$ "), the sender's has" @ default.IncomingObjects @ "(" $ default.IncomingCheck $ ")",, 'CoopHandoff');
		default.Incoming.Length = 0;
		return;
	}
	foreach Objects(Item)
	{
		Entry = Item.Object;
		if (SeqVar_Int(Entry) != none)
		{
			Changed += SeqVar_Int(Entry).IntValue != default.Incoming[i] ? 1 : 0;
			SeqVar_Int(Entry).IntValue = default.Incoming[i++];
		}
		else if (SeqVar_Float(Entry) != none)
		{
			SeqVar_Float(Entry).FloatValue = default.Incoming[i++] / 1000.0f;
		}
		else if (SeqVar_Bool(Entry) != none)
		{
			Changed += SeqVar_Bool(Entry).bValue != default.Incoming[i] ? 1 : 0;
			SeqVar_Bool(Entry).bValue = default.Incoming[i++];
		}
		else if (SeqVar_Object(Entry) != none)
		{
			Code = default.Incoming[i++];
			if (Code == 0)
			{
				SeqVar_Object(Entry).SetObjectValue(none);
			}
			else if (Code > 0)
			{
				SeqVar_Object(Entry).SetObjectValue(`XCOMHISTORY.GetGameStateForObjectID(Code));
			}
			else if (Code < -1)
			{
				SeqVar_Object(Entry).SetObjectValue(`XCOMHISTORY.GetVisualizer(-Code - 1));
			}
		}
		else if (SeqAct_Gate(Entry) != none)
		{
			SeqAct_Gate(Entry).bOpen = default.Incoming[i++] != 0;
		}
		else
		{
			SequenceEvent(Entry).TriggerCount = default.Incoming[i++];
			SequenceEvent(Entry).bEnabled = default.Incoming[i++] != 0;
		}
	}
	`log("kismet state applied:" @ Objects.Length @ "objects," @ i @ "values," @ Changed @ "int and bool variables changed",, 'CoopHandoff');
	default.Incoming.Length = 0;
}
