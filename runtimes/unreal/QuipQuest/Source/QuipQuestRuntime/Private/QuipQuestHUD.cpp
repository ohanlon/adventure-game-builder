#include "QuipQuestHUD.h"

#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "Engine/Texture2D.h"
#include "GameFramework/PlayerController.h"
#include "QuipGeo.h"
#include "QuipTxt.h"
#include "QuipQuestGameMode.h"

#include <algorithm>
#include <string>

using QuipQuest::Value;

namespace
{
constexpr int32 kW = 320, kH = 200;
FString F(const std::string& S) { return FString(UTF8_TO_TCHAR(S.c_str())); }
}  // namespace

bool AQuipQuestHUD::ToVirtual(float MouseX, float MouseY, int32& OutX, int32& OutY) const
{
    OutX = FMath::FloorToInt((MouseX - Origin.X) / Scale);
    OutY = FMath::FloorToInt((MouseY - Origin.Y) / Scale);
    return OutX >= 0 && OutY >= 0 && OutX < kW && OutY < kH;
}

void AQuipQuestHUD::Fill(float X, float Y, float W, float H, const FLinearColor& C)
{
    DrawRect(C, Origin.X + X * Scale, Origin.Y + Y * Scale, W * Scale, H * Scale);
}

void AQuipQuestHUD::Label(float X, float BaselineY, const FString& Text, const FLinearColor& C, float Size)
{
    UFont* Font = GEngine ? GEngine->GetSmallFont() : nullptr;
    const float S = Scale * Size / 8.f;
    const float PX = Origin.X + X * Scale, PY = Origin.Y + (BaselineY - Size) * Scale;
    for (const FVector2D& D : {FVector2D(-1, 0), FVector2D(1, 0), FVector2D(0, -1), FVector2D(0, 1)})
        DrawText(Text, FLinearColor::Black, PX + D.X * Scale * 0.5f, PY + D.Y * Scale * 0.5f, Font, S);
    DrawText(Text, C, PX, PY, Font, S);
}

FLinearColor AQuipQuestHUD::AssetColor(const FString& Id, const FLinearColor& Fallback) const
{
    const AQuipQuestGameMode* GM = GetWorld()->GetAuthGameMode<AQuipQuestGameMode>();
    const Value* A = GM->GetProject().assets.find(std::string(TCHAR_TO_UTF8(*Id)));
    if (A)
    {
        const std::string C = A->obj("placeholder").str("color");
        if (!C.empty()) return FLinearColor::FromSRGBColor(FColor::FromHex(F(C)));
    }
    return Fallback;
}

FString AQuipQuestHUD::AssetLabel(const FString& Id) const
{
    const AQuipQuestGameMode* GM = GetWorld()->GetAuthGameMode<AQuipQuestGameMode>();
    const Value* A = GM->GetProject().assets.find(std::string(TCHAR_TO_UTF8(*Id)));
    return A ? F(A->obj("placeholder").str("label", std::string(TCHAR_TO_UTF8(*Id)))) : Id;
}

