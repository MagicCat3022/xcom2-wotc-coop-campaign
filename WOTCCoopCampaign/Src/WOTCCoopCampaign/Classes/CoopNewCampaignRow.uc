//---------------------------------------------------------------------------------------
//  FILE:    CoopNewCampaignRow.uc
//  PURPOSE: The "Co-op campaign" checkbox on the new campaign screen: the game's own list item, a checkbox row like
//           the Tutorial row, one more at the bottom of the options (UIScreenListener_CoopNewCampaign adds it, and
//           only when the screen has the widgets it needs). Its tooltip is the game's own pattern. While the row is
//           selected the screen's description area says what the box does.
//           The row cannot see the Start button, so it polls the screen: a screen that started its intro timers has
//           been confirmed, and CoopNewCampaign.Confirmed records the choice. Without the timers the screen is open
//           or cancelled, and the choice dies with it (CoopNewCampaign.Reset).
//           The row's place comes from where Flash put the Subtitles row and the one above it, and its Start button
//           moves down by one row when the new row would stand on it. When Flash gives no sane positions in 2 s the
//           row hides and leaves the screen as it was.
//---------------------------------------------------------------------------------------
class CoopNewCampaignRow extends UIMechaListItem;

const LABEL = "Co-op campaign";
const DESCRIPTION = "Friends can join this campaign. You host it from the Avenger.";
const POLL_SECONDS = 0.1;
const PLACE_TRIES = 20;    // 2 s

var int Tries;
var bool bPlaced;

simulated function CoopNewCampaignRow InitRow()
{
	InitListItem('CoopNewCampaignBox');
	SetWidgetType(EUILineItemType_Checkbox);
	UpdateDataCheckbox(LABEL, "", false, OnBoxChanged, OnRowClicked);
	BG.SetTooltipText(DESCRIPTION, , , 10, , , , 0.0f);
	Hide();
	SetTimer(POLL_SECONDS, true, nameof(Watch));
	return self;
}

simulated function OnBoxChanged(UICheckbox Box)
{
	class'CoopNewCampaign'.default.bTicked = Box.bChecked;
	if (Box.bChecked)
	{
		`log("new campaign: co-op box ticked",, 'CoopNewCampaign');
	}
	else
	{
		`log("new campaign: co-op box cleared",, 'CoopNewCampaign');
	}
}

simulated function OnRowClicked()
{
	Checkbox.SetChecked(!Checkbox.bChecked);
}

simulated function Watch()
{
	local UIShellDifficulty Difficulty;

	Difficulty = UIShellDifficulty(Screen);
	if (Difficulty == none)
	{
		ClearTimer(nameof(Watch));
		return;
	}
	if (!bPlaced)
	{
		Tries++;
		bPlaced = Place(Difficulty);
		if (!bPlaced && Tries >= PLACE_TRIES)
		{
			`log("new campaign: co-op box skipped, Flash gave no row positions",, 'CoopNewCampaign');
			DisableNavigation();
			ClearTimer(nameof(Watch));
		}
		return;
	}
	if (Difficulty.IsTimerActive('StartIntroMovie') || Difficulty.IsTimerActive('DeferredConsoleCommand')
		|| Difficulty.IsTimerActive('LoadTutorialSave'))
	{
		class'CoopNewCampaign'.static.Confirmed();
		ClearTimer(nameof(Watch));
		return;
	}
	if (bIsFocused)
	{
		Difficulty.AS_SetDifficultyDesc(DESCRIPTION);
	}
}

// One row below the last of the screen's options, in the rows' own column and pitch.
simulated function bool Place(UIShellDifficulty Difficulty)
{
	local float VoY, SubtitlesY, LastY, StartY, Pitch, NewY;

	VoY = FlashY(Difficulty.m_FirstTimeVOMechaItem);
	SubtitlesY = FlashY(Difficulty.m_SubtitlesMechaItem);
	Pitch = SubtitlesY - VoY;
	if (Pitch < 20 || Pitch > 80)
	{
		return false;
	}
	LastY = SubtitlesY;
	if (Difficulty.m_SoundtrackMechaItem != none)
	{
		LastY = FMax(LastY, FlashY(Difficulty.m_SoundtrackMechaItem));
	}
	NewY = LastY + Pitch;
	SetPosition(Movie.GetVariableNumber(string(Difficulty.m_SubtitlesMechaItem.MCPath) $ "._x"), NewY);
	StartY = FlashY(Difficulty.m_StartButton);
	if (StartY > 0 && StartY < NewY + Pitch)
	{
		Difficulty.m_StartButton.SetY(StartY + Pitch);
	}
	Show();
	`log("new campaign: co-op box placed at y=" $ int(NewY) @ "rows" @ int(VoY) @ int(SubtitlesY) @ "start button" @ int(StartY),, 'CoopNewCampaign');
	return true;
}

simulated function float FlashY(UIPanel Panel)
{
	return Panel == none ? 0.0 : Movie.GetVariableNumber(string(Panel.MCPath) $ "._y");
}
