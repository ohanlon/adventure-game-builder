#include "QuipQuestGameMode.h"

#include "Engine/Texture2D.h"
#include "HAL/FileManager.h"
#include "ImageUtils.h"
#include "Misc/FileHelper.h"
#include "Misc/Paths.h"
#include "QuipQuestHUD.h"
#include "QuipQuestPlayerController.h"

#include <map>
#include <string>

using QuipQuest::Value;

static std::string ToStd(const FString& S) { return std::string(TCHAR_TO_UTF8(*S)); }
static FString ToFString(const std::string& S) { return FString(UTF8_TO_TCHAR(S.c_str())); }

AQuipQuestGameMode::AQuipQuestGameMode()
{
    PrimaryActorTick.bCanEverTick = true;
    HUDClass = AQuipQuestHUD::StaticClass();
    PlayerControllerClass = AQuipQuestPlayerController::StaticClass();
    DefaultPawnClass = nullptr;
}

void AQuipQuestGameMode::BeginPlay()
{
    Super::BeginPlay();
    FString Root = FPaths::IsRelative(GameFolder) ? FPaths::Combine(FPaths::ProjectContentDir(), TEXT("QuipQuest"), GameFolder) : GameFolder;
    FPaths::NormalizeDirectoryName(Root);

    TArray<FString> Found;
    IFileManager::Get().FindFilesRecursive(Found, *Root, TEXT("*.json"), /*Files*/ true, /*Directories*/ false);
    std::map<std::string, std::string> Files;
    for (const FString& Path : Found)
    {
        FString Text;
        if (!FFileHelper::LoadFileToString(Text, *Path)) continue;
        FString Rel = Path.RightChop(Root.Len() + 1);
        Rel.ReplaceInline(TEXT("\\"), TEXT("/"));
        Files[ToStd(Rel)] = ToStd(Text);
    }
    if (!Prj.Load(Files))
    {
        for (const std::string& E : Prj.errors) UE_LOG(LogTemp, Error, TEXT("QuipQuest: %s"), *ToFString(E));
        return;
    }
    Core.Start(Prj);
    LoadTextures(Root);
    bLoaded = true;
}

void AQuipQuestGameMode::LoadTextures(const FString& Root)
{
    for (const auto& Kv : Prj.assets.o)
    {
        const Value& A = Kv.second;
        const std::string Kind = A.str("kind");
        if (!A.has("file") || (Kind != "image" && Kind != "spritesheet")) continue;
        const FString Path = FPaths::Combine(Root, TEXT("assets"), ToFString(A.str("file")));
        if (!FPaths::FileExists(Path)) continue;
        if (UTexture2D* Tex = FImageUtils::ImportFileAsTexture2D(Path))
        {
            Tex->Filter = TF_Nearest;
            Tex->UpdateResource();
            Textures.Add(ToFString(Kv.first), Tex);
        }
    }
}

UTexture2D* AQuipQuestGameMode::FindTexture(const FString& AssetId) const
{
    UTexture2D* const* T = Textures.Find(AssetId);
    return T ? *T : nullptr;
}

bool AQuipQuestGameMode::ParserEnabled() const { return Prj.game.obj("ui").flag("parser"); }

void AQuipQuestGameMode::Tick(float DeltaSeconds)
{
    Super::Tick(DeltaSeconds);
    if (!bLoaded) return;
    Accumulator += DeltaSeconds;
    int32 Guard = 0;
    constexpr double TickSeconds = 1.0 / 30.0;
    while (Accumulator >= TickSeconds && Guard < 10)
    {
        Accumulator -= TickSeconds;
        ++Guard;
        Core.Advance(1);
        ConsumeOutputs();
    }
}

