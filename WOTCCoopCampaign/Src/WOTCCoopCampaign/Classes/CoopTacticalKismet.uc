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
//           flag. The receiver applies them before it begins its turn. Both machines load the same map
//           packages, so the objects sorted by path name line up; a count and a path-length sum check that.
//           Not carried, counted and named by class in the "kismet state sent" line: latent actions still
//           running when the turn passes (SeqAct_Latent: their actors live on the sender's map), object
//           variables holding actors other than units (map actors, pawns), and state kept inside other actions
//           rather than in a variable.
//---------------------------------------------------------------------------------------
class CoopTacticalKismet extends Object config(CoopCampaign);

const CHUNK = 200;    // values per remote command

var config array<int> Incoming;      // receiver: values of the transfer so far
var config int IncomingTotal;        // receiver: values the transfer has in all
var config int IncomingObjects, IncomingCheck;

function int SortByPath(SequenceObject A, SequenceObject B)
{
	return PathName(A) < PathName(B) ? 1 : -1;
}

// The kismet objects whose state travels, in an order both machines share.
function array<SequenceObject> Collect()
{
	local array<SequenceObject> All, Found;
	local Sequence Root;
	local SequenceObject Entry;

	Root = class'WorldInfo'.static.GetWorldInfo().GetGameSequence();
	if (Root == none)
	{
		return All;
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
	All.Sort(SortByPath);
	return All;
}

static function int PathCheck(array<SequenceObject> Objects)
{
	local SequenceObject Entry;
	local int Sum;

	foreach Objects(Entry)
	{
		Sum += Len(PathName(Entry));    // the sort lines the paths up; the sum checks both have the same ones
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
	local array<SequenceObject> Objects;
	local array<int> Values;
	local array<byte> Params;
	local SequenceObject Entry;
	local array<SequenceObject> Latent;
	local int Offset, i, Actors, Running;
	local string ActorClasses, LatentClasses;

	Kismet = new class'CoopTacticalKismet';
	ActorClasses = "";
	Objects = Kismet.Collect();
	foreach Objects(Entry)
	{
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
		class'XComGameStateNetworkManager'.static.AddCommandParam_Int(PathCheck(Objects), Params);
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

// "CoopKismet"(total, objects, path check, offset, values...): applied once every chunk is in.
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
	local array<SequenceObject> Objects;
	local SequenceObject Entry;
	local CoopTacticalKismet Kismet;
	local int i, Code, Changed;

	Kismet = new class'CoopTacticalKismet';
	Objects = Kismet.Collect();
	if (Objects.Length != default.IncomingObjects || PathCheck(Objects) != default.IncomingCheck)
	{
		`log("WARNING kismet state not applied: this map has" @ Objects.Length @ "objects (path check" @ PathCheck(Objects)
			$ "), the sender's has" @ default.IncomingObjects @ "(" $ default.IncomingCheck $ ")",, 'CoopHandoff');
		default.Incoming.Length = 0;
		return;
	}
	foreach Objects(Entry)
	{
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
