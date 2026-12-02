//---------------------------------------------------------------------------------------
//  FILE:    CoopBatonPrompt.uc
//  PURPOSE: The holder of the baton (control on the Avenger) is asked before a guest gets it: "Hand over control?
//           Ann asks for control of the Avenger. You can take it back at any time." (a guest holder: "You can ask for
//           it back later."). Yes hands it over (once the holder's own edit screens are closed), No tells the asker.
//           Forced requests (the host; a guest for its own soldiers) never come here (CoopSession).
//           A request from another player while the prompt is up gets "CoopBatonBusy": that player asks again later.
//           The game's dialog puts its two buttons at its left and right edges and is as wide as its widest text or
//           the two buttons side by side (gfxDialogueBox, DialogueBox.realize): the buttons touch when the text is
//           narrower than they are together, so the text has a second sentence.
//---------------------------------------------------------------------------------------
class CoopBatonPrompt extends Object config(CoopCampaign);

var config bool bOpen;       // a prompt is up
var config int AskingSlot;

static function Ask(int FromSlot)
{
	local TDialogueBoxData Data;
	local CoopBatonPrompt Prompt;

	if (default.bOpen)
	{
		if (FromSlot != default.AskingSlot)
		{
			class'CoopSession'.static.AnswerRequest("CoopBatonBusy", FromSlot, default.AskingSlot);
			`log("baton prompt: already asking player" @ default.AskingSlot $ "; player" @ FromSlot @ "is told to ask again",, 'CoopCampaign');
		}
		return;
	}
	default.bOpen = true;
	default.AskingSlot = FromSlot;
	`log("baton prompt: player" @ FromSlot @ "asks for control",, 'CoopCampaign');
	if (`PRESBASE == none)
	{
		Answer(true);
		return;
	}
	Prompt = new class'CoopBatonPrompt';
	Data.eType = eDialog_Normal;
	Data.strTitle = "Hand over control?";
	Data.strText = class'CoopRoster'.static.DisplayName(FromSlot) @ "asks for control of the Avenger."
		@ (class'CoopRole'.static.IsHost() ? "You can take it back at any time." : "You can ask for it back later.");
	Data.strAccept = "Hand over control";
	Data.strCancel = "Keep control";
	Data.fnCallback = Prompt.OnAnswer;
	`PRESBASE.UIRaiseDialog(Data);
	class'CoopHUDScreen'.static.PlayUISound("Play_MenuOpenSmall");
}

function OnAnswer(Name eAction)
{
	Answer(eAction == 'eUIAction_Accept');
}

// Also the test harness ("@batonanswer yes|no").
static function Answer(bool bYes)
{
	if (!default.bOpen)
	{
		return;
	}
	default.bOpen = false;
	`log("baton prompt answered:" @ (bYes ? "hand it over" : "keep it"),, 'CoopCampaign');
	if (!class'CoopSession'.default.bHasBaton)
	{
		return;
	}
	if (!bYes)
	{
		class'CoopSession'.static.AnswerRequest("CoopBatonDenied", default.AskingSlot);
		return;
	}
	if (class'CoopSession'.default.bGrantRequested && class'CoopSession'.default.RequestFromSlot != default.AskingSlot)
	{
		// a forced request came while the prompt was up and goes first
		class'CoopSession'.static.AnswerRequest("CoopBatonBusy", default.AskingSlot, class'CoopSession'.default.RequestFromSlot);
		return;
	}
	if (class'CoopEditGate'.static.IsEditing())
	{
		class'CoopSession'.default.bGrantRequested = true;    // granted when the last edit screen closes
		class'CoopSession'.default.RequestFromSlot = default.AskingSlot;
		class'CoopSession'.static.AnswerRequest("CoopBatonDeferred", default.AskingSlot);
		return;
	}
	class'CoopSession'.static.GrantBaton(default.AskingSlot);
}

// The harness closes the dialog itself before answering.
static function CloseDialog()
{
	if (`PRESBASE != none && `PRESBASE.Get2DMovie() != none && `PRESBASE.Get2DMovie().DialogBox != none)
	{
		`PRESBASE.Get2DMovie().DialogBox.RemoveDialog();
	}
}