void AQuipQuestGameMode::ConsumeOutputs()
{
    for (const Value& O : Core.TakeOutputs())
    {
        const std::string Ev = O.str("ev");
        if (Ev == "say" || Ev == "narrate")
        {
            TextBox = FQuipTextBox();
            for (const Value& L : O["lines"].a) TextBox.Lines.Add(ToFString(L.s));
            TextBox.Who = ToFString(O.str("who"));
            TextBox.X = (int32)O["rect"][(size_t)0].i;
            TextBox.Y = (int32)O["rect"][(size_t)1].i;
            TextBox.W = (int32)O["rect"][(size_t)2].i;
            TextBox.H = (int32)O["rect"][(size_t)3].i;
            TextBox.UntilTick = O.num("tick") + O.num("ticks");
            bHasTextBox = true;
        }
        else if (Ev == "dialogue.options")
        {
            Options.Reset();
            for (const Value& Opt : O["options"].a) Options.Add(ToFString(Core.Text(Opt.str("key"))));
        }
        else if (Ev == "dialogue.chosen" || Ev == "dialogue.end" || Ev == "restore" || Ev == "ending")
        {
            Options.Reset();
            bHasTextBox = false;
        }
        else if (Ev == "input" && O.str("kind") == "skip") bHasTextBox = false;
        else if (Ev == "error") Message = TEXT("ERROR ") + ToFString(O.str("code"));
    }
    if (bHasTextBox && Core.tick >= TextBox.UntilTick) bHasTextBox = false;
}

static Value Ev(const char* Kind)
{
    Value V = Value::Object();
    V["kind"] = Value(Kind);
    return V;
}

void AQuipQuestGameMode::SendPointer(int32 X, int32 Y, bool bRight)
{
    if (!bLoaded) return;
    if (!bRight && Options.Num() > 0)
    {
        const int32 Idx = (Y - (200 - Options.Num() * 10 - 2)) / 10;
        if (Idx >= 0 && Idx < Options.Num()) SendChooseOption(Idx);
        return;
    }
    if (!bRight && bHasTextBox) { SendSkip(); return; }
    if (!Core.S["ending"].s.empty()) return;
    Value E = Ev("pointer");
    E["x"] = Value((int64_t)X);
    E["y"] = Value((int64_t)Y);
    E["button"] = Value(bRight ? "right" : "left");
    Core.Input(E);
}

void AQuipQuestGameMode::SendSkip() { if (bLoaded) Core.Input(Ev("skip")); }
void AQuipQuestGameMode::SendRetry() { if (bLoaded) Core.Input(Ev("retry")); }

void AQuipQuestGameMode::SendChooseOption(int32 Index)
{
    if (!bLoaded) return;
    Value E = Ev("chooseOption");
    E["index"] = Value((int64_t)Index);
    Core.Input(E);
}

void AQuipQuestGameMode::SubmitText(const FString& Line)
{
    if (!bLoaded || Line.TrimStartAndEnd().IsEmpty()) return;
    Value E = Ev("type");
    E["text"] = Value(ToStd(Line));
    Core.Input(E);
}

static FString SavePath() { return FPaths::Combine(FPaths::ProjectSavedDir(), TEXT("quipquest_save1.json")); }

void AQuipQuestGameMode::QuickSave()
{
    if (!bLoaded) return;
    Value E = Ev("save");
    E["slot"] = Value(1);
    Core.Input(E);
    Core.Advance(1);
    ConsumeOutputs();
    FFileHelper::SaveStringToFile(ToFString(QuipQuest::Json::Canon(Core.ToSave("quicksave"))), *SavePath());
    Message = TEXT("Saved");
}

void AQuipQuestGameMode::QuickLoad()
{
    FString Text;
    if (!bLoaded || !FFileHelper::LoadFileToString(Text, *SavePath())) return;
    Value Save;
    std::string Err;
    if (!QuipQuest::Json::Parse(ToStd(Text), Save, Err)) return;
    Core.LoadSave(Save);
    bHasTextBox = false;
    Options.Reset();
    Message = TEXT("Restored");
}
