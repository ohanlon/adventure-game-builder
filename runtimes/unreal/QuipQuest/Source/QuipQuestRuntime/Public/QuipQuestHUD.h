// QuipQuest Unreal adapter: draws what the core says into a 320x200 virtual screen, integer-scaled and centred.
// Placeholder art is used wherever an asset file is missing (runtime spec section 18). NOT YET COMPILED (see QuipQuestGameMode.h).
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/HUD.h"

#include "QuipQuestHUD.generated.h"

UCLASS()
class QUIPQUESTRUNTIME_API AQuipQuestHUD : public AHUD
{
    GENERATED_BODY()

public:
    virtual void DrawHUD() override;

    /** Window pixels -> virtual 320x200 pixels. False when outside the virtual screen. */
    bool ToVirtual(float MouseX, float MouseY, int32& OutX, int32& OutY) const;

    bool bDebug = false;

private:
    int32 Scale = 1;
    FVector2D Origin = FVector2D::ZeroVector;

    void Fill(float X, float Y, float W, float H, const FLinearColor& C);
    void Label(float X, float BaselineY, const FString& Text, const FLinearColor& C, float Size = 8.f);
    FLinearColor AssetColor(const FString& Id, const FLinearColor& Fallback) const;
    FString AssetLabel(const FString& Id) const;
};