void AQuipQuestHUD::DrawHUD()
{
    Super::DrawHUD();
    AQuipQuestGameMode* GM = GetWorld() ? GetWorld()->GetAuthGameMode<AQuipQuestGameMode>() : nullptr;
    if (!GM || !GM->IsLoaded() || !Canvas) return;
    Scale = FMath::Max(1, FMath::Min(Canvas->SizeX / kW, Canvas->SizeY / kH));
    Origin = FVector2D((Canvas->SizeX - kW * Scale) * 0.5f, (Canvas->SizeY - kH * Scale) * 0.5f);

    QuipQuest::Core& Core = GM->GetCore();
    const QuipQuest::Project& Prj = GM->GetProject();
    const Value& S = Core.S;
    const Value& Ui = Prj.game.obj("ui");

    // ------------------------------------------------------------ ending screen
    if (!S["ending"].s.empty())
    {
        const Value& E = Prj.endings[S["ending"].s];
        Fill(0, 0, kW, kH, AssetColor(F(E.str("image")), FLinearColor(.1f, .1f, .1f)));
        Label(100, 40, F(Core.Text(E.str("title"))), FLinearColor(1, 1, .5f), 12);
        int32 Ly = 0;
        for (const std::string& L : QuipQuest::Txt::Wrap(Core.Text(E.str("text")), 240)) Label(40, 70 + 10 * Ly++, F(L), FLinearColor::White);
        Label(100, 170, E.flag("retry", true) ? TEXT("Press R to try again") : TEXT("Thanks for playing"), FLinearColor(.8f, .8f, .8f));
        if (E.str("kind") == "win")
            Label(100, 150, FString::Printf(TEXT("Final score: %lld of %lld"), (long long)Core.Score(), (long long)Prj.scoreMax), FLinearColor(1, .9f, .4f));
        return;
    }

    // ------------------------------------------------------------ room
    const std::string Room = S["room"].s;
    if (Room.empty()) return;
    const Value& R = Prj.rooms[Room];
    const float Sx = -(float)S["scroll"].i;
    const std::string Bg = R.str("background");
    const FString BgId = F(Bg);
    if (UTexture2D* Tex = GM->FindTexture(BgId))
        DrawTexture(Tex, Origin.X + Sx * Scale, Origin.Y, Tex->GetSizeX() * Scale, Tex->GetSizeY() * Scale, 0, 0, 1, 1);
    else
    {
        const int64_t Bgw = Prj.assets[Bg].num("width", 320);
        Fill(Sx, 0, (float)std::max<int64_t>(Bgw, R.num("width", 320)), kH, AssetColor(BgId, FLinearColor(.3f, .3f, .3f)));
        Label(Sx + 8, 50, AssetLabel(BgId) + TEXT("  (placeholder)"), FLinearColor(1, 1, 1, .6f));
    }

    // drawables sorted by baseline (spec 11.6): characters, then props, then walk-behinds on ties
    struct FDraw { int64_t Baseline; int Kind; std::string Id; const Value* V; };
    std::vector<FDraw> Items;
    for (const Value& P : R.arr("props").a)
    {
        const Value* Ov = S["props"].find(Room + "/" + P.str("id"));
        const bool Visible = Ov && Ov->has("visible") ? (*Ov)["visible"].b : P.flag("visible", true);
        if (Visible) Items.push_back({P.num("baseline", P["at"].Y()), 1, "", &P});
    }
    for (const auto& Kv : Prj.chars.o)
    {
        const Value& Cs = S["chars"][Kv.first];
        if (Cs["room"].s == Room && Cs["visible"].b) Items.push_back({Cs["at"].Y(), 0, Kv.first, &Kv.second});
    }
    std::stable_sort(Items.begin(), Items.end(), [](const FDraw& A, const FDraw& B) { return A.Baseline != B.Baseline ? A.Baseline < B.Baseline : A.Kind < B.Kind; });
    for (const FDraw& It : Items)
    {
        if (It.Kind == 0)
        {
            const Value& Cs = S["chars"][It.Id];
            const int64_t Pct = QuipQuest::Geo::ScalePct(R.arr("scaling"), Cs["at"].Y());
            const int64_t H = QuipQuest::Geo::Scaled(It.V->num("height", 32), Pct);
            const int64_t W = QuipQuest::Geo::Scaled(It.V->num("polygonHalfWidth", 8) * 2, Pct);
            const float X = Sx + Cs["at"].X() - W / 2, Y = (float)(Cs["at"].Y() - H);
            Fill(X, Y, (float)W, (float)H, AssetColor(F(It.Id + "_sprite"), FLinearColor::White));
            FString Name = F(Prj.TextOf("en", It.V->str("name")));
            int32 Space;
            if (Name.FindChar(' ', Space)) Name = Name.Left(Space);
            Label(X, Y + 4, Name, FLinearColor(1, 1, 1, .9f), 6);
        }
        else
        {
            const Value* Ov = S["props"].find(Room + "/" + It.V->str("id"));
            const std::string St = Ov && Ov->has("state") ? (*Ov)["state"].s : It.V->str("state");
            const std::string Asset = (*It.V)["states"][St].str("asset");
            const Value& A = Prj.assets[Asset];
            const int64_t W = A.num("width", 16), H = A.num("height", 16);
            const float X = Sx + (*It.V)["at"].X() - W / 2, Y = (float)((*It.V)["at"].Y() - H);
            if (UTexture2D* Tex = GM->FindTexture(F(Asset))) DrawTexture(Tex, Origin.X + X * Scale, Origin.Y + Y * Scale, W * Scale, H * Scale, 0, 0, 1, 1);
            else { Fill(X, Y, (float)W, (float)H, AssetColor(F(Asset), FLinearColor::Gray)); Label(X + 1, Y + 8, AssetLabel(F(Asset)), FLinearColor::White, 6); }
        }
    }

    // ------------------------------------------------------------ icon bar, score, inventory, status
    const int64_t BarH = Ui.num("iconBarHeight", 24), CellW = Ui.num("iconCellWidth", 32);
    Fill(0, 0, kW, (float)BarH, FLinearColor(.08f, .08f, .15f, .92f));
    int32 I = 0;
    for (const Value& V : Prj.verbs.a)
    {
        const bool Sel = V.str("id") == Core.selVerb;
        Fill((float)(I * CellW + 1), 2, (float)(CellW - 2), (float)(BarH - 4), Sel ? FLinearColor(.9f, .7f, .2f) : FLinearColor(.25f, .25f, .4f));
        Label((float)(I * CellW + 3), 15, F(Prj.TextOf("en", V.str("name"))), Sel ? FLinearColor::Black : FLinearColor::White);
        ++I;
    }
    Label((float)(Prj.verbs.size() * CellW + 6), 15, FString::Printf(TEXT("Score: %lld of %lld"), (long long)Core.Score(), (long long)Prj.scoreMax), FLinearColor(1, .9f, .4f));
    if (Core.invOpen)
    {
        const int64_t Cols = Ui.num("inventoryColumns", 4), Cell = Ui.num("inventoryCell", 32);
        const int64_t N = (int64_t)S["inventory"].size();
        Fill(0, (float)BarH, (float)(Cols * Cell), (float)(std::max<int64_t>(1, (N + Cols - 1) / Cols) * Cell), FLinearColor(.1f, .1f, .2f, .92f));
        for (int64_t K = 0; K < N; ++K)
        {
            const std::string Item = S["inventory"][(size_t)K].s;
            const float X = (float)((K % Cols) * Cell + 4), Y = (float)(BarH + (K / Cols) * Cell + 4);
            Fill(X, Y, (float)(Cell - 8), (float)(Cell - 8), AssetColor(F(Prj.items[Item].str("icon")), FLinearColor::Gray));
            Label(X, Y + 8, F(Item.substr(0, 5)), FLinearColor::Black, 6);
        }
    }
    FString Status = F(Prj.TextOf("en", Core.VerbDef(Core.selVerb).str("name")));
    if (!Core.selItem.empty()) Status += TEXT(" ") + F(Prj.TextOf("en", Prj.items[Core.selItem].str("name"))) + TEXT(" on");
    Label(4, 197, Status, FLinearColor::White);

    // ------------------------------------------------------------ speech and dialogue options
    if (const FQuipTextBox* Tb = GM->GetTextBox())
    {
        FLinearColor Col(1, 1, .6f);
        if (Tb->Who != TEXT("narrator")) Col = FLinearColor::FromSRGBColor(FColor::FromHex(F(Prj.chars[std::string(TCHAR_TO_UTF8(*Tb->Who))].str("speechColor", "#ffffff"))));
        else Fill((float)(Tb->X - 3), (float)(Tb->Y - 2), (float)(Tb->W + 6), (float)(Tb->H + 4), FLinearColor(0, 0, 0, .75f));
        for (int32 L = 0; L < Tb->Lines.Num(); ++L) Label((float)Tb->X, (float)(Tb->Y + 7 + L * 9), Tb->Lines[L], Col);
    }
    const TArray<FString>& Opts = GM->GetOptions();
    if (Opts.Num() > 0)
    {
        const int32 Top = kH - Opts.Num() * 10 - 2;
        Fill(0, (float)(Top - 1), kW, (float)(Opts.Num() * 10 + 3), FLinearColor(0, 0, 0, .8f));
        for (int32 K = 0; K < Opts.Num(); ++K) Label(4, (float)(Top + 8 + K * 10), FString::Printf(TEXT("%d. %s"), K + 1, *Opts[K]), FLinearColor(.7f, .9f, 1));
    }
    if (!GM->Message.IsEmpty()) Label(200, 197, GM->Message, FLinearColor(.6f, 1, .6f));
}
