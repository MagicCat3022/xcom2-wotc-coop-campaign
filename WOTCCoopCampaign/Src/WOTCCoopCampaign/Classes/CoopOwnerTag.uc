//---------------------------------------------------------------------------------------
//  FILE:    CoopOwnerTag.uc
//  PURPOSE: The owner's tag on a soldier row (CoopBarracksTags): its text on a dark box as wide as the text, so the
//           owner's colour reads on every row, the pale selected row too. The text ends at RightX; once it has its
//           size, the text moves there and the box comes up under it.
//---------------------------------------------------------------------------------------
class CoopOwnerTag extends UIText;

const PAD_X = 6;

var UIPanel Back;
var float RightX;

// InitBack: a panel spawned before this text, so that it draws under it.
simulated function CoopOwnerTag InitOwnerTag(UIPanel InitBack, string Html, float InitRightX, float InitY)
{
	InitText('CoopOwnerTag');
	Back = InitBack;
	RightX = InitRightX;
	SetY(InitY);
	SetHTMLText(Html, Place);
	return self;
}

simulated function Place()
{
	SetX(RightX - Width);
	Back.SetPosition(X - PAD_X, Y);
	Back.SetSize(Width + 2 * PAD_X, Height);
	Back.Show();
}
