// QuipQuest Unreal adapter: owns the engine-neutral core, steps it at 30 ticks per second, and keeps what the HUD needs
// to draw. It decides nothing about game logic (runtime spec section 1).
//
// NOT YET COMPILED against a real Unreal Engine: this repository's author machine had no Unreal installed. The core it wraps
// (../QuipQuestCore) is built and conformance-tested stand-alone; this adapter is the unverified part.
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/GameModeBase.h"

#include <memory>

#include "QuipCore.h"
#include "QuipProject.h"

#include "QuipQuestGameMode.generated.h"

class UTexture2D;

/** One line of speech or narration currently on screen. */
USTRUCT(BlueprintType)
struct FQuipTextBox
{
    GENERATED_BODY()
    UPROPERTY(BlueprintReadOnly) TArray<FString> Lines;
    UPROPERTY(BlueprintReadOnly) FString Who;
    UPROPERTY(BlueprintReadOnly) int32 X = 0;
    UPROPERTY(BlueprintReadOnly) int32 Y = 0;
    UPROPERTY(BlueprintReadOnly) int32 W = 0;
    UPROPERTY(BlueprintReadOnly) int32 H = 0;
    int64 UntilTick = 0;
};

UCLASS()
class QUIPQUESTRUNTIME_API AQuipQuestGameMode : public AGameModeBase
{
    GENERATED_BODY()

public:
    AQuipQuestGameMode();

    /** Folder of the game project, relative to <Project>/Content/QuipQuest/ (or absolute). Package it with
     *  Project Settings > Packaging > Additional Non-Asset Directories To Package = QuipQuest. */
    UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "QuipQuest")
    FString GameFolder = TEXT("thistlewick");

    virtual void BeginPlay() override;
    virtual void Tick(float DeltaSeconds) override;

    // Input, called by AQuipQuestPlayerController (and usable from Blueprints / UMG).
    UFUNCTION(BlueprintCallable, Category = "QuipQuest") void SendPointer(int32 X, int32 Y, bool bRight);
    UFUNCTION(BlueprintCallable, Category = "QuipQuest") void SendSkip();
    UFUNCTION(BlueprintCallable, Category = "QuipQuest") void SendRetry();
    UFUNCTION(BlueprintCallable, Category = "QuipQuest") void SendChooseOption(int32 Index);
    /** Typed command (games with ui.parser). */
    UFUNCTION(BlueprintCallable, Category = "QuipQuest") void SubmitText(const FString& Line);
    UFUNCTION(BlueprintCallable, Category = "QuipQuest") void QuickSave();
    UFUNCTION(BlueprintCallable, Category = "QuipQuest") void QuickLoad();

    // State for the HUD
    bool IsLoaded() const { return bLoaded; }
    QuipQuest::Core& GetCore() { return Core; }
    const QuipQuest::Project& GetProject() const { return Prj; }
    const FQuipTextBox* GetTextBox() const { return bHasTextBox ? &TextBox : nullptr; }
    const TArray<FString>& GetOptions() const { return Options; }
    UTexture2D* FindTexture(const FString& AssetId) const;
    bool ParserEnabled() const;
    FString Message;

private:
    QuipQuest::Project Prj;
    QuipQuest::Core Core;
    bool bLoaded = false;
    double Accumulator = 0.0;
    FQuipTextBox TextBox;
    bool bHasTextBox = false;
    TArray<FString> Options;

    UPROPERTY() TMap<FString, UTexture2D*> Textures;

    void ConsumeOutputs();
    void LoadTextures(const FString& Root);
};
